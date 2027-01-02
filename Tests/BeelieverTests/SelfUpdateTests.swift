import XCTest
@testable import Beeliever

final class SelfUpdateTests: XCTestCase {
    /// An app signed by nobody in particular, with the version and identifier of a real update.
    private func makeApp() throws -> URL {
        let app = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).app")
        addTeardownBlock { try? FileManager.default.removeItem(at: app) }
        let macOS = app.appendingPathComponent("Contents/MacOS")
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
        try FileManager.default.copyItem(atPath: "/usr/bin/true", toPath: macOS.appendingPathComponent("Fake").path)
        let info = ["CFBundleIdentifier": "com.beeliever.mac", "CFBundleExecutable": "Fake", "CFBundleShortVersionString": "99.0"]
        try (info as NSDictionary).write(to: app.appendingPathComponent("Contents/Info.plist"))
        let sign = Process()
        sign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        sign.arguments = ["--force", "--sign", "-", app.path]
        sign.standardError = FileHandle.nullDevice
        try sign.run()
        sign.waitUntilExit()
        XCTAssertEqual(sign.terminationStatus, 0)
        return app
    }

    func testRefusesAppsFromAnyoneElse() throws {
        let rule = try SelfUpdate.requirement(id: "com.beeliever.mac", team: "ABCDE12345")
        XCTAssertThrowsError(try SelfUpdate.verify(makeApp(), against: rule) { _ in true })
        // Properly signed, but by Apple.
        XCTAssertThrowsError(try SelfUpdate.verify(URL(fileURLWithPath: "/System/Applications/Calculator.app"), against: rule) { _ in true })
    }

    func testRefusesVersionsThatAreNotNewer() throws {
        let app = try makeApp()
        var anyone: SecRequirement?
        SecRequirementCreateWithString("identifier \"com.beeliever.mac\"" as CFString, [], &anyone)
        let rule = try XCTUnwrap(anyone)
        XCTAssertNoThrow(try SelfUpdate.verify(app, against: rule) { UpdateChecker.isVersion($0, newerThan: "98.1") })
        XCTAssertThrowsError(try SelfUpdate.verify(app, against: rule) { UpdateChecker.isVersion($0, newerThan: "99.0") })
        // Changed after signing.
        try Data("x".utf8).write(to: app.appendingPathComponent("Contents/extra"))
        XCTAssertThrowsError(try SelfUpdate.verify(app, against: rule) { _ in true })
    }

    func testFindsTheZipInARelease() throws {
        let json = #"{"tag_name":"v1.4","assets":[{"name":"notes.txt","browser_download_url":"https://example.com/a"},{"name":"Beeliever-1.4-apple-silicon.zip","browser_download_url":"https://example.com/b.zip"}]}"#
        XCTAssertEqual(try JSONDecoder().decode(UpdateChecker.Release.self, from: Data(json.utf8)).download?.lastPathComponent, "b.zip")
    }
}
