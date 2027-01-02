import SwiftUI
import AppKit

@main
struct BeelieverApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var prefs: Preferences
    @State private var store: Store
    @State private var updates: UpdateChecker

    init() {
        let args = CommandLine.arguments
        let isSnapshot = args.contains("--snapshot") || args.contains("--settings-snapshot")
        let isDemo = args.contains("--demo")
        let prefs = Preferences(persistent: !(isSnapshot && isDemo))
        let store = Store(prefs: prefs)
        let updates = UpdateChecker(persistent: !isSnapshot)
        _prefs = State(initialValue: prefs)
        _store = State(initialValue: store)
        _updates = State(initialValue: updates)

        if let i = args.firstIndex(of: "--settings-snapshot"), i + 1 < args.count {
            let path = args[i + 1]
            appDelegate.onLaunch = { Snapshotter.writeSettings(store: store, prefs: prefs, updates: updates, to: path) }
        } else if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            let path = args[i + 1]
            appDelegate.onLaunch = { Snapshotter.write(store: store, prefs: prefs, updates: updates, to: path) }
        } else {
            appDelegate.onLaunch = { store.start(); updates.start() }
        }
    }

    var body: some Scene {
        MenuBarExtra {
            DashboardView()
                .environment(store)
                .environment(prefs)
                .environment(updates)
        } label: {
            MenuBarLabel(store: store, prefs: prefs)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environment(store)
                .environment(prefs)
                .environment(updates)
        }
        .windowResizability(.contentMinSize)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var onLaunch: (@MainActor () -> Void)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // No Dock icon, even when run outside the .app bundle.
        NSApp.setActivationPolicy(.accessory)
        onLaunch?()
        onLaunch = nil
    }
}

/// `Beeliever --demo --snapshot out.png` renders the dashboard and menu bar
/// label to images and quits. Used to check the layout without clicking.
@MainActor
enum Snapshotter {
    /// Renders each Settings tab in a real (offscreen) window, at the ideal size.
    static func writeSettings(store: Store, prefs: Preferences, updates: UpdateChecker, to path: String) {
        Task {
            await store.refresh()
            await updates.checkIfDue()
            for (tab, name) in ["connection", "display", "cost", "updates"].enumerated() {
                let host = NSHostingView(rootView: SettingsView(tab: tab).environment(store).environment(prefs).environment(updates))
                let size = host.fittingSize
                let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                                      styleMask: [.titled], backing: .buffered, defer: false)
                window.contentView = host
                window.setFrameOrigin(NSPoint(x: -4000, y: 0))
                window.orderFront(nil)
                try? await Task.sleep(for: .milliseconds(600))
                host.layoutSubtreeIfNeeded()
                if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                    host.cacheDisplay(in: host.bounds, to: rep)
                    let out = path.replacingOccurrences(of: ".png", with: "-\(name).png")
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
                    print("wrote \(out) \(Int(size.width))x\(Int(size.height))")
                }
                window.orderOut(nil)
            }
            NSApp.terminate(nil)
        }
    }

    static func write(store: Store, prefs: Preferences, updates: UpdateChecker, to path: String) {
        Task {
            await store.refresh()
            await updates.checkIfDue()
            render(store: store, prefs: prefs, updates: updates, to: path)
            NSApp.terminate(nil)
        }
    }

    /// Switches themes to render each one, then puts the user's choice back.
    /// Must return before the app terminates, or the `defer` never runs.
    static func render(store: Store, prefs: Preferences, updates: UpdateChecker, to path: String) {
        let savedTheme = prefs.theme
        let savedStyle = prefs.menuBarStyle
        defer {
            prefs.theme = savedTheme
            prefs.menuBarStyle = savedStyle
        }

        prefs.theme = .ecobee
        prefs.menuBarStyle = .pill
        for scheme in [ColorScheme.dark, .light] {
            let view = DashboardView(scrollable: false)
                .environment(store)
                .environment(prefs)
                .environment(updates)
                .background(scheme == .dark ? Color(white: 0.13) : Color(white: 0.95))
                .environment(\.colorScheme, scheme)
            let out = scheme == .dark ? path : path.replacingOccurrences(of: ".png", with: "-light.png")
            writePNG(view, scale: 2, to: out)
        }
        writePNG(
            MenuBarLabel(store: store, prefs: prefs).padding(4).background(Color(white: 0.85)),
            scale: 3,
            to: path.replacingOccurrences(of: ".png", with: "-menubar.png")
        )

        prefs.theme = .matrix
        let matrixView = DashboardView(scrollable: false)
            .environment(store)
            .environment(prefs)
            .environment(updates)
            .environment(\.colorScheme, .dark)
        writePNG(matrixView, scale: 2, to: path.replacingOccurrences(of: ".png", with: "-matrix.png"))
        writePNG(
            MenuBarLabel(store: store, prefs: prefs)
                .padding(4)
                .background(Color(white: 0.12))
                .environment(\.colorScheme, .dark),
            scale: 3,
            to: path.replacingOccurrences(of: ".png", with: "-matrix-menubar.png")
        )
    }

    private static func writePNG<V: View>(_ view: V, scale: CGFloat, to path: String) {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        guard let cg = renderer.cgImage else { return }
        let rep = NSBitmapImageRep(cgImage: cg)
        guard let png = rep.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: path))
        print("wrote \(path)")
    }
}
