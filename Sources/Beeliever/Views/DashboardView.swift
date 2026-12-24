import SwiftUI
import AppKit

struct DashboardView: View {
    @Environment(Store.self) private var store
    @Environment(Preferences.self) private var prefs
    @Environment(UpdateChecker.self) private var updates
    /// Off when rendering a snapshot image (ScrollView doesn't render offscreen).
    var scrollable = true

    var body: some View {
        VStack(spacing: 0) {
            HeaderBar()
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 8)

            if let version = updates.bannerVersion {
                UpdateBanner(version: version)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
            }

            if store.snapshot.thermostat == nil && !prefs.hasKey && !prefs.demoMode {
                OnboardingView().padding(14)
            } else if scrollable {
                ScrollView(.vertical, showsIndicators: false) { content }
                    .frame(height: 640)
            } else {
                content
            }

            FooterBar()
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
        }
        .frame(width: 400)
        .onAppear { store.refreshIfStale() }
    }

    private var content: some View {
        VStack(spacing: 10) {
            if let error = store.lastError, store.snapshot.thermostat != nil {
                ErrorBanner(message: error)
            }
            if store.snapshot.thermostat == nil {
                LoadingOrError()
            } else {
                HeroCard(animate: scrollable)
                RingsCard()
                HistoryCard()
                SensorsCard()
                InsightsCard()
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }
}

private struct HeaderBar: View {
    @Environment(Store.self) private var store
    @Environment(Preferences.self) private var prefs

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(LinearGradient(colors: [Color(red: 1, green: 0.78, blue: 0.2), Color(red: 0.98, green: 0.55, blue: 0.1)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: "hexagon.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 24, height: 24)

            VStack(alignment: .leading, spacing: 0) {
                if store.snapshot.thermostats.count > 1 {
                    Menu {
                        ForEach(store.snapshot.thermostats) { t in
                            Button(t.name) {
                                prefs.selectedThermostatId = t.id
                                Task { await store.refresh() }
                            }
                        }
                    } label: {
                        Text(store.snapshot.thermostat?.name ?? "Beeliever").font(.system(size: 13, weight: .semibold))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                } else {
                    Text(store.snapshot.thermostat?.name ?? "Beeliever")
                        .font(.system(size: 13, weight: .semibold))
                }
                Text(prefs.demoMode ? "Demo data" : "via beestat")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            RefreshButton()
        }
    }
}

private struct RefreshButton: View {
    @Environment(Store.self) private var store
    @State private var spin = 0.0

    var body: some View {
        Button {
            Task { await store.refresh() }
        } label: {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 12, weight: .semibold))
                .rotationEffect(.degrees(spin))
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color.primary.opacity(0.06)))
        }
        .buttonStyle(.plain)
        .help("Refresh now")
        .onChange(of: store.isLoading) { _, loading in
            if loading {
                withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) { spin = 360 }
            } else {
                withAnimation(.default) { spin = 0 }
            }
        }
    }
}

private struct FooterBar: View {
    @Environment(Store.self) private var store
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        HStack(spacing: 10) {
            TimelineView(.periodic(from: .now, by: 30)) { _ in
                Text(updatedText)
                    .font(.system(size: 10.5).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Spacer()
            footerButton("safari", "Open beestat") {
                NSWorkspace.shared.open(URL(string: "https://app.beestat.io/")!)
            }
            footerButton("gearshape", "Settings") {
                NSApp.activate(ignoringOtherApps: true)
                openSettings()
            }
            footerButton("power", "Quit Beeliever") { NSApp.terminate(nil) }
        }
    }

    private var updatedText: String {
        if store.isLoading { return "Updating…" }
        guard let d = store.lastUpdated else { return "Not updated yet" }
        let secs = Date().timeIntervalSince(d)
        return secs < 60 ? "Updated just now" : "Updated \(Int(secs / 60))m ago"
    }

    private func footerButton(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 24, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help(help)
    }
}

private struct UpdateBanner: View {
    @Environment(UpdateChecker.self) private var updates
    var version: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.down.circle.fill").foregroundStyle(Theme.cool)
            Text("Beeliever \(version) is available").font(.system(size: 11.5, weight: .medium))
            Spacer(minLength: 0)
            Button { NSWorkspace.shared.open(UpdateChecker.releasesPage) } label: {
                Text("Download")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9).padding(.vertical, 3)
                    .background(Capsule().fill(Theme.coolDeep))
            }
            .buttonStyle(.plain)
            .help("Open the download page on GitHub")
            Button { updates.dismissBanner() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Hide until the next version")
            .accessibilityLabel("Dismiss")
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 9).fill(Theme.cool.opacity(0.14)))
    }
}

private struct ErrorBanner: View {
    var message: String
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.outdoor)
            Text(message).font(.system(size: 11)).lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 9).fill(Theme.outdoor.opacity(0.12)))
    }
}

private struct LoadingOrError: View {
    @Environment(Store.self) private var store
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Card {
            VStack(spacing: 10) {
                if let error = store.lastError {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 26)).foregroundStyle(Theme.outdoor)
                    Text(error).font(.system(size: 12)).multilineTextAlignment(.center)
                    HStack {
                        Button("Try again") { Task { await store.refresh() } }
                        Button("Settings…") { NSApp.activate(ignoringOtherApps: true); openSettings() }
                    }
                } else {
                    ProgressView().controlSize(.small)
                    Text("Talking to beestat…").font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 30)
        }
    }
}
