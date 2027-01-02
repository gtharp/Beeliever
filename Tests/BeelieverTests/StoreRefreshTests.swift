import XCTest
@testable import Beeliever

@MainActor
final class StoreRefreshTests: XCTestCase {
    private var server: FakeBeestat!
    private var prefs: Preferences!
    private var store: Store!

    override func setUp() async throws {
        server = FakeBeestat()
        prefs = Preferences(persistent: false)
        prefs.apiKey = "keyA"
        store = Store(prefs: prefs, transport: server.transport)
    }

    private var thermostatId: Int? { store.snapshot.thermostat?.id }
    private var yesterdayCooling: Int? { store.stats.days.dropLast().last?.cool }

    private func assertLoaded(_ id: Int, line: UInt = #line) {
        XCTAssertEqual(thermostatId, id, line: line)
        XCTAssertNil(store.lastError, line: line)
        XCTAssertFalse(store.isLoading, line: line)
    }

    /// Starts a refresh, changes settings while it is stuck waiting on the
    /// server, then refreshes again and lets everything finish.
    private func refreshWhileChanging(_ change: () -> Void) async throws {
        await server.hold()
        let first = Task { await store.refresh() }
        try await server.waitForRequest()
        change()
        let second = Task { await store.refresh() }
        await Task.yield()
        await server.release()
        await second.value
        await first.value
    }

    // MARK: Daily totals

    func testYesterdayCorrectsItselfAfterMidnight() async {
        await server.setYesterdaySettled(false)
        await store.refresh()
        XCTAssertEqual(yesterdayCooling, 3600)

        await server.setYesterdaySettled(true)
        await store.refresh()
        XCTAssertEqual(yesterdayCooling, 7200)
    }

    func testSettledTotalsAreCachedUntilManualSync() async {
        await store.refresh()
        await server.clearCalls()
        await store.refresh()
        var calls = await server.calls
        XCTAssertFalse(calls.contains("keyA:runtime_thermostat_summary.read_id"))
        XCTAssertEqual(yesterdayCooling, 7200)

        await store.refresh(forceSummary: true)
        calls = await server.calls
        XCTAssertTrue(calls.contains("keyA:runtime_thermostat_summary.read_id"))
    }

    // MARK: Changing accounts

    func testRealKeyWorksAfterDemoMode() async {
        prefs.demoMode = true
        await store.refresh()
        XCTAssertEqual(thermostatId, 1)

        prefs.demoMode = false
        await store.refresh()
        assertLoaded(501)
    }

    func testNewKeyLoadsAndSyncsThatAccount() async {
        await store.refresh()
        prefs.apiKey = "keyB"
        await store.refresh()
        assertLoaded(601)
        let calls = await server.calls
        XCTAssertTrue(calls.contains("keyB:runtime.sync"))
    }

    // MARK: Changes during a refresh

    func testSwitchingThermostatMidRefresh() async throws {
        await store.refresh()
        try await refreshWhileChanging { prefs.selectedThermostatId = 502 }
        assertLoaded(502)
    }

    func testNewKeyMidRefresh() async throws {
        try await refreshWhileChanging { prefs.apiKey = "keyB" }
        assertLoaded(601)
    }

    func testBadKeyMidRefreshReportsError() async throws {
        try await refreshWhileChanging { prefs.apiKey = "bad" }
        XCTAssertEqual(store.lastError, "Session is expired. (10203)")
        XCTAssertFalse(store.isLoading)
    }

    func testDemoModeMidRefreshIsNotOverwritten() async throws {
        try await refreshWhileChanging { prefs.demoMode = true }
        assertLoaded(1)
    }

    func testRepeatRefreshesShareOneRequest() async throws {
        try await refreshWhileChanging {}
        assertLoaded(501)
        let calls = await server.calls
        XCTAssertEqual(calls.filter { $0 == "keyA:thermostat.read_id" }.count, 1)
    }

    func testForceSummaryReplacesInFlightNormalRefresh() async throws {
        await store.refresh()
        await server.clearCalls()
        await server.hold()
        let first = Task { await store.refresh() }
        try await server.waitForRequest()
        let manual = Task { await store.refresh(forceSummary: true) }
        await Task.yield()
        await server.release()
        await manual.value
        await first.value

        assertLoaded(501)
        let calls = await server.calls
        XCTAssertTrue(calls.contains("keyA:runtime_thermostat_summary.read_id"))
    }

    // MARK: Light (Eco) mode

    func testEcoMinimalRefreshSkipsSensorsAndSummaries() async {
        prefs.efficiencyMode = .eco
        prefs.showRuntimeInMenuBar = false
        await store.refresh(minimal: true)

        assertLoaded(501)
        let calls = await server.calls
        XCTAssertTrue(calls.contains("keyA:thermostat.read_id"))
        XCTAssertFalse(calls.contains("keyA:sensor.read_id"))
        XCTAssertFalse(calls.contains("keyA:runtime_sensor.read"))
        XCTAssertFalse(calls.contains("keyA:runtime_thermostat.read"))
        XCTAssertFalse(calls.contains("keyA:runtime_thermostat_summary.read_id"))
    }

    func testEcoMinimalRefreshIncludesRuntimeWhenShownInMenuBar() async {
        prefs.efficiencyMode = .eco
        prefs.showRuntimeInMenuBar = true
        await store.refresh(minimal: true)

        assertLoaded(501)
        let calls = await server.calls
        XCTAssertTrue(calls.contains("keyA:thermostat.read_id"))
        XCTAssertTrue(calls.contains("keyA:runtime_thermostat.read"))
        XCTAssertFalse(calls.contains("keyA:sensor.read_id"))
        XCTAssertFalse(calls.contains("keyA:runtime_sensor.read"))
        XCTAssertFalse(calls.contains("keyA:runtime_thermostat_summary.read_id"))
    }

    func testFullRefreshUpgradesInFlightMinimalRefresh() async throws {
        prefs.efficiencyMode = .eco
        await server.hold()
        let minimal = Task { await store.refresh(minimal: true) }
        try await server.waitForRequest()
        let full = Task { await store.refresh(minimal: false) }
        await Task.yield()
        await server.release()
        await full.value
        await minimal.value

        assertLoaded(501)
        let calls = await server.calls
        XCTAssertTrue(calls.contains("keyA:sensor.read_id"))
        XCTAssertTrue(calls.contains("keyA:runtime_thermostat_summary.read_id"))
    }

    func testDashboardClosedInEcoModeTrimsSensorHistory() async {
        prefs.efficiencyMode = .eco
        await store.refresh(minimal: false)
        XCTAssertFalse(store.snapshot.sensorHistory.isEmpty)

        store.dashboardClosed()
        XCTAssertTrue(store.snapshot.sensorHistory.isEmpty)
        XCTAssertEqual(store.snapshot.thermostat?.id, 501)
    }
}
