import Foundation
import Observation

/// Everything the UI shows for one thermostat.
struct Snapshot: Equatable {
    var thermostats: [Thermostat] = []
    var thermostat: Thermostat?
    var sensors: [Sensor] = []
    /// Last ~36 hours of 5-minute intervals, oldest first.
    var runtime: [RuntimeSample] = []
    /// sensor_id → last ~24 hours of samples.
    var sensorHistory: [Int: [SensorSample]] = [:]
    /// Last ~60 days, oldest first.
    var days: [DaySummary] = []
}

@MainActor
@Observable
final class Store {
    let prefs: Preferences

    private(set) var snapshot = Snapshot()
    private(set) var stats = Stats.empty
    private(set) var isLoading = false
    private(set) var lastUpdated: Date?
    private(set) var lastError: String?

    private var timer: Timer?
    private var lastSyncRequest: Date?

    init(prefs: Preferences) {
        self.prefs = prefs
        if prefs.demoMode || CommandLine.arguments.contains("--demo") { apply(DemoData.make()) }
    }

    func start() {
        Task { await refresh() }
        reschedule()
    }

    func reschedule() {
        timer?.invalidate()
        let interval = TimeInterval(max(1, prefs.refreshMinutes) * 60)
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
    }

    /// Refresh when the panel opens, if the data is more than a minute old.
    func refreshIfStale() {
        guard let lastUpdated else { Task { await refresh() }; return }
        if Date().timeIntervalSince(lastUpdated) > 60 { Task { await refresh() } }
    }

    func refresh() async {
        if prefs.demoMode || CommandLine.arguments.contains("--demo") {
            apply(DemoData.make())
            lastUpdated = Date()
            lastError = nil
            return
        }
        guard prefs.hasKey else {
            lastError = BeestatError.missingKey.errorDescription
            return
        }
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

        let client = BeestatClient(baseURL: prefs.resolvedBaseURL, apiKey: prefs.apiKey)
        do {
            // 1. Ask beestat to pull fresh data from ecobee. The server caches
            // these for 3–5 minutes, so calling them each refresh is cheap.
            // A failure here (ecobee hiccup) shouldn't block reading.
            if lastSyncRequest.map({ Date().timeIntervalSince($0) > 170 }) ?? true {
                lastSyncRequest = Date()
                _ = try? await client.batch([
                    APICall(resource: "thermostat", method: "sync", alias: "thermostat_sync"),
                    APICall(resource: "sensor", method: "sync", alias: "sensor_sync")
                ])
                _ = try? await client.call(APICall(resource: "runtime", method: "sync", alias: "runtime_sync"))
            }

            // 2. Current state.
            let live = try await client.batch([
                APICall(resource: "thermostat", method: "read_id",
                        arguments: ["attributes": ["inactive": 0]], alias: "thermostat"),
                APICall(resource: "sensor", method: "read_id",
                        arguments: ["attributes": ["inactive": 0]], alias: "sensor")
            ])
            var snap = Snapshot()
            snap.thermostats = (live["thermostat"] ?? .null).array
                .compactMap(Thermostat.init(json:))
                .sorted { $0.id < $1.id }
            guard let thermostat = snap.thermostats.first(where: { $0.id == prefs.selectedThermostatId })
                    ?? snap.thermostats.first else {
                throw BeestatError.api(code: nil, message: "No thermostats found on this beestat account.")
            }
            snap.thermostat = thermostat
            snap.sensors = (live["sensor"] ?? .null).array
                .compactMap(Sensor.init(json:))
                .filter { $0.thermostatId == thermostat.id && $0.inUse }
                .sorted { ($0.isThermostat ? 0 : 1, $0.name) < ($1.isThermostat ? 0 : 1, $1.name) }

            // 3. History: 36h of intervals, 60 days of summaries, 24h per sensor.
            var history: [APICall] = [
                APICall(resource: "runtime_thermostat", method: "read",
                        arguments: ["attributes": [
                            "thermostat_id": thermostat.id,
                            "timestamp": ["operator": ">", "value": "-36 hours"]
                        ]], alias: "runtime"),
                APICall(resource: "runtime_thermostat_summary", method: "read_id",
                        arguments: ["attributes": [
                            "thermostat_id": thermostat.id,
                            "date": ["operator": ">=", "value": "-60 days"]
                        ]], alias: "summary")
            ]
            for sensor in snap.sensors {
                history.append(APICall(resource: "runtime_sensor", method: "read",
                                       arguments: ["attributes": [
                                           "sensor_id": sensor.id,
                                           "timestamp": ["operator": ">", "value": "-24 hours"]
                                       ]], alias: "sensor_\(sensor.id)"))
            }
            let past = try await client.batch(history)
            snap.runtime = (past["runtime"] ?? .null).array
                .compactMap(RuntimeSample.init(json:))
                .map { $0.normalized(hasHeatPump: thermostat.hasHeatPump) }
                .sorted { $0.date < $1.date }
            snap.days = (past["summary"] ?? .null).array
                .compactMap { DaySummary(json: $0, timeZone: thermostat.timeZone) }
                .map { d in
                    guard !thermostat.hasHeatPump else { return d }
                    var d = d
                    d.heat += d.aux
                    d.aux = 0
                    return d
                }
                .sorted { $0.date < $1.date }
            for sensor in snap.sensors {
                snap.sensorHistory[sensor.id] = (past["sensor_\(sensor.id)"] ?? .null).array
                    .compactMap(SensorSample.init(json:))
                    .sorted { $0.date < $1.date }
            }

            apply(snap)
            lastUpdated = Date()
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func apply(_ snap: Snapshot) {
        snapshot = snap
        stats = Stats(snapshot: snap, prefs: prefs)
    }

    func recomputeStats() { stats = Stats(snapshot: snapshot, prefs: prefs) }

    // MARK: Units

    /// beestat stores temperatures in °F.
    var useCelsius: Bool {
        switch prefs.unit {
        case .fahrenheit: return false
        case .celsius: return true
        case .auto: return snapshot.thermostat?.temperatureUnit == "°C"
        }
    }

    func temp(_ f: Double?) -> Double? {
        guard let f else { return nil }
        return useCelsius ? (f - 32) * 5 / 9 : f
    }

    func tempDelta(_ f: Double) -> Double { useCelsius ? f * 5 / 9 : f }

    func tempString(_ f: Double?, decimals: Int = 0, unit: Bool = false) -> String {
        guard let t = temp(f) else { return "—" }
        let s = String(format: "%.\(decimals)f°", t)
        return unit ? s + (useCelsius ? "C" : "F") : s
    }
}
