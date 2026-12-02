import Foundation

struct Cycle: Identifiable, Equatable {
    var id: Date { start }
    var start: Date
    var end: Date
    var seconds: Int
    var activity: HVACActivity
    var duration: TimeInterval { end.timeIntervalSince(start) }
}

/// Everything derived from a Snapshot, computed once per refresh.
struct Stats: Equatable {
    var calendar: Calendar
    var startOfToday: Date
    var elapsedToday: TimeInterval

    var todayCool = 0, todayHeat = 0, todayAux = 0, todayFan = 0
    var yesterdaySameTime = 0            // cool+heat+aux seconds by this time yesterday
    var todayConditioning: Int { todayCool + todayHeat + todayAux }

    var todaySamples: [RuntimeSample] = []
    var cyclesToday: [Cycle] = []
    var currentCycle: Cycle?             // trailing cycle if still running in the data
    var lastCycleEnd: Date?
    var lastSampleDate: Date?

    var indoorHighToday: Double?, indoorLowToday: Double?
    var outdoorHighToday: Double?, outdoorLowToday: Double?

    /// Daily series (oldest first) with today rebuilt from live intervals.
    var days: [DaySummary] = []
    var week: [DaySummary] { Array(days.suffix(7)) }
    var priorWeek: [DaySummary] { Array(days.dropLast(7).suffix(7)) }
    var month: [DaySummary] { Array(days.suffix(30)) }

    var costToday = 0.0, costWeek = 0.0, costMonth = 0.0

    /// Cooling minutes added per 1°F of average outdoor temperature (last 30 days).
    var coolingSlope: Double?
    var heatingSlope: Double?

    var warmestSensor: Sensor?, coolestSensor: Sensor?

    static let empty = Stats(calendar: .current, startOfToday: Calendar.current.startOfDay(for: Date()), elapsedToday: 0)

    init(calendar: Calendar, startOfToday: Date, elapsedToday: TimeInterval) {
        self.calendar = calendar
        self.startOfToday = startOfToday
        self.elapsedToday = elapsedToday
    }

    init(snapshot s: Snapshot, prefs: Preferences, now: Date = Date()) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = s.thermostat?.timeZone ?? .current
        calendar = cal
        startOfToday = cal.startOfDay(for: now)
        elapsedToday = now.timeIntervalSince(startOfToday)

        todaySamples = s.runtime.filter { $0.date >= startOfToday }
        for r in todaySamples {
            todayCool += r.cool; todayHeat += r.heat; todayAux += r.aux; todayFan += r.fan
        }
        let startOfYesterday = startOfToday.addingTimeInterval(-86400)
        yesterdaySameTime = s.runtime
            .filter { $0.date >= startOfYesterday && $0.date < startOfYesterday.addingTimeInterval(elapsedToday) }
            .reduce(0) { $0 + $1.cool + $1.heat + $1.aux }

        lastSampleDate = s.runtime.last?.date

        // Cycles: runs of consecutive intervals with conditioning running.
        var cycles: [Cycle] = []
        var open: Cycle?
        var previousDate: Date?
        for r in s.runtime {
            let gap = previousDate.map { r.date.timeIntervalSince($0) > 330 } ?? false
            if r.anyConditioning > 0 && !gap {
                if open == nil {
                    open = Cycle(start: r.date, end: r.date.addingTimeInterval(300), seconds: 0, activity: r.dominantActivity)
                }
                open!.end = r.date.addingTimeInterval(300)
                open!.seconds += r.anyConditioning
            } else {
                if let c = open { cycles.append(c) }
                open = nil
                if r.anyConditioning > 0 {
                    open = Cycle(start: r.date, end: r.date.addingTimeInterval(300), seconds: r.anyConditioning, activity: r.dominantActivity)
                }
            }
            previousDate = r.date
        }
        if let c = open {
            cycles.append(c)
            currentCycle = c
        }
        lastCycleEnd = cycles.last?.end
        let today = startOfToday
        cyclesToday = cycles.filter { $0.end > today }

        let indoor = todaySamples.compactMap(\.indoorTemperature)
        indoorHighToday = indoor.max(); indoorLowToday = indoor.min()
        let outdoor = todaySamples.compactMap(\.outdoorTemperature)
        outdoorHighToday = outdoor.max(); outdoorLowToday = outdoor.min()

        // Days: summaries, with today replaced by what the intervals say.
        let fmt = Fmt.ymd(in: cal.timeZone)
        let todayString = fmt.string(from: now)
        var days = s.days.filter { $0.dateString != todayString }
        if !todaySamples.isEmpty {
            days.append(DaySummary(
                dateString: todayString, date: startOfToday,
                cool: todayCool, heat: todayHeat, aux: todayAux, fan: todayFan,
                avgOutdoor: outdoor.isEmpty ? nil : outdoor.reduce(0, +) / Double(outdoor.count),
                minOutdoor: outdoorLowToday, maxOutdoor: outdoorHighToday,
                avgIndoor: indoor.isEmpty ? nil : indoor.reduce(0, +) / Double(indoor.count),
                coolingDegreeDays: 0, heatingDegreeDays: 0, sampleCount: todaySamples.count))
        }
        // Fill any missing days in the last 30 so charts have a steady axis.
        var byDate = Dictionary(days.map { ($0.dateString, $0) }, uniquingKeysWith: { a, _ in a })
        for offset in 0..<30 {
            let d = cal.date(byAdding: .day, value: -offset, to: startOfToday)!
            let key = fmt.string(from: d)
            if byDate[key] == nil {
                byDate[key] = DaySummary(dateString: key, date: d, cool: 0, heat: 0, aux: 0, fan: 0,
                                         avgOutdoor: nil, minOutdoor: nil, maxOutdoor: nil, avgIndoor: nil,
                                         coolingDegreeDays: 0, heatingDegreeDays: 0, sampleCount: 0)
            }
        }
        self.days = byDate.values.sorted { $0.date < $1.date }

        let coolPerHour = prefs.coolingKW * prefs.pricePerKWh
        let gas = prefs.usesGasHeat(thermostat: s.thermostat)
        let heatPerHour = prefs.heatingCostPerHour(gas: gas)
        func cost(_ d: [DaySummary]) -> Double {
            d.reduce(0) { total, day in
                total + Double(day.cool) / 3600 * coolPerHour
                      + Double(day.heat + day.aux) / 3600 * heatPerHour
            }
        }
        costToday = cost(self.days.filter { $0.dateString == todayString })
        costWeek = cost(Array(self.days.suffix(7)))
        costMonth = cost(Array(self.days.suffix(30)))

        let fitDays = self.days.suffix(31).dropLast() // full days only
        coolingSlope = Self.slope(fitDays.filter { $0.cool > 0 }.compactMap { d in d.avgOutdoor.map { ($0, Double(d.cool) / 60) } })
        heatingSlope = Self.slope(fitDays.filter { $0.heat + $0.aux > 0 }.compactMap { d in d.avgOutdoor.map { ($0, Double(d.heat + d.aux) / 60) } })

        let roomSensors = s.sensors.filter { $0.temperature != nil }
        let roomTemps = roomSensors.compactMap(\.temperature)
        if roomSensors.count > 1, (roomTemps.max() ?? 0) - (roomTemps.min() ?? 0) >= 1 {
            warmestSensor = roomSensors.max { ($0.temperature ?? 0) < ($1.temperature ?? 0) }
            coolestSensor = roomSensors.min { ($0.temperature ?? 0) < ($1.temperature ?? 0) }
        }
    }

    var dutyCycleCool: Double { elapsedToday > 0 ? Double(todayCool) / elapsedToday : 0 }
    var dutyCycleHeat: Double { elapsedToday > 0 ? Double(todayHeat + todayAux) / elapsedToday : 0 }
    var dutyCycleFan: Double { elapsedToday > 0 ? Double(todayFan) / elapsedToday : 0 }

    var longestCycleToday: Cycle? { cyclesToday.max { $0.duration < $1.duration } }

    var averageCycleToday: TimeInterval? {
        cyclesToday.isEmpty ? nil : cyclesToday.reduce(0) { $0 + $1.duration } / Double(cyclesToday.count)
    }

    /// Change vs this time yesterday, as a fraction. nil if yesterday was zero.
    var vsYesterday: Double? {
        // A near-idle yesterday makes the percentage meaningless (e.g. +729%).
        guard yesterdaySameTime >= 900 else { return nil }
        return Double(todayConditioning - yesterdaySameTime) / Double(yesterdaySameTime)
    }

    var weekConditioning: Int { week.reduce(0) { $0 + $1.cool + $1.heat + $1.aux } }
    var priorWeekConditioning: Int { priorWeek.reduce(0) { $0 + $1.cool + $1.heat + $1.aux } }
    var vsLastWeek: Double? {
        guard priorWeekConditioning > 0 else { return nil }
        return Double(weekConditioning - priorWeekConditioning) / Double(priorWeekConditioning)
    }

    var busiestDay: DaySummary? { month.max { ($0.cool + $0.heat + $0.aux) < ($1.cool + $1.heat + $1.aux) } }

    /// Is the season mostly about cooling? Drives which numbers lead.
    var coolingSeason: Bool {
        let w = week
        return w.reduce(0) { $0 + $1.cool } >= w.reduce(0) { $0 + $1.heat + $1.aux }
    }

    private static func slope(_ points: [(Double, Double)]) -> Double? {
        guard points.count >= 5 else { return nil }
        let n = Double(points.count)
        let sx = points.reduce(0) { $0 + $1.0 }, sy = points.reduce(0) { $0 + $1.1 }
        let sxx = points.reduce(0) { $0 + $1.0 * $1.0 }, sxy = points.reduce(0) { $0 + $1.0 * $1.1 }
        let denom = n * sxx - sx * sx
        guard abs(denom) > 0.0001 else { return nil }
        return (n * sxy - sx * sy) / denom
    }

    static func == (a: Stats, b: Stats) -> Bool {
        a.startOfToday == b.startOfToday && a.todaySamples == b.todaySamples && a.days == b.days
            && a.costToday == b.costToday && a.warmestSensor == b.warmestSensor
    }
}

// MARK: - Formatting helpers

enum Dur {
    /// 3h 12m, 45m, 0m
    static func short(_ seconds: Int) -> String { short(TimeInterval(seconds)) }
    static func short(_ seconds: TimeInterval) -> String {
        let m = Int((seconds / 60).rounded())
        if m >= 60 { return "\(m / 60)h \(String(format: "%02d", m % 60))m" }
        return "\(m)m"
    }
    static func hours(_ seconds: Int) -> Double { Double(seconds) / 3600 }
}
