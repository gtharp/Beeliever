import SwiftUI
import AppKit

/// The menu bar item. Uses native SwiftUI for monochrome mode (zero offscreen bitmap work)
/// and a cached raster image only when drawing a colored pill or Matrix phosphor text.
struct MenuBarLabel: View {
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorScheme) private var colorScheme
    let store: Store
    let prefs: Preferences

    var body: some View {
        let t = store.snapshot.thermostat
        let activity = t?.activity ?? .idle
        let tempText = t.map { store.tempString($0.temperature) } ?? "--°"

        if prefs.theme.isMatrix {
            let payload = matrixPayload(t: t, activity: activity, tempText: tempText)
            let colored = prefs.menuBarStyle == .pill
            Image(nsImage: renderMatrix(payload: payload, activity: activity, colored: colored))
                .accessibilityLabel("Beeliever: \(payload), \(activity.label)")
        } else {
            let symbol = (t == nil && store.lastError != nil)
                ? "exclamationmark.triangle"
                : (activity.isRunning ? activity.symbol : "thermometer.medium")
            let text = ecobeeText(t: t, tempText: tempText)
            let pill = prefs.menuBarStyle == .pill && activity.isRunning

            if pill {
                Image(nsImage: renderEcobeePill(symbol: symbol, text: text, activity: activity))
                    .accessibilityLabel("Beeliever: \(text), \(activity.label)")
            } else {
                HStack(spacing: 3) {
                    Image(systemName: symbol)
                        .font(.system(size: 11.5, weight: .bold))
                    Text(text)
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded).monospacedDigit())
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Beeliever: \(text), \(activity.label)")
            }
        }
    }

    @MainActor
    private static var cacheKey: String?
    @MainActor
    private static var cachedImage: NSImage?

    private func matrixPayload(t: Thermostat?, activity: HVACActivity, tempText: String) -> String {
        var payload = "\(matrixTag(activity, hasError: t == nil && store.lastError != nil)) \(tempText)"
        if prefs.showOutdoorInMenuBar, let out = t?.weather.temperature {
            payload += "/" + store.tempString(out)
        }
        if prefs.showRuntimeInMenuBar, t != nil {
            payload += " " + Dur.short(store.stats.todayConditioning)
        }
        return payload
    }

    private func ecobeeText(t: Thermostat?, tempText: String) -> String {
        var text = tempText
        if prefs.showOutdoorInMenuBar, let out = t?.weather.temperature {
            text += " / " + store.tempString(out)
        }
        if prefs.showRuntimeInMenuBar, t != nil {
            text += "  " + Dur.short(store.stats.todayConditioning)
        }
        return text
    }

    @MainActor
    private func renderMatrix(payload: String, activity: HVACActivity, colored: Bool) -> NSImage {
        let scale = max(1, displayScale)
        let isDarkBar = colorScheme == .dark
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

    @MainActor
    private func renderEcobeePill(symbol: String, text: String, activity: HVACActivity) -> NSImage {
        let scale = max(1, displayScale)
        let key = "E|\(symbol)|\(text)|\(activity)|\(scale)"
        if key == Self.cacheKey, let img = Self.cachedImage { return img }
        let content = MenuBarContent(symbol: symbol, text: text, activity: activity, pill: true)
        let renderer = ImageRenderer(content: content)
        renderer.scale = scale
        let image = renderer.nsImage ?? NSImage(systemSymbolName: "thermometer.medium", accessibilityDescription: nil)!
        image.isTemplate = false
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
