import XCTest
@testable import Beeliever

final class CoreModelTests: XCTestCase {
    // MARK: JSON safety

    func testJSONIntAndStringHandleNonFiniteAndHugeNumbersSafely() {
        XCTAssertNil(JSON.number(.nan).int)
        XCTAssertNil(JSON.number(.infinity).int)
        XCTAssertNil(JSON.number(-.infinity).int)
        XCTAssertNil(JSON.number(1e30).int)
        XCTAssertNil(JSON.string("NaN").int)
        XCTAssertNil(JSON.string("Infinity").int)
        XCTAssertEqual(JSON.string("42").int, 42)
        XCTAssertEqual(JSON.number(42.0).string, "42")
        XCTAssertNotNil(JSON.number(1e30).string)
        XCTAssertNotNil(JSON.number(.infinity).string)
    }

    func testJSONFoundationObjectRoundTrip() throws {
        let payload: JSON = [
            "attributes": [
                "thermostat_id": .int(501),
                "inactive": 0,
                "flag": true,
                "timestamp": ["operator": ">", "value": "-24 hours"]
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: payload.foundationObject)
        let parsed = try JSON.parse(data: data)
        XCTAssertEqual(parsed["attributes"]["thermostat_id"].int, 501)
        XCTAssertEqual(parsed["attributes"]["inactive"].int, 0)
        XCTAssertEqual(parsed["attributes"]["flag"].bool, true)
        XCTAssertEqual(parsed["attributes"]["timestamp"]["value"].string, "-24 hours")
    }

    // MARK: Date parsing

    func testDateParsingFormatsAndValidation() {
        let utc = Fmt.date("2026-07-04 15:30:00")
        let isoZ = Fmt.date("2026-07-04T15:30:00Z")
        let isoFrac = Fmt.date("2026-07-04T10:30:00.123-05:00")
        let isoCompactOffset = Fmt.date("2026-07-04T10:30:00-0500")

        XCTAssertNotNil(utc)
        XCTAssertEqual(utc, isoZ)
        XCTAssertEqual(utc, isoFrac)
        XCTAssertEqual(utc, isoCompactOffset)

        XCTAssertNil(Fmt.date("2026-13-01 00:00:00"))
        XCTAssertNil(Fmt.date("2026-01-32 00:00:00"))
        XCTAssertNil(Fmt.date("2026-01-01 25:00:00"))
        XCTAssertNil(Fmt.date("not-a-date"))
        XCTAssertNil(Fmt.ymdDate("2026-13-01", calendar: Fmt.utcCalendar))
    }

    // MARK: Stats, DST & Dur

    func testStatsYesterdaySameTimeHandlesDSTSpringForward() {
        // America/Chicago sprang forward on 2026-03-08 (23-hour day).
        // On 2026-03-09 at 06:00 CDT, local start of yesterday was 2026-03-08 00:00 CST (23h before 2026-03-09 00:00 CDT).
        let tz = TimeZone(identifier: "America/Chicago")!
        let cal = Fmt.calendar(in: tz)
        let now = cal.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 6, minute: 0))!
        let yesterdayMidnight = cal.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 0, minute: 0))!
        let sampleAtYesterday0015 = yesterdayMidnight.addingTimeInterval(15 * 60)

        let thermostat = Thermostat(
            id: 1, name: "Home", temperature: 70, humidity: 45,
            setpointHeat: 68, setpointCool: 76, temperatureUnit: "°F",
            timeZone: tz, runningEquipment: [], weather: Weather(),
            filters: [], systemTypeCool: "compressor", systemTypeHeat: "gas", dataEnd: now
        )
        let sample = RuntimeSample(
            date: sampleAtYesterday0015, compressor1: 300, compressor2: 0,
            compressorMode: "heat", aux1: 0, aux2: 0, fan: 300,
            systemMode: "heat", indoorTemperature: 70, indoorHumidity: 45,
            outdoorTemperature: 40, setpointCool: 76, setpointHeat: 68,
            climate: "Sleep", event: nil
        )
        let snap = Snapshot(thermostats: [thermostat], thermostat: thermostat, runtime: [sample])
        let cost = CostConfig(coolingKW: 3.5, pricePerKWh: 0.15, heatSource: .gas,
                              furnaceBTU: 60000, gasPricePerCCF: 1.30, blowerKW: 0.5, heatingKW: 3.5)
        let stats = Stats(snapshot: snap, costConfig: cost, now: now)
        XCTAssertEqual(stats.yesterdaySameTime, 300)
    }

    func testStatsEquatableReflectsCostWeekChangesWhenTodayIsZero() {
        let now = Date()
        let cal = Fmt.calendar(in: .current)
        let yesterday = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: now))!
        let day = DaySummary(
            dateString: Fmt.ymdString(from: yesterday, calendar: cal), date: yesterday,
            cool: 7200, heat: 0, aux: 0, fan: 7200,
            avgOutdoor: 85, minOutdoor: 75, maxOutdoor: 95, avgIndoor: 74,
            coolingDegreeDays: 20, heatingDegreeDays: 0, sampleCount: 288
        )
        let snap = Snapshot(days: [day])
        let cheap = Stats(snapshot: snap, costConfig: CostConfig(coolingKW: 3.0, pricePerKWh: 0.10, heatSource: .gas, furnaceBTU: 60000, gasPricePerCCF: 1.0, blowerKW: 0.5, heatingKW: 3.0), now: now)
        let pricey = Stats(snapshot: snap, costConfig: CostConfig(coolingKW: 3.0, pricePerKWh: 0.30, heatSource: .gas, furnaceBTU: 60000, gasPricePerCCF: 1.0, blowerKW: 0.5, heatingKW: 3.0), now: now)
        XCTAssertEqual(cheap.costToday, 0)
        XCTAssertEqual(pricey.costToday, 0)
        XCTAssertNotEqual(cheap, pricey)
    }

    func testFilterUsedClampsNegativeFutureDatesAndDurHandlesEdgeCases() {
        let future = FilterInfo(key: "furnace", lastChanged: "2099-01-01", life: 3, lifeUnits: "month", runtimeSeconds: 0)
        XCTAssertEqual(future.used, 0)
        XCTAssertEqual(Dur.short(-120), "0m")
        XCTAssertEqual(Dur.short(Double.nan), "0m")
        XCTAssertEqual(Dur.short(Double.infinity), "0m")
        XCTAssertEqual(Dur.short(3660), "1h 01m")
    }

    // MARK: Preferences & UpdateChecker

    @MainActor
    func testPreferencesDefaultsAndURLValidation() {
        let prefs = Preferences(persistent: false)
        XCTAssertEqual(prefs.efficiencyMode, .full)

        prefs.baseURL = "spare-mac.local/api/"
        XCTAssertFalse(prefs.isBaseURLValid)
        XCTAssertEqual(prefs.resolvedBaseURL.absoluteString, Preferences.defaultBaseURL)

        prefs.baseURL = "http://spare-mac.local/api/"
        XCTAssertTrue(prefs.isBaseURLValid)
        XCTAssertEqual(prefs.resolvedBaseURL.absoluteString, "http://spare-mac.local/api/")

        prefs.pricePerKWh = -2.0
        XCTAssertGreaterThanOrEqual(prefs.heatingCostPerHour(gas: false), 0)
    }

    @MainActor
    func testUpdateCheckerVersionParsingAndComparison() {
        XCTAssertEqual(UpdateChecker.version(fromTag: "v1.5"), "1.5")
        XCTAssertEqual(UpdateChecker.version(fromTag: "1.5.2"), "1.5.2")
        XCTAssertNil(UpdateChecker.version(fromTag: "v1.5-beta"))
        XCTAssertTrue(UpdateChecker.isVersion("1.10", newerThan: "1.9"))
        XCTAssertFalse(UpdateChecker.isVersion("1.4.0", newerThan: "1.4"))

        let checker = UpdateChecker(persistent: false, currentVersion: "1.4")
        XCTAssertNil(checker.available)
    }
}
