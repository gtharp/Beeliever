import XCTest
@testable import Beeliever

@MainActor
final class SnapshotterTests: XCTestCase {
    func testRenderingKeepsThemeAndMenuBarStyle() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let prefs = Preferences(persistent: false)
        prefs.demoMode = true
        prefs.theme = .ecobee
        prefs.menuBarStyle = .minimal
        Snapshotter.render(store: Store(prefs: prefs), prefs: prefs, updates: UpdateChecker(persistent: false),
                           to: folder.appendingPathComponent("a.png").path)

        XCTAssertEqual(prefs.theme, .ecobee)
        XCTAssertEqual(prefs.menuBarStyle, .minimal)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, 5)
    }
}
