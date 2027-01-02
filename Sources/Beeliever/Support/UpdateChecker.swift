import AppKit
import Observation

/// Asks GitHub once a week whether a newer release exists, and installs it when
/// the user says so.
@MainActor
@Observable
final class UpdateChecker {
    static let releasesPage = URL(string: "https://github.com/gtharp/Beeliever/releases")!
    private static let latestAPI = URL(string: "https://api.github.com/repos/gtharp/Beeliever/releases/latest")!
    private static let interval: TimeInterval = 7 * 86400

    enum Status: Equatable, Sendable { case idle, checking, upToDate, failed, installing, notInstalled(String) }

    /// nil when run outside the .app bundle (`swift run`).
    let currentVersion: String?

    private(set) var status = Status.idle
    private(set) var latestVersion: String? { didSet { d?.set(latestVersion, forKey: "updateLatestVersion") } }
    private(set) var lastCheck: Date? { didSet { d?.set(lastCheck, forKey: "updateLastCheck") } }
    private var dismissedVersion: String? { didSet { d?.set(dismissedVersion, forKey: "updateDismissedVersion") } }
    var automatic: Bool {
        didSet {
            d?.set(automatic, forKey: "updateAutomatic")
            if automatic { Task { await checkIfDue() } }
        }
    }

    @ObservationIgnored private let d: UserDefaults?
    @ObservationIgnored private nonisolated(unsafe) var pollTask: Task<Void, Never>?

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        config.urlCache = nil
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
        config.httpAdditionalHeaders = [
            "Accept": "application/vnd.github+json",
            "User-Agent": "Beeliever-macOS/\(version)"
        ]
        return URLSession(configuration: config)
    }()

    init(persistent: Bool = true, currentVersion: String? = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) {
        let d: UserDefaults? = persistent ? .standard : nil
        self.d = d
        self.currentVersion = currentVersion
        latestVersion = d?.string(forKey: "updateLatestVersion")
        lastCheck = d?.object(forKey: "updateLastCheck") as? Date
        dismissedVersion = d?.string(forKey: "updateDismissedVersion")
        automatic = d?.object(forKey: "updateAutomatic") as? Bool ?? true
    }

    deinit {
        pollTask?.cancel()
    }

    /// The newer version, if there is one.
    var available: String? {
        guard let latestVersion, let currentVersion,
              Self.isVersion(latestVersion, newerThan: currentVersion) else { return nil }
        return latestVersion
    }

    /// The version to show in the dashboard banner: hidden once dismissed.
    var bannerVersion: String? { available == dismissedVersion ? nil : available }

    /// False when updating means downloading by hand: this copy can't be replaced, or a try just failed.
    var canInstall: Bool {
        if case .notInstalled = status { return false }
        return SelfUpdate.isPossible
    }

    var isBusy: Bool { status == .checking || status == .installing }

    /// Installs the newest release and restarts, or opens its page where that isn't possible.
    func update() async {
        guard !isBusy else { return }
        guard canInstall, let currentVersion else {
            NSWorkspace.shared.open(Self.releasesPage)
            return
        }
        status = .installing
        do {
            guard let download = try await Self.newestRelease().download else { throw SelfUpdate.Problem("The release has no download yet.") }
            try await SelfUpdate.install(download) { Self.isVersion($0, newerThan: currentVersion) }
            try await SelfUpdate.relaunch()
        } catch {
            status = .notInstalled(error.localizedDescription)
        }
    }

    func dismissBanner() { dismissedVersion = available }

    func start() {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            await self?.checkIfDue()
            // Only looks at the clock each hour (with 10m tolerance for coalescing);
            // it contacts GitHub when a week has passed, or to retry after a failure.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3600), tolerance: .seconds(600), clock: .continuous)
                guard !Task.isCancelled, let self else { break }
                await self.checkIfDue()
            }
        }
    }

    func checkIfDue() async {
        guard automatic, currentVersion != nil else { return }
        if let lastCheck, abs(Date().timeIntervalSince(lastCheck)) < Self.interval { return }
        await check()
    }

    func check() async {
        guard !isBusy else { return }
        status = .checking
        do {
            guard let version = Self.version(fromTag: try await Self.newestRelease().tag_name)
            else { throw URLError(.badServerResponse) }
            latestVersion = version
            lastCheck = Date()
            status = .upToDate
        } catch {
            status = .failed
        }
    }

    struct Release: Decodable {
        struct Asset: Decodable { let name: String, browser_download_url: URL }
        let tag_name: String
        let assets: [Asset]
        var download: URL? { assets.first { $0.name.hasSuffix(".zip") }?.browser_download_url }
    }

    private static func newestRelease() async throws -> Release {
        let request = URLRequest(url: latestAPI, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(Release.self, from: data)
    }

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
