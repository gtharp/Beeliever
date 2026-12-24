import Foundation
import Observation

/// Asks GitHub once a week whether a newer release exists. It only tells the
/// user; downloading and replacing the app is up to them.
@MainActor
@Observable
final class UpdateChecker {
    static let releasesPage = URL(string: "https://github.com/gtharp/Beeliever/releases")!
    private static let latestAPI = URL(string: "https://api.github.com/repos/gtharp/Beeliever/releases/latest")!
    private static let interval: TimeInterval = 7 * 86400

    enum Status: Equatable { case idle, checking, upToDate, failed }

    /// nil when run outside the .app bundle (`swift run`).
    let currentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String

    private(set) var status = Status.idle
    private(set) var latestVersion: String? { didSet { d.set(latestVersion, forKey: "updateLatestVersion") } }
    private(set) var lastCheck: Date? { didSet { d.set(lastCheck, forKey: "updateLastCheck") } }
    private var dismissedVersion: String? { didSet { d.set(dismissedVersion, forKey: "updateDismissedVersion") } }
    var automatic: Bool {
        didSet {
            d.set(automatic, forKey: "updateAutomatic")
            if automatic { Task { await checkIfDue() } }
        }
    }

    @ObservationIgnored private let d = UserDefaults.standard
    @ObservationIgnored private var timer: Timer?

    init() {
        let d = UserDefaults.standard
        latestVersion = d.string(forKey: "updateLatestVersion")
        lastCheck = d.object(forKey: "updateLastCheck") as? Date
        dismissedVersion = d.string(forKey: "updateDismissedVersion")
        automatic = d.object(forKey: "updateAutomatic") as? Bool ?? true
    }

    /// The newer version, if there is one.
    var available: String? {
        guard let latestVersion, let currentVersion,
              Self.isVersion(latestVersion, newerThan: currentVersion) else { return nil }
        return latestVersion
    }

    /// The version to show in the dashboard banner: hidden once dismissed.
    var bannerVersion: String? { available == dismissedVersion ? nil : available }

    func dismissBanner() { dismissedVersion = available }

    func start() {
        Task { await checkIfDue() }
        // Only looks at the clock each hour (so sleep doesn't matter); it
        // contacts GitHub when a week has passed, or to retry after a failure.
        let timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.checkIfDue() }
        }
        timer.tolerance = 600
        self.timer = timer
    }

    func checkIfDue() async {
        guard automatic, currentVersion != nil else { return }
        if let lastCheck, abs(Date().timeIntervalSince(lastCheck)) < Self.interval { return }
        await check()
    }

    func check() async {
        guard status != .checking else { return }
        status = .checking
        do {
            var request = URLRequest(url: Self.latestAPI, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("Beeliever-macOS", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession(configuration: .ephemeral).data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let version = Self.version(fromTag: try JSONDecoder().decode(Release.self, from: data).tag_name)
            else { throw URLError(.badServerResponse) }
            latestVersion = version
            lastCheck = Date()
            status = .upToDate
        } catch {
            status = .failed
        }
    }

    private struct Release: Decodable { let tag_name: String }

    /// "v1.2" → "1.2". nil for anything that isn't a plain dotted number.
    nonisolated static func version(fromTag tag: String) -> String? {
        let v = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        let parts = v.split(separator: ".", omittingEmptySubsequences: false)
        return parts.allSatisfy({ Int($0) != nil }) ? v : nil
    }

    /// Compares number by number, so 1.10 is newer than 1.9 and 1.0.0 equals 1.0.
    nonisolated static func isVersion(_ a: String, newerThan b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }
        let y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }
}
