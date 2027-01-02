import AppKit
import Foundation
import Observation

/// Everything the UI shows for one thermostat.
struct Snapshot: Equatable, Sendable {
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
    private(set) var isDashboardOpen = false

    private static let isDemoLaunch = CommandLine.arguments.contains("--demo")

    @ObservationIgnored private let transport: BeestatClient.Transport?
    @ObservationIgnored private nonisolated(unsafe) var pollTask: Task<Void, Never>?
    @ObservationIgnored private nonisolated(unsafe) var workspaceObservers: [NSObjectProtocol] = []
    @ObservationIgnored private nonisolated(unsafe) var powerStateObserver: NSObjectProtocol?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var isDisplayAsleep = false
    @ObservationIgnored private var hasFullHistory = false
    @ObservationIgnored private var lastSyncRequest: Date?
    /// Daily summaries settle shortly after midnight, then hold for the day (today
    /// is built from live 5m intervals). nil until they have settled.
    @ObservationIgnored private var cachedSummaryKey: String?
    @ObservationIgnored private var cachedDays: [DaySummary] = []
    @ObservationIgnored private var running: (source: Source, forceSummary: Bool, task: Task<Void, Never>)?
    /// The account the current snapshot came from. nil for demo data.
    @ObservationIgnored private var loadedAccount: Account?

    private struct Account: Equatable {
        var baseURL: URL
        var apiKey: String
    }

    /// The settings that decide what a refresh fetches.
    private struct Source: Equatable {
        var account: Account
        var thermostatId: Int
        var minimal: Bool
        var includeTodayRuntime: Bool
    }

    init(prefs: Preferences, transport: BeestatClient.Transport? = nil) {
        self.prefs = prefs
        self.transport = transport
        if prefs.demoMode || Self.isDemoLaunch {
            apply(DemoData.make())
            hasFullHistory = true
        }
    }

    deinit {
        pollTask?.cancel()
        let ws = NSWorkspace.shared.notificationCenter
        for token in workspaceObservers { ws.removeObserver(token) }
        if let powerStateObserver { NotificationCenter.default.removeObserver(powerStateObserver) }
    }

    func start() {
        guard !started else { return }
        started = true
        installSystemObservers()
        Task { await refresh(minimal: shouldUseMinimalBackgroundPoll) }
        reschedule()
    }

    /// Whether background polling should skip heavy history & sensor sparklines.
    var shouldUseMinimalBackgroundPoll: Bool {
        prefs.efficiencyMode.isEco && !isDashboardOpen
    }

    /// Effective background polling interval and timer-coalescing tolerance.
    var effectivePollSchedule: (interval: TimeInterval, tolerance: TimeInterval) {
        let baseMinutes = prefs.efficiencyMode.isEco ? max(10, prefs.refreshMinutes) : max(1, prefs.refreshMinutes)
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        let minutes = (prefs.efficiencyMode.isEco && lowPower) ? baseMinutes * 2 : baseMinutes
        let interval = TimeInterval(minutes * 60)
        let fraction = (prefs.efficiencyMode.isEco || lowPower) ? 0.25 : 0.15
        let tolerance = min(prefs.efficiencyMode.isEco ? 180 : 60, interval * fraction)
        return (interval, tolerance)
    }

    func reschedule() {
        pollTask?.cancel()
        pollTask = nil
        guard started, !isDisplayAsleep else { return }
        let schedule = effectivePollSchedule
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(schedule.interval),
                                      tolerance: .seconds(schedule.tolerance),
                                      clock: .continuous)
                guard !Task.isCancelled, let self else { break }
                guard !self.isDisplayAsleep else { break }
                await self.refresh(minimal: self.shouldUseMinimalBackgroundPoll)
            }
        }
    }

    func dashboardOpened() {
        isDashboardOpen = true
        refreshIfStale()
    }

    func dashboardClosed() {
        isDashboardOpen = false
        if prefs.efficiencyMode.isEco && !prefs.demoMode && !Self.isDemoLaunch {
            // Release per-room 24h sparkline histories while idle in Eco mode.
            if !snapshot.sensorHistory.isEmpty {
                snapshot.sensorHistory = [:]
                hasFullHistory = false
            }
        }
    }

    /// Refresh when the panel opens, if data is stale or we only loaded minimal Eco telemetry.
    func refreshIfStale() {
        if !hasFullHistory && !prefs.demoMode && !Self.isDemoLaunch {
            Task { await refresh(minimal: false) }
            return
        }
        guard let lastUpdated else { Task { await refresh(minimal: false) }; return }
        if Date().timeIntervalSince(lastUpdated) > 60 {
            Task { await refresh(minimal: false) }
        }
    }

    private func installSystemObservers() {
        let ws = NSWorkspace.shared.notificationCenter
        let sleepNames: [Notification.Name] = [
            NSWorkspace.screensDidSleepNotification,
            NSWorkspace.willSleepNotification
        ]
        for name in sleepNames {
            workspaceObservers.append(ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in self?.handleDisplaySleep() }
            })
        }
        let wakeNames: [Notification.Name] = [
            NSWorkspace.screensDidWakeNotification,
            NSWorkspace.didWakeNotification
        ]
        for name in wakeNames {
            workspaceObservers.append(ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in self?.handleDisplayWake() }
            })
        }
        powerStateObserver = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.reschedule() }
        }
    }

    private func handleDisplaySleep() {
        isDisplayAsleep = true
        pollTask?.cancel()
        pollTask = nil
    }

    private func handleDisplayWake() {
        let wasAsleep = isDisplayAsleep
        isDisplayAsleep = false
        guard started else { return }
        reschedule()
        if wasAsleep {
            let age = lastUpdated.map { Date().timeIntervalSince($0) } ?? .infinity
            if age > 60 {
                Task { await refresh(minimal: shouldUseMinimalBackgroundPoll) }
            }
        }
    }

    /// Returns once data for the current settings has loaded or failed. Joins a
    /// refresh already running for the same settings; replaces one that isn't
    /// (or when upgrading from minimal to full, or forcing a summary refresh).
    func refresh(forceSummary: Bool = false, minimal: Bool = false) async {
        if prefs.demoMode || Self.isDemoLaunch {
            cancelRunning()
            apply(DemoData.make())
            loadedAccount = nil
            hasFullHistory = true
            lastUpdated = Date()
            lastError = nil
            return
        }
        guard prefs.hasKey else {
            cancelRunning()
            lastError = BeestatError.missingKey.errorDescription
            return
        }

        let source = Source(
            account: Account(baseURL: prefs.resolvedBaseURL, apiKey: prefs.apiKey),
            thermostatId: prefs.selectedThermostatId,
            minimal: minimal,
            includeTodayRuntime: minimal ? prefs.showRuntimeInMenuBar : true
        )

        let needsReplace: Bool = {
            guard let current = running else { return true }
            if current.source.account != source.account || current.source.thermostatId != source.thermostatId {
                return true
            }
            if current.source.minimal && !source.minimal { return true }
            if current.source.minimal && source.minimal && !current.source.includeTodayRuntime && source.includeTodayRuntime {
                return true
            }
            if forceSummary && !current.forceSummary { return true }
            return false
        }()

        if needsReplace {
            cancelRunning()
            isLoading = true
            running = (source, forceSummary, Task { await load(source, forceSummary: forceSummary) })
        }
        // Loops in case the refresh being waited on is itself replaced.
        while let current = running { await current.task.value }
    }

    private func cancelRunning() {
        running?.task.cancel()
        running = nil
        isLoading = false
    }

    private func load(_ source: Source, forceSummary: Bool) async {
        // Thermostat ids and cached days only mean something within one account:
        // beestat rejects the whole request if it names someone else's thermostat.
        let sameAccount = loadedAccount == source.account
        if !sameAccount { lastSyncRequest = nil }

        var client = BeestatClient(baseURL: source.account.baseURL, apiKey: source.account.apiKey)
        if let transport { client.transport = transport }
        let shouldSync = lastSyncRequest.map { Date().timeIntervalSince($0) > 170 } ?? true
        if shouldSync { lastSyncRequest = Date() }
        let useCache = sameAccount && !forceSummary

        let result: Result<FetchResult, Error>
        do {
            // Run networking, JSON parsing, sorting, and Stats computation off MainActor.
            if source.minimal {
                result = .success(try await Self.fetchMinimal(
                    client: client,
                    shouldSync: shouldSync,
                    selectedThermostatId: source.thermostatId,
                    includeTodayRuntime: source.includeTodayRuntime,
                    costConfig: CostConfig(prefs: prefs),
                    prevSnapshot: sameAccount ? snapshot : Snapshot(),
                    prevSummaryKey: useCache ? cachedSummaryKey : nil,
                    prevDays: useCache ? cachedDays : []
                ))
            } else {
                result = .success(try await Self.fetchAndCompute(
                    client: client,
                    shouldSync: shouldSync,
                    selectedThermostatId: source.thermostatId,
                    costConfig: CostConfig(prefs: prefs),
                    prevThermostat: sameAccount ? snapshot.thermostat : nil,
                    prevSensorIds: sameAccount ? snapshot.sensors.map(\.id) : [],
                    prevSummaryKey: useCache ? cachedSummaryKey : nil,
                    prevDays: useCache ? cachedDays : []
                ))
            }
        } catch {
            result = .failure(error)
        }

        // Replaced by a newer refresh, which now owns all of this state.
        guard !Task.isCancelled else { return }
        running = nil
        isLoading = false
        switch result {
        case .success(let fetched):
            loadedAccount = source.account
            cachedSummaryKey = fetched.summaryKey
            cachedDays = fetched.days
            snapshot = fetched.snapshot
            stats = fetched.stats
            hasFullHistory = !source.minimal
            lastUpdated = Date()
            lastError = nil
        case .failure(let error):
            lastError = error.localizedDescription
        }
    }

    private struct FetchResult: Sendable {
        var snapshot: Snapshot
        var stats: Stats
        /// nil while the daily summaries can still change, so they get fetched again.
        var summaryKey: String?
        var days: [DaySummary]
    }

    /// Lightweight background fetch for Eco mode: fetches only live thermostat status
    /// (and today's runtime only if displayed in the menu bar), skipping room sensors & 60d summaries.
    private nonisolated static func fetchMinimal(
        client: BeestatClient,
        shouldSync: Bool,
        selectedThermostatId: Int,
        includeTodayRuntime: Bool,
        costConfig: CostConfig,
        prevSnapshot: Snapshot,
        prevSummaryKey: String?,
        prevDays: [DaySummary]
    ) async throws -> FetchResult {
        if shouldSync {
            var syncCalls = [APICall(resource: "thermostat", method: "sync", alias: "thermostat_sync")]
            if includeTodayRuntime {
                syncCalls.append(APICall(resource: "runtime", method: "sync", alias: "runtime_sync"))
            }
            _ = try? await client.batch(syncCalls)
        }

        let liveCall = APICall(resource: "thermostat", method: "read_id",
                               arguments: ["attributes": ["inactive": 0]], alias: "thermostat")
        let liveJSON = try await client.call(liveCall)

        var snap = prevSnapshot
        snap.thermostats = liveJSON.array
            .compactMap(Thermostat.init(json:))
            .sorted { $0.id < $1.id }
        guard let thermostat = snap.thermostats.first(where: { $0.id == selectedThermostatId })
                ?? snap.thermostats.first else {
            throw BeestatError.api(code: nil, message: "No thermostats found on this beestat account.")
        }
        let switchedThermostat = prevSnapshot.thermostat?.id != thermostat.id
        snap.thermostat = thermostat
        if switchedThermostat {
            snap.sensors = []
            snap.runtime = []
            snap.sensorHistory = [:]
            snap.days = []
        }

        if includeTodayRuntime {
            let runtimeCall = APICall(
                resource: "runtime_thermostat",
                method: "read",
                arguments: ["attributes": [
                    "thermostat_id": .int(thermostat.id),
                    "timestamp": ["operator": ">", "value": "-24 hours"]
                ]],
                alias: "runtime"
            )
            let runtimeJSON = try await client.call(runtimeCall)
            snap.runtime = runtimeJSON.array
                .compactMap(RuntimeSample.init(json:))
                .map { $0.normalized(hasHeatPump: thermostat.hasHeatPump) }
                .sorted { $0.date < $1.date }
        }

        let computedStats = Stats(snapshot: snap, costConfig: costConfig)
        return FetchResult(
            snapshot: snap,
            stats: computedStats,
            summaryKey: switchedThermostat ? nil : prevSummaryKey,
            days: switchedThermostat ? [] : prevDays
        )
    }

    private nonisolated static func fetchAndCompute(
        client: BeestatClient,
        shouldSync: Bool,
        selectedThermostatId: Int,
        costConfig: CostConfig,
        prevThermostat: Thermostat?,
        prevSensorIds: [Int],
        prevSummaryKey: String?,
        prevDays: [DaySummary]
    ) async throws -> FetchResult {
        // 1. Single combined sync batch (saves a full round trip vs separate thermostat/runtime syncs).
        if shouldSync {
            _ = try? await client.batch([
                APICall(resource: "thermostat", method: "sync", alias: "thermostat_sync"),
                APICall(resource: "sensor", method: "sync", alias: "sensor_sync"),
                APICall(resource: "runtime", method: "sync", alias: "runtime_sync")
            ])
        }

        let liveCalls = [
            APICall(resource: "thermostat", method: "read_id",
                    arguments: ["attributes": ["inactive": 0]], alias: "thermostat"),
            APICall(resource: "sensor", method: "read_id",
                    arguments: ["attributes": ["inactive": 0]], alias: "sensor")
        ]

        // 2. If we already know the active thermostat & sensors, fetch live + history concurrently!
        let canSpeculate = prevThermostat != nil && (selectedThermostatId == 0 || selectedThermostatId == prevThermostat!.id)
        let live: [String: JSON]
        var past: [String: JSON]
        let speculatedThermostatId: Int?
        let speculatedSensorIds: Set<Int>
        let speculatedNeedSummary: Bool

        if canSpeculate, let prevT = prevThermostat {
            let cal = Fmt.calendar(in: prevT.timeZone)
            let expectedKey = "\(prevT.id):\(Fmt.ymdString(from: Date(), calendar: cal))"
            let needSummary = prevSummaryKey != expectedKey || prevDays.isEmpty
            let specHistory = buildHistoryCalls(thermostatId: prevT.id, sensorIds: prevSensorIds, includeSummary: needSummary)
            async let liveReq = client.batch(liveCalls)
            async let pastReq = client.batch(specHistory)
            live = try await liveReq
            past = try await pastReq
            speculatedThermostatId = prevT.id
            speculatedSensorIds = Set(prevSensorIds)
            speculatedNeedSummary = needSummary
        } else {
            live = try await client.batch(liveCalls)
            past = [:]
            speculatedThermostatId = nil
            speculatedSensorIds = []
            speculatedNeedSummary = false
        }

        var snap = Snapshot()
        snap.thermostats = (live["thermostat"] ?? .null).array
            .compactMap(Thermostat.init(json:))
            .sorted { $0.id < $1.id }
        guard let thermostat = snap.thermostats.first(where: { $0.id == selectedThermostatId })
                ?? snap.thermostats.first else {
            throw BeestatError.api(code: nil, message: "No thermostats found on this beestat account.")
        }
        snap.thermostat = thermostat
        snap.sensors = (live["sensor"] ?? .null).array
            .compactMap(Sensor.init(json:))
            .filter { $0.thermostatId == thermostat.id && $0.inUse }
            .sorted { ($0.isThermostat ? 0 : 1, $0.name) < ($1.isThermostat ? 0 : 1, $1.name) }

        let cal = Fmt.calendar(in: thermostat.timeZone)
        let summaryKey = "\(thermostat.id):\(Fmt.ymdString(from: Date(), calendar: cal))"
        let needSummary = prevSummaryKey != summaryKey || prevDays.isEmpty

        // 3. Fetch any history not already fetched speculatively (cold start, thermostat change, or new sensor).
        if speculatedThermostatId != thermostat.id {
            let calls = buildHistoryCalls(thermostatId: thermostat.id, sensorIds: snap.sensors.map(\.id), includeSummary: needSummary)
            past = try await client.batch(calls)
        } else {
            var missingCalls: [APICall] = []
            if needSummary && !speculatedNeedSummary {
                missingCalls.append(APICall(resource: "runtime_thermostat_summary", method: "read_id",
                                            arguments: ["attributes": [
                                                "thermostat_id": .int(thermostat.id),
                                                "date": ["operator": ">=", "value": "-60 days"]
                                            ]], alias: "summary"))
            }
            for sensor in snap.sensors where !speculatedSensorIds.contains(sensor.id) {
                missingCalls.append(APICall(resource: "runtime_sensor", method: "read",
                                            arguments: ["attributes": [
                                                "sensor_id": .int(sensor.id),
                                                "timestamp": ["operator": ">", "value": "-24 hours"]
                                            ]], alias: "sensor_\(sensor.id)"))
            }
            if !missingCalls.isEmpty {
                let extra = try await client.batch(missingCalls)
                for (k, v) in extra { past[k] = v }
            }
        }

        snap.runtime = (past["runtime"] ?? .null).array
            .compactMap(RuntimeSample.init(json:))
            .map { $0.normalized(hasHeatPump: thermostat.hasHeatPump) }
            .sorted { $0.date < $1.date }

        let parsedDays: [DaySummary]
        if let summaryJSON = past["summary"] {
            parsedDays = summaryJSON.array
                .compactMap { DaySummary(json: $0, calendar: cal) }
                .map { d in
                    guard !thermostat.hasHeatPump else { return d }
                    var d = d
                    d.heat += d.aux
                    d.aux = 0
                    return d
                }
                .sorted { $0.date < $1.date }
        } else {
            parsedDays = prevDays
        }
        snap.days = parsedDays

        for sensor in snap.sensors {
            snap.sensorHistory[sensor.id] = (past["sensor_\(sensor.id)"] ?? .null).array
                .compactMap(SensorSample.init(json:))
                .sorted { $0.date < $1.date }
        }

        // ecobee's data lags, so just after midnight yesterday's total is still
        // short. beestat finishes yesterday in the same pass that creates today's
        // row, so the summaries are safe to cache once that row exists.
        let today = Fmt.ymdString(from: Date(), calendar: cal)
        let settled = parsedDays.contains { $0.dateString == today }

        let computedStats = Stats(snapshot: snap, costConfig: costConfig)
        return FetchResult(snapshot: snap, stats: computedStats,
                           summaryKey: settled ? summaryKey : nil, days: parsedDays)
    }

    private nonisolated static func buildHistoryCalls(thermostatId: Int, sensorIds: [Int], includeSummary: Bool) -> [APICall] {
        var history: [APICall] = [
            APICall(resource: "runtime_thermostat", method: "read",
                    arguments: ["attributes": [
                        "thermostat_id": .int(thermostatId),
                        "timestamp": ["operator": ">", "value": "-36 hours"]
                    ]], alias: "runtime")
        ]
        if includeSummary {
            history.append(APICall(resource: "runtime_thermostat_summary", method: "read_id",
                                   arguments: ["attributes": [
                                       "thermostat_id": .int(thermostatId),
                                       "date": ["operator": ">=", "value": "-60 days"]
                                   ]], alias: "summary"))
        }
        for id in sensorIds {
            history.append(APICall(resource: "runtime_sensor", method: "read",
                                   arguments: ["attributes": [
                                       "sensor_id": .int(id),
                                       "timestamp": ["operator": ">", "value": "-24 hours"]
                                   ]], alias: "sensor_\(id)"))
        }
        return history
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
