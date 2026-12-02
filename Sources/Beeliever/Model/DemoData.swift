import Foundation

/// Realistic made-up data so the app can be previewed without an API key
/// (Settings → Demo mode, or launch with --demo).
enum DemoData {
    static func make(now: Date = Date()) -> Snapshot {
        var rng = SeededRandom(seed: 42)
        let tz = TimeZone(identifier: "America/Chicago")!
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz

        func outdoor(at date: Date) -> Double {
            let hour = Double(cal.component(.hour, from: date)) + Double(cal.component(.minute, from: date)) / 60
            return 79 + 10 * sin((hour - 9) / 24 * 2 * .pi)
        }

        // Simulate a cooling thermostat: 5-minute steps over 36 hours.
        let end = Date(timeIntervalSince1970: floor(now.timeIntervalSince1970 / 300) * 300)
        var t = end.addingTimeInterval(-36 * 3600)
        var indoor = 74.0
        var cooling = false
        var runtime: [RuntimeSample] = []
        while t <= end {
            let out = outdoor(at: t)
            let hour = cal.component(.hour, from: t)
            let setpoint: Double = (hour >= 22 || hour < 6) ? 72 : (hour >= 8 && hour < 17 ? 76 : 74)
            if indoor > setpoint + 0.5 { cooling = true }
            if indoor < setpoint - 0.5 { cooling = false }
            let gain = (out - indoor) * 0.014 + rng.next(-0.03, 0.03)
            indoor += gain - (cooling ? 0.38 : 0)
            let secs = cooling ? 300 : 0
            runtime.append(RuntimeSample(
                date: t, compressor1: cooling ? (out > 86 ? 120 : secs) : 0,
                compressor2: cooling && out > 86 ? 180 : 0,
                compressorMode: cooling ? "cool" : "off", aux1: 0, aux2: 0,
                fan: cooling ? 300 : (hour % 3 == 0 ? 60 : 0),
                systemMode: "cool", indoorTemperature: (indoor * 10).rounded() / 10,
                indoorHumidity: Int(46 + rng.next(-2, 2)),
                outdoorTemperature: (out * 10).rounded() / 10,
                setpointCool: setpoint, setpointHeat: 66,
                climate: hour >= 22 || hour < 6 ? "Sleep" : (hour >= 8 && hour < 17 ? "Away" : "Home"),
                event: nil))
            t = t.addingTimeInterval(300)
        }
        // Make sure the demo shows the AC running right now.
        for i in max(0, runtime.count - 4)..<runtime.count {
            runtime[i].compressor1 = 300; runtime[i].compressorMode = "cool"; runtime[i].fan = 300
        }

        let thermostat = Thermostat(
            id: 1, name: "Main Floor", temperature: (indoor * 10).rounded() / 10, humidity: 47,
            setpointHeat: 66, setpointCool: runtime.last?.setpointCool ?? 74,
            temperatureUnit: "°F", timeZone: tz, runningEquipment: ["cool_1", "fan"],
            weather: Weather(temperature: outdoor(at: now).rounded(), high: 89, low: 69, humidity: 58,
                             windSpeed: 9, condition: "few_clouds"),
            filters: [FilterInfo(key: "furnace", lastChanged: Fmt.ymd.string(from: now.addingTimeInterval(-58 * 86400)),
                                 life: 3, lifeUnits: "month", runtimeSeconds: 690_000)],
            systemTypeCool: "compressor", systemTypeHeat: "gas", dataEnd: end)

        let rooms: [(String, String, Double)] = [
            ("Main Floor", "thermostat", 0), ("Primary Bedroom", "ecobee3_remote_sensor", -0.8),
            ("Office", "ecobee3_remote_sensor", 1.4), ("Game Room", "ecobee3_remote_sensor", 2.9),
            ("Nursery", "ecobee3_remote_sensor", -0.3)
        ]
        var sensors: [Sensor] = []
        var sensorHistory: [Int: [SensorSample]] = [:]
        for (i, room) in rooms.enumerated() {
            let id = 100 + i
            sensors.append(Sensor(id: id, thermostatId: 1, name: room.0, type: room.1,
                                  temperature: ((indoor + room.2) * 10).rounded() / 10,
                                  humidity: room.1 == "thermostat" ? 47 : nil,
                                  occupancy: [true, false, true, false, false][i], inUse: true))
            sensorHistory[id] = runtime.suffix(288).map { r in
                let hour = cal.component(.hour, from: r.date)
                let drift = room.2 * (hour >= 12 && hour < 20 ? 1.3 : 0.8)
                return SensorSample(date: r.date,
                                    temperature: (((r.indoorTemperature ?? 74) + drift + rng.next(-0.2, 0.2)) * 10).rounded() / 10,
                                    occupancy: rng.next(0, 1) > 0.6)
            }
        }

        var days: [DaySummary] = []
        let fmt = Fmt.ymd(in: tz)
        for offset in (1...60).reversed() {
            let d = cal.date(byAdding: .day, value: -offset, to: cal.startOfDay(for: now))!
            let avgOut = 74 + 9 * sin(Double(offset) / 9) + rng.next(-3, 3)
            let coolHours = max(0, (avgOut - 62) * 0.42 + rng.next(-0.8, 0.8))
            days.append(DaySummary(dateString: fmt.string(from: d), date: d,
                                   cool: Int(coolHours * 3600), heat: avgOut < 62 ? Int(rng.next(0, 2) * 3600) : 0,
                                   aux: 0, fan: Int((coolHours + rng.next(1, 3)) * 3600),
                                   avgOutdoor: avgOut, minOutdoor: avgOut - 9, maxOutdoor: avgOut + 10,
                                   avgIndoor: 74 + rng.next(-0.5, 0.5),
                                   coolingDegreeDays: max(0, avgOut - 65), heatingDegreeDays: max(0, 65 - avgOut),
                                   sampleCount: 288))
        }

        return Snapshot(thermostats: [thermostat], thermostat: thermostat, sensors: sensors,
                        runtime: runtime, sensorHistory: sensorHistory, days: days)
    }
}

struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 11) / Double(1 << 53)
    }
    mutating func next(_ lo: Double, _ hi: Double) -> Double { lo + (hi - lo) * next() }
}
