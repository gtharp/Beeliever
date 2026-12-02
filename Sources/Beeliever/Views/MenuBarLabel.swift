import SwiftUI
import AppKit

/// The menu bar item. Rendered to an image so it can turn into a colored pill
/// while the system is running (the menu bar normally forces monochrome).
struct MenuBarLabel: View {
    let store: Store
    let prefs: Preferences

    var body: some View {
        Image(nsImage: render())
    }

    @MainActor
    private func render() -> NSImage {
        let t = store.snapshot.thermostat
        let activity = t?.activity ?? .idle
        var symbol = activity.isRunning ? activity.symbol : "thermometer.medium"
        var text = t.map { store.tempString($0.temperature) } ?? "--°"

        if t == nil && store.lastError != nil { symbol = "exclamationmark.triangle" }
        if prefs.showOutdoorInMenuBar, let out = t?.weather.temperature {
            text += " / " + store.tempString(out)
        }
        if prefs.showRuntimeInMenuBar, t != nil {
            text += "  " + Dur.short(store.stats.todayConditioning)
        }

        let pill = prefs.menuBarStyle == .pill && activity.isRunning
        let content = MenuBarContent(symbol: symbol, text: text, activity: activity, pill: pill)
        let renderer = ImageRenderer(content: content)
        renderer.scale = NSScreen.main?.backingScaleFactor ?? 2
        let image = renderer.nsImage ?? NSImage(systemSymbolName: "thermometer.medium", accessibilityDescription: nil)!
        image.isTemplate = !pill
        image.accessibilityDescription = "\(text), \(activity.label)"
        return image
    }
}

private struct MenuBarContent: View {
    var symbol: String
    var text: String
    var activity: HVACActivity
    var pill: Bool

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: .bold))
            Text(text)
                .font(.system(size: 12.5, weight: .semibold, design: .rounded).monospacedDigit())
        }
        .foregroundStyle(pill ? Color.white : Color.black)
        .padding(.horizontal, pill ? 7 : 1)
        .frame(height: 18)
        .background {
            if pill {
                Capsule().fill(Theme.gradient(for: activity))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.25), lineWidth: 0.5))
            }
        }
    }
}
