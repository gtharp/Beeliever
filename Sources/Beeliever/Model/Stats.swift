import Foundation

struct Cycle: Identifiable, Equatable, Sendable {
    var id: Date { start }
    var start: Date
    var end: Date
    var seconds: Int
    var activity: HVACActivity
    var duration: TimeInterval { end.timeIntervalSince(start) }
}

/// Snapshot of cost-related settings so Stats can be computed off MainActor.
struct CostConfig: Sendable {
    var coolingKW: Double
    var pricePerKWh: Double
    var heatSource: HeatSourcePref
    var furnaceBTU: Double
    var gasPricePerCCF: Double
    var blowerKW: Double
    var heatingKW: Double

    init(
        coolingKW: Double,
        pricePerKWh: Double,
        heatSource: HeatSourcePref,
        furnaceBTU: Double,
        gasPricePerCCF: Double,
        blowerKW: Double,
        heatingKW: Double
    ) {
        self.coolingKW = max(0, coolingKW)
        self.pricePerKWh = max(0, pricePerKWh)
        self.heatSource = heatSource
        self.furnaceBTU = max(0, furnaceBTU)
        self.gasPricePerCCF = max(0, gasPricePerCCF)
        self.blowerKW = max(0, blowerKW)
        self.heatingKW = max(0, heatingKW)
    }

    @MainActor
    init(prefs: Preferences) {
        self.init(
            coolingKW: prefs.coolingKW,
            pricePerKWh: prefs.pricePerKWh,
            heatSource: prefs.heatSource,
            furnaceBTU: prefs.furnaceBTU,
            gasPricePerCCF: prefs.gasPricePerCCF,
            blowerKW: prefs.blowerKW,
            heatingKW: prefs.heatingKW
        )
    }

    func usesGasHeat(thermostat: Thermostat?) -> Bool {
        switch heatSource {
        case .gas: return true
        case .electric: return false
        case .auto: return !(thermostat?.hasHeatPump ?? false)
        }
    }

    func heatingCostPerHour(gas: Bool) -> Double {
        gas ? furnaceBTU / Preferences.btuPerCCF * gasPricePerCCF + blowerKW * pricePerKWh
            : heatingKW * pricePerKWh
    }
}

/// Everything derived from a Snapshot, computed once per refresh in a single pass.
struct Stats: Equatable, Sendable {
    var calendar: Calendar
    var startOfToday: Date
    var elapsedToday: TimeInterval

    var todayCool = 0, todayHeat = 0, todayAux = 0, todayFan = 0
    var yesterdaySameTime = 0
    var todayConditioning: Int { todayCool + todayHeat + todayAux }

    var todaySamples: [RuntimeSample] = []
    var cyclesToday: [Cycle] = []
    var longestCycleToday: Cycle?
    var averageCycleToday: TimeInterval?
    var currentCycle: Cycle?
    var lastCycleEnd: Date?
    var lastSampleDate: Date?

    var indoorHighToday: Double?, indoorLowToday: Double?
    var outdoorHighToday: Double?, outdoorLowToday: Double?

    /// Precomputed 24-hour chart data (avoids filtering/scanning on every hover).
    var day24Samples: [RuntimeSample] = []
    var day24Active: [RuntimeSample] = []
    var day24AnyHeat = false
    var day24AnyCool = false
    var day24MinTempF: Double?
    var day24MaxTempF: Double?

    /// Daily series (oldest first) with today rebuilt from live intervals.
    var days: [DaySummary] = []
    var week: [DaySummary] = []
    var priorWeek: [DaySummary] = []
    var month: [DaySummary] = []

    var weekConditioning = 0
    var priorWeekConditioning = 0
    var busiestDay: DaySummary?
    var coolingSeason = true

    var costToday = 0.0, costWeek = 0.0, costMonth = 0.0

    /// Cooling/heating minutes added per 1°F of average outdoor temperature (last 30 days).
    var coolingSlope: Double?
    var heatingSlope: Double?

    var warmestSensor: Sensor?, coolestSensor: Sensor?

    static let empty = Stats(calendar: .current, startOfToday: Calendar.current.startOfDay(for: Date()), elapsedToday: 0)

    init(calendar: Calendar, startOfToday: Date, elapsedToday: TimeInterval) {
        self.calendar = calendar
        self.startOfToday = startOfToday
        self.elapsedToday = elapsedToday
    }

    @MainActor
    init(snapshot s: Snapshot, prefs: Preferences, now: Date = Date()) {
        self.init(snapshot: s, costConfig: CostConfig(prefs: prefs), now: now)
    }

    init(snapshot s: Snapshot, costConfig: CostConfig, now: Date = Date()) {
        let cal = Fmt.calendar(in: s.thermostat?.timeZone ?? .current)
        calendar = cal
        startOfToday = cal.startOfDay(for: now)
        elapsedToday = now.timeIntervalSince(startOfToday)

        let startOfYesterday = cal.date(byAdding: .day, value: -1, to: startOfToday)
            ?? startOfToday.addingTimeInterval(-86_400)
        let yesterdayCutoff = startOfYesterday.addingTimeInterval(elapsedToday)
        let cutoff24 = now.addingTimeInterval(-24 * 3600)

        todaySamples.reserveCapacity(288)
        day24Samples.reserveCapacity(288)
        day24Active.reserveCapacity(120)

        var cycles: [Cycle] = []
        var open: Cycle?
        var previousDate: Date?

        var indoorSum = 0.0, indoorCount = 0
        var outdoorSum = 0.0, outdoorCount = 0
        var inHi: Double?, inLo: Double?
        var outHi: Double?, outLo: Double?
        var min24: Double?, max24: Double?

        // Single pass over runtime intervals for today, yesterday, cycles, and 24h chart cache.
        for r in s.runtime {
            let d = r.date
            if d >= startOfToday {
                todaySamples.append(r)
                todayCool += r.cool
                todayHeat += r.heat
                todayAux += r.aux
                todayFan += r.fan
                if let v = r.indoorTemperature {
                    indoorSum += v; indoorCount += 1
                    inHi = inHi.map { max($0, v) } ?? v
                    inLo = inLo.map { min($0, v) } ?? v
                }
                if let v = r.outdoorTemperature {
                    outdoorSum += v; outdoorCount += 1
                    outHi = outHi.map { max($0, v) } ?? v
                    outLo = outLo.map { min($0, v) } ?? v
                }
            } else if d >= startOfYesterday && d < yesterdayCutoff {
                yesterdaySameTime += r.cool + r.heat + r.aux
            }

            if d >= cutoff24 {
                day24Samples.append(r)
                if r.anyConditioning > 0 { day24Active.append(r) }
                let mode = r.systemMode ?? ""
                let showCool = mode == "cool" || mode == "auto"
                let showHeat = mode == "heat" || mode == "auto" || mode == "auxiliary_heat"
                if showCool { day24AnyCool = true }
                if showHeat { day24AnyHeat = true }

                @inline(__always) func track(_ v: Double?) {
                    guard let v else { return }
                    min24 = min24.map { min($0, v) } ?? v
                    max24 = max24.map { max($0, v) } ?? v
                }
                track(r.indoorTemperature)
                track(r.outdoorTemperature)
                if showCool { track(r.setpointCool) }
                if showHeat { track(r.setpointHeat) }
            }

            let gap = previousDate.map { d.timeIntervalSince($0) > 330 } ?? false
            if r.anyConditioning > 0 && !gap {
                if open == nil {
                    open = Cycle(start: d, end: d.addingTimeInterval(300), seconds: 0, activity: r.dominantActivity)
                }
                open!.end = d.addingTimeInterval(300)
                open!.seconds += r.anyConditioning
            } else {
                if let c = open { cycles.append(c) }
                open = nil
                if r.anyConditioning > 0 {
                    open = Cycle(start: d, end: d.addingTimeInterval(300), seconds: r.anyConditioning, activity: r.dominantActivity)
                }
            }
            previousDate = d
        }

        if let c = open {
            cycles.append(c)
            currentCycle = c
        }
        lastSampleDate = s.runtime.last?.date
        lastCycleEnd = cycles.last?.end
        cyclesToday = cycles.filter { $0.end > startOfToday }
        if !cyclesToday.isEmpty {
            var longest = cyclesToday[0]
            var totalDur = 0.0
            for c in cyclesToday {
                let dur = c.duration
                totalDur += dur
                if dur > longest.duration { longest = c }
            }
            longestCycleToday = longest
            averageCycleToday = totalDur / Double(cyclesToday.count)
        }

        indoorHighToday = inHi; indoorLowToday = inLo
        outdoorHighToday = outHi; outdoorLowToday = outLo
        day24MinTempF = min24; day24MaxTempF = max24

        // Days: summaries, with today replaced by live intervals.
        let todayString = Fmt.ymdString(from: now, calendar: cal)
        var byDate: [String: DaySummary] = Dictionary(minimumCapacity: max(s.days.count, 30))
        for d in s.days where d.dateString != todayString {
            if byDate[d.dateString] == nil { byDate[d.dateString] = d }
        }
        if !todaySamples.isEmpty {
            byDate[todayString] = DaySummary(
                dateString: todayString, date: startOfToday,
                cool: todayCool, heat: todayHeat, aux: todayAux, fan: todayFan,
                avgOutdoor: outdoorCount > 0 ? outdoorSum / Double(outdoorCount) : nil,
                minOutdoor: outLo, maxOutdoor: outHi,
                avgIndoor: indoorCount > 0 ? indoorSum / Double(indoorCount) : nil,
                coolingDegreeDays: 0, heatingDegreeDays: 0, sampleCount: todaySamples.count)
        }
        for offset in 0..<30 {
            let d = cal.date(byAdding: .day, value: -offset, to: startOfToday)!
            let key = Fmt.ymdString(from: d, calendar: cal)
            if byDate[key] == nil {
                byDate[key] = DaySummary(dateString: key, date: d, cool: 0, heat: 0, aux: 0, fan: 0,
                                         avgOutdoor: nil, minOutdoor: nil, maxOutdoor: nil, avgIndoor: nil,
                                         coolingDegreeDays: 0, heatingDegreeDays: 0, sampleCount: 0)
            }
        }
        let sortedDays = byDate.values.sorted { $0.date < $1.date }
        days = sortedDays
        week = Array(sortedDays.suffix(7))
        priorWeek = Array(sortedDays.dropLast(7).suffix(7))
        month = Array(sortedDays.suffix(30))

        var weekCool = 0, weekHeat = 0
        for d in week {
            weekCool += d.cool
            weekHeat += d.heat + d.aux
        }
        weekConditioning = weekCool + weekHeat
        coolingSeason = weekCool >= weekHeat
        priorWeekConditioning = priorWeek.reduce(0) { $0 + $1.cool + $1.heat + $1.aux }
        busiestDay = month.max { ($0.cool + $0.heat + $0.aux) < ($1.cool + $1.heat + $1.aux) }

        let coolPerHour = costConfig.coolingKW * costConfig.pricePerKWh
        let gas = costConfig.usesGasHeat(thermostat: s.thermostat)
        let heatPerHour = costConfig.heatingCostPerHour(gas: gas)
        @inline(__always) func cost(_ list: [DaySummary]) -> Double {
            var total = 0.0
            for day in list {
                total += Double(day.cool) / 3600 * coolPerHour
                      + Double(day.heat + day.aux) / 3600 * heatPerHour
            }
            return total
        }
        if let todayDay = byDate[todayString] {
            costToday = Double(todayDay.cool) / 3600 * coolPerHour
                      + Double(todayDay.heat + todayDay.aux) / 3600 * heatPerHour
        }
        costWeek = cost(week)
        costMonth = cost(month)

        let fitDays = sortedDays.suffix(31).dropLast()
        var coolPts: [(Double, Double)] = []
        var heatPts: [(Double, Double)] = []
        for d in fitDays {
            guard let out = d.avgOutdoor else { continue }
            if d.cool > 0 { coolPts.append((out, Double(d.cool) / 60)) }
            let h = d.heat + d.aux
            if h > 0 { heatPts.append((out, Double(h) / 60)) }
        }
        coolingSlope = Self.slope(coolPts)
        heatingSlope = Self.slope(heatPts)

        var warmest: Sensor?, coolest: Sensor?
        var sensorCount = 0
        for sensor in s.sensors {
            guard let t = sensor.temperature else { continue }
            sensorCount += 1
            if warmest == nil || t > (warmest?.temperature ?? -.infinity) { warmest = sensor }
            if coolest == nil || t < (coolest?.temperature ?? .infinity) { coolest = sensor }
        }
        if sensorCount > 1, let w = warmest?.temperature, let c = coolest?.temperature, w - c >= 1 {
            warmestSensor = warmest
            coolestSensor = coolest
        }
    }

    var dutyCycleCool: Double { elapsedToday > 0 ? min(1, Double(todayCool) / elapsedToday) : 0 }
    var dutyCycleHeat: Double { elapsedToday > 0 ? min(1, Double(todayHeat + todayAux) / elapsedToday) : 0 }
    var dutyCycleFan: Double { elapsedToday > 0 ? min(1, Double(todayFan) / elapsedToday) : 0 }

    /// Change vs this time yesterday, as a fraction. nil if yesterday was zero.
    var vsYesterday: Double? {
        guard yesterdaySameTime >= 900 else { return nil }
        return Double(todayConditioning - yesterdaySameTime) / Double(yesterdaySameTime)
    }

    var vsLastWeek: Double? {
        guard priorWeekConditioning > 0 else { return nil }
        return Double(weekConditioning - priorWeekConditioning) / Double(priorWeekConditioning)
    }

    private static func slope(_ points: [(Double, Double)]) -> Double? {
        guard points.count >= 5 else { return nil }
        let n = Double(points.count)
        var sx = 0.0, sy = 0.0, sxx = 0.0, sxy = 0.0
        for p in points {
            sx += p.0; sy += p.1
            sxx += p.0 * p.0; sxy += p.0 * p.1
        }
        let denom = n * sxx - sx * sx
        guard abs(denom) > 0.0001 else { return nil }
        return (n * sxy - sx * sy) / denom
    }
}

// MARK: - Formatting helpers

enum Dur {
    /// 3h 12m, 45m, 0m
    static func short(_ seconds: Int) -> String { short(TimeInterval(seconds)) }
    static func short(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite else { return "0m" }
        let m = max(0, Int((seconds / 60).rounded()))
        if m >= 60 { return "\(m / 60)h \(String(format: "%02d", m % 60))m" }
        return "\(m)m"
    }
    static func hours(_ seconds: Int) -> Double { Double(seconds) / 3600 }
}
