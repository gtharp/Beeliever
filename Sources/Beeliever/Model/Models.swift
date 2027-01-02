import Foundation

// MARK: - Live state

struct Weather: Equatable, Sendable {
    var temperature: Double?
    var high: Double?
    var low: Double?
    var humidity: Double?
    var windSpeed: Double?
    var condition: String?

    var symbol: String {
        switch condition {
        case "sunny": return "sun.max.fill"
        case "few_clouds", "partly_cloudy": return "cloud.sun.fill"
        case "mostly_cloudy", "overcast", "cloudy": return "cloud.fill"
        case "drizzle", "rain", "showers": return "cloud.rain.fill"
        case "freezing_rain", "sleet", "snow", "flurries", "freezing_snow", "blizzard", "ice_pellets": return "cloud.snow.fill"
        case "thunderstorm": return "cloud.bolt.rain.fill"
        case "windy", "tornado": return "wind"
        case "fog", "haze", "smoke", "dust": return "cloud.fog.fill"
        default: return "thermometer.medium"
        }
    }
}

struct FilterInfo: Identifiable, Equatable, Sendable {
    var id: String { key }
    var key: String
    var lastChanged: String?
    var life: Double?
    var lifeUnits: String?
    var runtimeSeconds: Int

    var name: String {
        switch key {
        case "furnace": return "Furnace filter"
        case "humidifier": return "Humidifier pad"
        case "dehumidifier": return "Dehumidifier filter"
        case "ventilator": return "Ventilator filter"
        case "uv_lamp": return "UV lamp"
        default: return key.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    /// Fraction of life used, when it can be worked out.
    var used: Double? {
        guard let life, life > 0 else { return nil }
        if lifeUnits == "hour" {
            return max(0, Double(runtimeSeconds) / 3600 / life)
        }
        if lifeUnits == "month", let lastChanged, let date = Fmt.ymdDate(lastChanged, calendar: Fmt.utcCalendar) {
            let months = max(0, Date().timeIntervalSince(date)) / (30.44 * 86400)
            return months / life
        }
        return nil
    }
}

enum HVACActivity: Equatable, Sendable {
    case cooling(stage: Int)
    case heating(stage: Int)
    case auxHeat
    case fan
    case idle

    var label: String {
        switch self {
        case .cooling(let s): return s > 1 ? "Cooling · Stage \(s)" : "Cooling"
        case .heating(let s): return s > 1 ? "Heating · Stage \(s)" : "Heating"
        case .auxHeat: return "Aux heat"
        case .fan: return "Fan only"
        case .idle: return "Idle"
        }
    }

    var symbol: String {
        switch self {
        case .cooling: return "snowflake"
        case .heating: return "flame.fill"
        case .auxHeat: return "bolt.fill"
        case .fan: return "fan.fill"
        case .idle: return "house.fill"
        }
    }

    var isRunning: Bool { self != .idle }
}

struct Thermostat: Identifiable, Equatable, Sendable {
    var id: Int
    var name: String
    var temperature: Double?
    var humidity: Int?
    var setpointHeat: Double?
    var setpointCool: Double?
    var temperatureUnit: String?
    var timeZone: TimeZone
    var runningEquipment: [String]
    var weather: Weather
    var filters: [FilterInfo]
    var systemTypeCool: String?
    var systemTypeHeat: String?
    var dataEnd: Date?

    var activity: HVACActivity {
        let eq = Set(runningEquipment)
        if eq.contains("cool_2") { return .cooling(stage: 2) }
        if eq.contains("cool_1") { return .cooling(stage: 1) }
        if eq.contains("auxiliary_heat_1") || eq.contains("auxiliary_heat_2") || eq.contains("auxiliary_heat_3") {
            return .auxHeat
        }
        if eq.contains("heat_3") { return .heating(stage: 3) }
        if eq.contains("heat_2") { return .heating(stage: 2) }
        if eq.contains("heat_1") { return .heating(stage: 1) }
        if eq.contains("fan") { return .fan }
        return .idle
    }

    /// ecobee reports a conventional furnace/boiler in its "aux heat" slot.
    /// Only a heat pump has true auxiliary (backup) heat.
    var hasHeatPump: Bool { ["compressor", "geothermal"].contains(systemTypeHeat ?? "") }

    var accessoryRunning: [String] {
        runningEquipment.filter { ["humidifier", "dehumidifier", "ventilator", "economizer"].contains($0) }
    }
}

struct Sensor: Identifiable, Equatable, Sendable {
    var id: Int
    var thermostatId: Int
    var name: String
    var type: String?
    var temperature: Double?
    var humidity: Int?
    var occupancy: Bool?
    var inUse: Bool

    var isThermostat: Bool { type == "thermostat" }
}

// MARK: - History

/// One 5-minute interval from runtime_thermostat. Runtimes are seconds (0–300).
struct RuntimeSample: Identifiable, Equatable, Sendable {
    var id: Date { date }
    var date: Date
    var compressor1: Int
    var compressor2: Int
    var compressorMode: String?
    var aux1: Int
    var aux2: Int
    var fan: Int
    var systemMode: String?
    var indoorTemperature: Double?
    var indoorHumidity: Int?
    var outdoorTemperature: Double?
    var setpointCool: Double?
    var setpointHeat: Double?
    var climate: String?
    var event: String?

    var cool: Int { compressorMode == "cool" ? compressor1 + compressor2 : 0 }
    var heat: Int { compressorMode == "heat" ? compressor1 + compressor2 : 0 }
    var aux: Int { aux1 + aux2 }
    var anyConditioning: Int { max(cool, heat, aux) }

    /// For systems without a heat pump, ecobee's "aux" is the primary heat.
    func normalized(hasHeatPump: Bool) -> RuntimeSample {
        guard !hasHeatPump, aux > 0 else { return self }
        var s = self
        s.compressor1 = aux1
        s.compressor2 = aux2
        s.compressorMode = "heat"
        s.aux1 = 0
        s.aux2 = 0
        return s
    }

    var dominantActivity: HVACActivity {
        if aux > 0 { return .auxHeat }
        if cool > 0 { return .cooling(stage: compressor2 > 0 ? 2 : 1) }
        if heat > 0 { return .heating(stage: compressor2 > 0 ? 2 : 1) }
        if fan > 0 { return .fan }
        return .idle
    }
}

struct SensorSample: Identifiable, Equatable, Sendable {
    var id: Date { date }
    var date: Date
    var temperature: Double?
    var occupancy: Bool?
}

/// One day from runtime_thermostat_summary. Runtimes are seconds.
struct DaySummary: Identifiable, Equatable, Sendable {
    var id: String { dateString }
    var dateString: String
    var date: Date
    var cool: Int
    var heat: Int
    var aux: Int
    var fan: Int
    var avgOutdoor: Double?
    var minOutdoor: Double?
    var maxOutdoor: Double?
    var avgIndoor: Double?
    var coolingDegreeDays: Double
    var heatingDegreeDays: Double
    var sampleCount: Int
}

// MARK: - Parsing

enum Fmt {
    static let utcCalendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 0)!
        return c
    }()

    static func calendar(in tz: TimeZone) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = tz
        return c
    }

    /// Zero-allocation "YYYY-MM-DD" formatting in a given calendar.
    static func ymdString(from date: Date, calendar: Calendar) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        let y = comps.year ?? 0, m = comps.month ?? 0, d = comps.day ?? 0
        return "\(y)-\(m < 10 ? "0" : "")\(m)-\(d < 10 ? "0" : "")\(d)"
    }

    /// Zero-allocation "YYYY-MM-DD" parsing into start-of-day in a given calendar.
    static func ymdDate(_ s: String, calendar: Calendar) -> Date? {
        var copy = s
        let parts: (Int, Int, Int)? = copy.withUTF8 { b in
            guard b.count >= 10, b[4] == 45, b[7] == 45,
                  let y = parseInt(b, 0, 4),
                  let m = parseInt(b, 5, 2), (1...12).contains(m),
                  let d = parseInt(b, 8, 2), (1...31).contains(d)
            else { return nil }
            return (y, m, d)
        }
        guard let (y, m, d) = parts else { return nil }
        return calendar.date(from: DateComponents(year: y, month: m, day: d))
    }

    /// Fast zero-allocation parser for MySQL UTC ("YYYY-MM-DD HH:MM:SS") and
    /// ISO-8601 ("YYYY-MM-DDTHH:MM:SS[.sss][Z|±HH:MM|±HHMM]") timestamps.
    static func date(_ s: String?) -> Date? {
        guard var copy = s else { return nil }
        return copy.withUTF8 { b -> Date? in
            guard b.count >= 19,
                  b[4] == 45, b[7] == 45,
                  (b[10] == 32 || b[10] == 84), // ' ' or 'T'
                  b[13] == 58, b[16] == 58,
                  let y = parseInt(b, 0, 4),
                  let m = parseInt(b, 5, 2), (1...12).contains(m),
                  let d = parseInt(b, 8, 2), (1...31).contains(d),
                  let hh = parseInt(b, 11, 2), (0...23).contains(hh),
                  let mm = parseInt(b, 14, 2), (0...59).contains(mm),
                  let ss = parseInt(b, 17, 2), (0...60).contains(ss)
            else { return nil }

            var idx = 19
            if idx < b.count && b[idx] == 46 { // '.' fractional seconds
                idx += 1
                while idx < b.count && b[idx] >= 48 && b[idx] <= 57 { idx += 1 }
            }

            var tzOffset = 0
            if idx < b.count && (b[idx] == 43 || b[idx] == 45) { // '+' or '-'
                let sign = b[idx] == 43 ? 1 : -1
                if idx + 6 <= b.count, b[idx + 3] == 58,
                   let oh = parseInt(b, idx + 1, 2), let om = parseInt(b, idx + 4, 2) {
                    tzOffset = sign * (oh * 3600 + om * 60)
                } else if idx + 5 <= b.count,
                          let oh = parseInt(b, idx + 1, 2), let om = parseInt(b, idx + 3, 2) {
                    tzOffset = sign * (oh * 3600 + om * 60)
                }
            }
            let days = daysFromCivil(y: y, m: m, d: d)
            let epoch = days * 86_400 + hh * 3600 + mm * 60 + ss - tzOffset
            return Date(timeIntervalSince1970: TimeInterval(epoch))
        }
    }

    @inline(__always)
    private static func parseInt(_ b: UnsafeBufferPointer<UInt8>, _ start: Int, _ len: Int) -> Int? {
        var v = 0
        for i in start..<(start + len) {
            let c = b[i]
            guard c >= 48 && c <= 57 else { return nil }
            v = v * 10 + Int(c - 48)
        }
        return v
    }

    /// Howard Hinnant's civil-from-days formula: days since 1970-01-01.
    @inline(__always)
    private static func daysFromCivil(y: Int, m: Int, d: Int) -> Int {
        let yr = y - (m <= 2 ? 1 : 0)
        let era = (yr >= 0 ? yr : yr - 399) / 400
        let yoe = yr - era * 400
        let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }
}

extension Thermostat {
    init?(json j: JSON) {
        guard let id = j["thermostat_id"].int else { return nil }
        self.id = id
        name = j["name"].string ?? "Thermostat"
        temperature = j["temperature"].double
        humidity = j["humidity"].int
        setpointHeat = j["setpoint_heat"].double
        setpointCool = j["setpoint_cool"].double
        temperatureUnit = j["temperature_unit"].string
        timeZone = j["time_zone"].string.flatMap(TimeZone.init(identifier:)) ?? .current
        runningEquipment = j["running_equipment"].array.compactMap(\.string)
        let w = j["weather"]
        weather = Weather(
            temperature: w["temperature"].double,
            high: w["temperature_high"].double,
            low: w["temperature_low"].double,
            humidity: w["humidity_relative"].double,
            windSpeed: w["wind_speed"].double,
            condition: w["condition"].string
        )
        filters = j["filters"].object.map { key, f in
            FilterInfo(
                key: key,
                lastChanged: f["last_changed"].string,
                life: f["life"].double,
                lifeUnits: f["life_units"].string,
                runtimeSeconds: f["runtime"].int ?? 0
            )
        }.sorted { $0.key < $1.key }
        systemTypeCool = j["system_type_cool"].string
            ?? j["system_type"]["detected"]["cool"]["equipment"].string
        systemTypeHeat = j["system_type_heat"].string
            ?? j["system_type"]["detected"]["heat"]["equipment"].string
        dataEnd = Fmt.date(j["data_end"].string)
    }
}

extension Sensor {
    init?(json j: JSON) {
        guard let id = j["sensor_id"].int else { return nil }
        self.id = id
        thermostatId = j["thermostat_id"].int ?? 0
        name = j["name"].string ?? "Sensor"
        type = j["type"].string
        temperature = j["temperature"].double
        humidity = j["humidity"].int
        occupancy = j["occupancy"].bool
        inUse = j["in_use"].bool ?? false
    }
}

extension RuntimeSample {
    init?(json j: JSON) {
        guard let date = Fmt.date(j["timestamp"].string) else { return nil }
        self.date = date
        compressor1 = j["compressor_1"].int ?? 0
        compressor2 = j["compressor_2"].int ?? 0
        compressorMode = j["compressor_mode"].string
        aux1 = j["auxiliary_heat_1"].int ?? 0
        aux2 = j["auxiliary_heat_2"].int ?? 0
        fan = j["fan"].int ?? 0
        systemMode = j["system_mode"].string
        indoorTemperature = j["indoor_temperature"].double
        indoorHumidity = j["indoor_humidity"].int
        outdoorTemperature = j["outdoor_temperature"].double
        setpointCool = j["setpoint_cool"].double
        setpointHeat = j["setpoint_heat"].double
        climate = j["climate"].string
        event = j["event"].string
    }
}

extension SensorSample {
    init?(json j: JSON) {
        guard let date = Fmt.date(j["timestamp"].string) else { return nil }
        self.date = date
        temperature = j["temperature"].double
        occupancy = j["occupancy"].bool
    }
}

extension DaySummary {
    init?(json j: JSON, calendar: Calendar) {
        guard let ds = j["date"].string, let date = Fmt.ymdDate(ds, calendar: calendar) else { return nil }
        dateString = ds
        self.date = date
        cool = (j["sum_compressor_cool_1"].int ?? 0) + (j["sum_compressor_cool_2"].int ?? 0)
        heat = (j["sum_compressor_heat_1"].int ?? 0) + (j["sum_compressor_heat_2"].int ?? 0)
        aux = (j["sum_auxiliary_heat_1"].int ?? 0) + (j["sum_auxiliary_heat_2"].int ?? 0)
        fan = j["sum_fan"].int ?? 0
        avgOutdoor = j["avg_outdoor_temperature"].double
        minOutdoor = j["min_outdoor_temperature"].double
        maxOutdoor = j["max_outdoor_temperature"].double
        avgIndoor = j["avg_indoor_temperature"].double
        coolingDegreeDays = j["sum_cooling_degree_days"].double ?? 0
        heatingDegreeDays = j["sum_heating_degree_days"].double ?? 0
        sampleCount = j["count"].int ?? 0
    }
}
