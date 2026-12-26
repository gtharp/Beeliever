import SwiftUI
import AppKit

/// The menu bar item. Rendered to an image so it can turn into a colored pill
/// (or transparent Matrix phosphor telemetry) while running or in Matrix mode.
struct MenuBarLabel: View {
    let store: Store
    let prefs: Preferences

    var body: some View {
        Image(nsImage: render())
    }

    @MainActor
    private static var cacheKey: String?
    @MainActor
    private static var cachedImage: NSImage?

    @MainActor
    private func render() -> NSImage {
        let t = store.snapshot.thermostat
        let activity = t?.activity ?? .idle
        let tempText = t.map { store.tempString($0.temperature) } ?? "--°"
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let isDarkBar = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) != .aqua

        if prefs.theme.isMatrix {
            var payload = "\(matrixTag(activity, hasError: t == nil && store.lastError != nil)) \(tempText)"
            if prefs.showOutdoorInMenuBar, let out = t?.weather.temperature {
                payload += "/" + store.tempString(out)
            }
            if prefs.showRuntimeInMenuBar, t != nil {
                payload += " " + Dur.short(store.stats.todayConditioning)
            }
            let colored = prefs.menuBarStyle == .pill
            let key = "M|\(payload)|\(activity)|\(colored)|\(isDarkBar)|\(scale)"
            if key == Self.cacheKey, let img = Self.cachedImage { return img }
            let content = MatrixMenuBarContent(text: "[\(payload)]", activity: activity, colored: colored, isDarkBar: isDarkBar)
            let renderer = ImageRenderer(content: content)
            renderer.scale = scale
            let image = renderer.nsImage ?? NSImage(systemSymbolName: "terminal", accessibilityDescription: nil)!
            image.isTemplate = !colored
            image.accessibilityDescription = "\(payload), \(activity.label)"
            Self.cacheKey = key
            Self.cachedImage = image
            return image
        }

        var symbol = activity.isRunning ? activity.symbol : "thermometer.medium"
        var text = tempText

        if t == nil && store.lastError != nil { symbol = "exclamationmark.triangle" }
        if prefs.showOutdoorInMenuBar, let out = t?.weather.temperature {
            text += " / " + store.tempString(out)
        }
        if prefs.showRuntimeInMenuBar, t != nil {
            text += "  " + Dur.short(store.stats.todayConditioning)
        }

        let pill = prefs.menuBarStyle == .pill && activity.isRunning
        let key = "E|\(symbol)|\(text)|\(activity)|\(pill)|\(scale)"
        if key == Self.cacheKey, let img = Self.cachedImage { return img }
        let content = MenuBarContent(symbol: symbol, text: text, activity: activity, pill: pill)
        let renderer = ImageRenderer(content: content)
        renderer.scale = scale
        let image = renderer.nsImage ?? NSImage(systemSymbolName: "thermometer.medium", accessibilityDescription: nil)!
        image.isTemplate = !pill
        image.accessibilityDescription = "\(text), \(activity.label)"
        Self.cacheKey = key
        Self.cachedImage = image
        return image
    }

    private func matrixTag(_ activity: HVACActivity, hasError: Bool) -> String {
        if hasError { return "ERR" }
        switch activity {
        case .cooling: return "COOL"
        case .heating: return "HEAT"
        case .auxHeat: return "AUX"
        case .fan: return "FAN"
        case .idle: return "IDLE"
        }
    }
}

private struct MatrixMenuBarContent: View {
    var text: String
    var activity: HVACActivity
    var colored: Bool
    var isDarkBar: Bool

    var body: some View {
        let color: Color = {
            if !colored { return .black }
            if isDarkBar {
                switch activity {
                case .heating, .auxHeat: return Theme.Matrix.amberHi
                case .cooling: return Theme.Matrix.greenHi
                case .fan, .idle: return Theme.Matrix.greenMid
                }
            } else {
                // Slightly deeper tones keep green/amber crisp on a light menu bar.
                switch activity {
                case .heating, .auxHeat: return Color(red: 0.76, green: 0.45, blue: 0.0)
                case .cooling: return Color(red: 0.0, green: 0.56, blue: 0.14)
                case .fan, .idle: return Color(red: 0.0, green: 0.46, blue: 0.12)
                }
            }
        }()

        Text(text)
            .font(.system(size: 11.5, weight: .bold, design: .monospaced).monospacedDigit())
            .foregroundStyle(color)
            .padding(.horizontal, 2)
            .frame(height: 18)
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
