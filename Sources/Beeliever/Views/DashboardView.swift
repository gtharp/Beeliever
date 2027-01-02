import SwiftUI
import AppKit

struct DashboardView: View {
    @Environment(Store.self) private var store
    @Environment(Preferences.self) private var prefs
    @Environment(UpdateChecker.self) private var updates
    /// Off when rendering a snapshot image (ScrollView doesn't render offscreen).
    var scrollable = true

    @State private var liveWidth: Double = Preferences.defaultPopoverWidth
    @State private var liveHeight: Double = Preferences.defaultPopoverHeight
    @State private var edgeDragStartWidth: Double?
    @State private var edgeDragStartHeight: Double?

    private var isMatrix: Bool { prefs.theme.isMatrix }

    var body: some View {
        VStack(spacing: 0) {
            HeaderBar(animateCursor: scrollable)
                .padding(.horizontal, 14)
                .padding(.top, isMatrix ? 14 : 12)
                .padding(.bottom, isMatrix ? 10 : 8)

            if let version = updates.bannerVersion {
                UpdateBanner(version: version)
                    .padding(.horizontal, isMatrix ? 14 : 12)
                    .padding(.bottom, 10)
            }

            if store.snapshot.thermostat == nil && !prefs.hasKey && !prefs.demoMode {
                OnboardingView().padding(14)
            } else if scrollable {
                ScrollView(.vertical, showsIndicators: false) { content }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                content
            }

            FooterBar()
                .padding(.horizontal, 14)
                .padding(.vertical, isMatrix ? 11 : 9)
                .padding(.trailing, scrollable ? 12 : 0)
        }
        .frame(width: scrollable ? liveWidth : Preferences.defaultPopoverWidth)
        .frame(height: scrollable ? liveHeight : nil)
        .background((isMatrix ? Theme.Matrix.bg : Color.clear).ignoresSafeArea())
        .background {
            if scrollable {
                MatrixWindowChrome(isMatrix: isMatrix, isPopover: true)
            }
        }
        .overlay {
            if isMatrix { ScanlineOverlay().ignoresSafeArea() }
        }
        .overlay(alignment: .trailing) {
            if scrollable {
                Color.clear
                    .frame(width: 6)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .onChanged { value in
                                if edgeDragStartWidth == nil { edgeDragStartWidth = liveWidth }
                                guard let base = edgeDragStartWidth else { return }
                                liveWidth = min(max(base + value.translation.width, Preferences.minPopoverWidth), Preferences.maxPopoverWidth)
                            }
                            .onEnded { _ in
                                edgeDragStartWidth = nil
                                prefs.popoverWidth = liveWidth
                            }
                    )
            }
        }
        .overlay(alignment: .bottom) {
            if scrollable {
                Color.clear
                    .frame(height: 6)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .onChanged { value in
                                if edgeDragStartHeight == nil { edgeDragStartHeight = liveHeight }
                                guard let base = edgeDragStartHeight else { return }
                                let maxH = min(Preferences.maxPopoverHeight, Double((NSScreen.main?.visibleFrame.height ?? 900) - 48))
                                liveHeight = min(max(base + value.translation.height, Preferences.minPopoverHeight), max(Preferences.minPopoverHeight, maxH))
                            }
                            .onEnded { _ in
                                edgeDragStartHeight = nil
                                prefs.popoverHeight = liveHeight
                            }
                    )
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if scrollable {
                PopoverResizeGrip(width: $liveWidth, height: $liveHeight) { w, h in
                    prefs.popoverWidth = w
                    prefs.popoverHeight = h
                }
            }
        }
        .environment(\.appTheme, prefs.theme)
        .preferredColorScheme(isMatrix ? .dark : nil)
        .onAppear {
            liveWidth = prefs.popoverWidth
            liveHeight = prefs.popoverHeight
            store.refreshIfStale()
        }
    }

    private var content: some View {
        VStack(spacing: isMatrix ? 12 : 10) {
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
        .padding(.horizontal, isMatrix ? 14 : 12)
        .padding(.bottom, 6)
    }
}

private struct HeaderBar: View {
    @Environment(Store.self) private var store
    @Environment(Preferences.self) private var prefs
    var animateCursor = true
    @State private var hoveringTitle = false

    var body: some View {
        if prefs.theme.isMatrix {
            matrixHeader
        } else {
            ecobeeHeader
        }
    }

    private var matrixHeader: some View {
        let name = Theme.Matrix.formatNodeName(store.snapshot.thermostat?.name ?? "Beeliever")
        return HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    if store.snapshot.thermostats.count > 1 {
                        Menu {
                            ForEach(store.snapshot.thermostats) { t in
                                Button(t.name) {
                                    prefs.selectedThermostatId = t.id
                                    Task { await store.refresh() }
                                }
                            }
                        } label: {
                            Text("> \(name)")
                                .font(.system(size: 13, weight: .bold, design: .monospaced))
                                .tracking(0.8)
                                .foregroundStyle(Theme.Matrix.greenHi)
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    } else {
                        Text("> \(name)")
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .tracking(0.8)
                            .foregroundStyle(Theme.Matrix.greenHi)
                    }
                    MatrixCursor(animate: animateCursor, paused: hoveringTitle)
                }
                .onHover { hoveringTitle = $0 }
                Text(prefs.demoMode ? "LINK:DEMO // RAW_TELEMETRY" : "LINK:BEESTAT // RAW_TELEMETRY")
                    .font(.system(size: 9.5, weight: .regular, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(Theme.Matrix.greenDim)
            }
            Spacer(minLength: 4)
            HStack(spacing: 8) {
                Button {
                    prefs.theme = .ecobee
                } label: {
                    Text("[MODE:RAW]")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .tracking(0.5)
                        .foregroundStyle(Theme.Matrix.amberHi)
                }
                .buttonStyle(.plain)
                .help("Switch to Ecobee theme")

                Button {
                    Task { await store.refresh(forceSummary: true) }
                } label: {
                    Text(store.isLoading ? "[SYNC...]" : "[SYNC]")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .tracking(0.5)
                        .foregroundStyle(Theme.Matrix.greenMid)
                }
                .buttonStyle(.plain)
                .help("Refresh now")
            }
        }
    }

    private var ecobeeHeader: some View {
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
            Button {
                prefs.theme = .matrix
            } label: {
                Image(systemName: "terminal")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Color.primary.opacity(0.06)))
            }
            .buttonStyle(.plain)
            .help("Switch to Matrix // Raw theme")
            RefreshButton()
        }
    }
}

private struct RefreshButton: View {
    @Environment(Store.self) private var store
    @State private var spin = 0.0

    var body: some View {
        Button {
            Task { await store.refresh(forceSummary: true) }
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
    @Environment(\.appTheme) private var theme
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        if theme.isMatrix {
            HStack(spacing: 10) {
                TimelineView(.periodic(from: .now, by: 30)) { _ in
                    Text(matrixUpdatedText)
                        .font(.system(size: 10, design: .monospaced).monospacedDigit())
                        .foregroundStyle(Theme.Matrix.greenDim)
                }
                Spacer()
                matrixFooterButton("[WEB]", color: Theme.Matrix.greenMid, help: "Open beestat") {
                    NSWorkspace.shared.open(URL(string: "https://app.beestat.io/")!)
                }
                matrixFooterButton("[CFG]", color: Theme.Matrix.greenMid, help: "Settings") {
                    NSApp.activate(ignoringOtherApps: true)
                    openSettings()
                }
                matrixFooterButton("[EXIT]", color: Theme.Matrix.amberHi, help: "Quit Beeliever") {
                    NSApp.terminate(nil)
                }
            }
        } else {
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
    }

    private var updatedText: String {
        if store.isLoading { return "Updating…" }
        guard let d = store.lastUpdated else { return "Not updated yet" }
        let secs = Date().timeIntervalSince(d)
        return secs < 60 ? "Updated just now" : "Updated \(Int(secs / 60))m ago"
    }

    private var matrixUpdatedText: String {
        if store.isLoading { return "SYNCING..." }
        guard let d = store.lastUpdated else { return "SYNC PENDING" }
        let secs = Int(max(0, Date().timeIntervalSince(d)))
        return secs < 60 ? "SYNC OK · 0m AGO" : "SYNC OK · \(secs / 60)m AGO"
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

    private func matrixFooterButton(_ label: String, color: Color, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .tracking(0.5)
                .foregroundStyle(color)
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

private struct UpdateBanner: View {
    @Environment(UpdateChecker.self) private var updates
    @Environment(\.appTheme) private var theme
    var version: String

    private var help: String {
        if case .notInstalled(let reason) = updates.status { return "\(reason) Click to open the download page on GitHub." }
        return updates.canInstall ? "Install it and restart Beeliever" : "Open the download page on GitHub"
    }

    var body: some View {
        if theme.isMatrix {
            HStack(spacing: 8) {
                Text("[UPD]")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.Matrix.amberHi)
                Text("VER \(version) AVAILABLE")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.Matrix.greenHi)
                Spacer(minLength: 0)
                Button { Task { await updates.update() } } label: {
                    Text(updates.status == .installing ? "[UPDATING...]" : updates.canInstall ? "[UPDATE]" : "[GET]")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(Theme.Matrix.greenHi)
                }
                .buttonStyle(.plain)
                .disabled(updates.isBusy)
                .help(help)
                Button { updates.dismissBanner() } label: {
                    Text("[X]")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(Theme.Matrix.greenDim)
                }
                .buttonStyle(.plain)
                .help("Hide until the next version")
                .accessibilityLabel("Dismiss")
            }
            .padding(.vertical, 4)
        } else {
            HStack(spacing: 8) {
                Image(systemName: "arrow.down.circle.fill").foregroundStyle(Theme.cool)
                Text("Beeliever \(version) is available").font(.system(size: 11.5, weight: .medium))
                Spacer(minLength: 0)
                Button { Task { await updates.update() } } label: {
                    Text(updates.status == .installing ? "Updating…" : updates.canInstall ? "Update" : "Download")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9).padding(.vertical, 3)
                        .background(Capsule().fill(Theme.coolDeep))
                }
                .buttonStyle(.plain)
                .disabled(updates.isBusy)
                .help(help)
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
}

private struct ErrorBanner: View {
    @Environment(\.appTheme) private var theme
    var message: String

    var body: some View {
        if theme.isMatrix {
            HStack(alignment: .top, spacing: 6) {
                Text("[ERR]")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.Matrix.amberHi)
                Text(message.uppercased())
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Theme.Matrix.amberMid)
                    .lineLimit(2)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)
        } else {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.outdoor)
                Text(message).font(.system(size: 11)).lineLimit(2)
                Spacer(minLength: 0)
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 9).fill(Theme.outdoor.opacity(0.12)))
        }
    }
}

private struct LoadingOrError: View {
    @Environment(Store.self) private var store
    @Environment(\.appTheme) private var theme
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        if theme.isMatrix {
            Card(matrixTitle: "STATUS") {
                VStack(spacing: 10) {
                    if let error = store.lastError {
                        Text("[ERR] \(error.uppercased())")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Theme.Matrix.amberHi)
                            .multilineTextAlignment(.center)
                        HStack(spacing: 14) {
                            Button("[RETRY]") { Task { await store.refresh() } }
                                .buttonStyle(.plain)
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundStyle(Theme.Matrix.greenHi)
                            Button("[CFG]") { NSApp.activate(ignoringOtherApps: true); openSettings() }
                                .buttonStyle(.plain)
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundStyle(Theme.Matrix.amberHi)
                        }
                    } else {
                        Text("CONNECTING TO BEESTAT...")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Theme.Matrix.greenMid)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 30)
            }
        } else {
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
}
