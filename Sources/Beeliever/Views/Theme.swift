import SwiftUI
import AppKit

private struct AppThemeKey: EnvironmentKey {
    static let defaultValue: AppTheme = .ecobee
}

private struct EfficiencyModeKey: EnvironmentKey {
    static let defaultValue: EfficiencyMode = .full
}

extension EnvironmentValues {
    var appTheme: AppTheme {
        get { self[AppThemeKey.self] }
        set { self[AppThemeKey.self] = newValue }
    }

    var efficiencyMode: EfficiencyMode {
        get { self[EfficiencyModeKey.self] }
        set { self[EfficiencyModeKey.self] = newValue }
    }
}

enum Theme {
    static let cool = Color(red: 0.25, green: 0.70, blue: 1.00)
    static let coolDeep = Color(red: 0.16, green: 0.42, blue: 0.98)
    static let heat = Color(red: 1.00, green: 0.55, blue: 0.20)
    static let heatDeep = Color(red: 0.95, green: 0.30, blue: 0.20)
    static let aux = Color(red: 1.00, green: 0.27, blue: 0.40)
    static let fan = Color(red: 0.30, green: 0.85, blue: 0.70)
    static let outdoor = Color(red: 1.00, green: 0.78, blue: 0.28)
    static let indoor = Color.primary
    static let occupied = Color(red: 0.35, green: 0.85, blue: 0.45)

    /// Strict jet black + phosphor green + CRT amber palette for Matrix // Raw mode.
    enum Matrix {
        static let bg = Color.black
        static let greenHi = Color(red: 0.0, green: 1.0, blue: 0.255)      // #00FF41
        static let greenMid = Color(red: 0.0, green: 0.820, blue: 0.210)   // #00D136
        static let greenDim = Color(red: 0.0, green: 0.550, blue: 0.140)   // #008C24 (~4.9:1 on black)
        static let greenFaint = Color(red: 0.0, green: 0.240, blue: 0.060) // #003D0F
        static let greenTrack = Color(red: 0.0, green: 0.141, blue: 0.035) // #002409

        static let amberHi = Color(red: 1.0, green: 0.690, blue: 0.0)      // #FFB000
        static let amberMid = Color(red: 0.850, green: 0.580, blue: 0.0)   // #D99400
        static let amberDim = Color(red: 0.580, green: 0.390, blue: 0.0)   // #946300 (~4.5:1 on black)
        static let amberFaint = Color(red: 0.220, green: 0.145, blue: 0.0) // #382500

        static func formatNodeName(_ name: String) -> String {
            name.uppercased()
                .replacingOccurrences(of: " ", with: "_")
        }
    }

    static func color(for activity: HVACActivity, theme: AppTheme = .ecobee) -> Color {
        if theme == .matrix {
            switch activity {
            case .cooling: return Matrix.greenHi
            case .heating, .auxHeat: return Matrix.amberHi
            case .fan: return Matrix.greenMid
            case .idle: return Matrix.greenDim
            }
        }
        switch activity {
        case .cooling: return cool
        case .heating: return heat
        case .auxHeat: return aux
        case .fan: return fan
        case .idle: return .secondary
        }
    }

    static func gradient(for activity: HVACActivity) -> LinearGradient {
        switch activity {
        case .cooling: return LinearGradient(colors: [coolDeep, cool], startPoint: .leading, endPoint: .trailing)
        case .heating: return LinearGradient(colors: [heatDeep, heat], startPoint: .leading, endPoint: .trailing)
        case .auxHeat: return LinearGradient(colors: [aux, heatDeep], startPoint: .leading, endPoint: .trailing)
        case .fan: return LinearGradient(colors: [Color(red: 0.1, green: 0.6, blue: 0.55), fan], startPoint: .leading, endPoint: .trailing)
        case .idle: return LinearGradient(colors: [.gray, .gray], startPoint: .leading, endPoint: .trailing)
        }
    }
}

/// The rounded "glass" card in Ecobee mode, or a borderless jet-black section in Matrix mode.
struct Card<Trailing: View, Content: View>: View {
    @Environment(\.appTheme) private var theme
    var title: String?
    var matrixTitle: String?
    var hasTrailing: Bool
    var trailing: Trailing
    var content: Content

    init(_ title: String? = nil, matrixTitle: String? = nil,
         @ViewBuilder trailing: () -> Trailing, @ViewBuilder content: () -> Content) {
        self.title = title
        self.matrixTitle = matrixTitle
        self.hasTrailing = true
        self.trailing = trailing()
        self.content = content()
    }

    var body: some View {
        if theme.isMatrix {
            VStack(alignment: .leading, spacing: 8) {
                let heading = matrixTitle ?? title
                if heading != nil || hasTrailing {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        if let heading {
                            Text("// \(heading.uppercased())")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .tracking(1.0)
                                .foregroundStyle(Theme.Matrix.greenDim)
                                .accessibilityAddTraits(.isHeader)
                        }
                        Spacer(minLength: 4)
                        if hasTrailing { trailing }
                    }
                }
                content
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 2)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                if title != nil || hasTrailing {
                    HStack(alignment: .firstTextBaseline) {
                        if let title {
                            Text(title.uppercased())
                                .font(.system(size: 10.5, weight: .semibold))
                                .tracking(0.8)
                                .foregroundStyle(.secondary)
                                .accessibilityAddTraits(.isHeader)
                        }
                        Spacer(minLength: 4)
                        if hasTrailing { trailing }
                    }
                }
                content
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.primary.opacity(0.045))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
            )
        }
    }
}

extension Card where Trailing == EmptyView {
    init(_ title: String? = nil, matrixTitle: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.matrixTitle = matrixTitle
        self.hasTrailing = false
        self.trailing = EmptyView()
        self.content = content()
    }
}

struct Chip: View {
    var symbol: String
    var text: String
    var color: Color = .secondary

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).foregroundStyle(color)
            Text(text).foregroundStyle(.primary)
        }
        .font(.system(size: 11, weight: .medium))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(Color.primary.opacity(0.06)))
    }
}

struct DeltaBadge: View {
    @Environment(\.appTheme) private var theme
    var fraction: Double
    /// For runtime, up is "worse", so color it warm.
    var upIsBad = true

    var body: some View {
        let up = fraction >= 0
        let pct = Int((abs(fraction) * 100).rounded())
        if theme.isMatrix {
            let color: Color = (up == upIsBad) ? Theme.Matrix.amberHi : Theme.Matrix.greenHi
            Text("\(up ? "+" : "-")\(pct)%")
                .font(.system(size: 10, weight: .semibold, design: .monospaced).monospacedDigit())
                .foregroundStyle(color)
        } else {
            let color: Color = (up == upIsBad) ? Theme.heat : Theme.fan
            HStack(spacing: 2) {
                Image(systemName: up ? "arrow.up.right" : "arrow.down.right")
                Text("\(pct)%")
            }
            .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
            .foregroundStyle(color)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.14)))
        }
    }
}

/// Crisp segmented block meter for Matrix // Raw duty-cycle & filter bars.
/// Drawn in a single Canvas pass (no per-segment shadow layers).
struct MatrixBlockBar: View {
    @Environment(\.efficiencyMode) private var efficiencyMode
    var fraction: Double
    var segments: Int = 20
    var activeColor: Color = Theme.Matrix.greenHi
    var inactiveColor: Color = Theme.Matrix.greenFaint
    var height: CGFloat = 9
    var spacing: CGFloat = 2
    var glow: Bool = true

    var body: some View {
        let clamped = max(0, min(fraction, 1))
        let filled = clamped > 0 ? max(1, Int((clamped * Double(segments)).rounded())) : 0
        let useGlow = glow && !efficiencyMode.isEco && filled > 0

        Canvas { ctx, size in
            guard segments > 0 else { return }
            let totalSpacing = spacing * CGFloat(segments - 1)
            let segW = max(1, (size.width - totalSpacing) / CGFloat(segments))
            for i in 0..<segments {
                let x = CGFloat(i) * (segW + spacing)
                let rect = CGRect(x: x, y: 0, width: segW, height: size.height)
                ctx.fill(Path(rect), with: .color(i < filled ? activeColor : inactiveColor))
            }
        }
        .frame(height: height)
        .shadow(color: useGlow ? activeColor.opacity(0.35) : .clear, radius: 3)
        .accessibilityHidden(true)
    }
}

/// Subtle CRT phosphor scanline texture overlaid on the Matrix popover.
struct ScanlineOverlay: View {
    var body: some View {
        Canvas { ctx, size in
            var y: CGFloat = 0
            let lineColor = Theme.Matrix.greenHi.opacity(0.028)
            var path = Path()
            while y < size.height {
                path.addRect(CGRect(x: 0, y: y, width: size.width, height: 1))
                y += 3
            }
            ctx.fill(path, with: .color(lineColor))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Terminal block cursor shown next to the thermostat title in Matrix mode.
/// Locks solid when hovered, in Eco mode, or when Reduce Motion is enabled.
struct MatrixCursor: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.efficiencyMode) private var efficiencyMode
    var animate = true
    var paused = false
    @State private var hovering = false

    private var shouldBlink: Bool { animate && !paused && !hovering && !reduceMotion && !efficiencyMode.isEco }

    var body: some View {
        Group {
            if shouldBlink {
                TimelineView(.periodic(from: .now, by: 0.55)) { ctx in
                    let on = Int(ctx.date.timeIntervalSinceReferenceDate / 0.55).isMultiple(of: 2)
                    Rectangle()
                        .fill(Theme.Matrix.greenHi)
                        .frame(width: 7, height: 11)
                        .opacity(on ? 1 : 0)
                }
            } else {
                Rectangle()
                    .fill(Theme.Matrix.greenHi)
                    .frame(width: 7, height: 11)
            }
        }
        .onHover { hovering = $0 }
        .accessibilityHidden(true)
    }
}

/// Configures supported NSWindow appearance & titlebar styling for Matrix mode and
/// cleanly restores original window properties when switching back to Ecobee.
struct MatrixWindowChrome: NSViewRepresentable {
    var isMatrix: Bool
    var isPopover: Bool = true

    func makeNSView(context: Context) -> WindowObserverView {
        let v = WindowObserverView()
        v.onWindow = { [weak v] window in
            guard let v else { return }
            v.apply(isMatrix: isMatrix, isPopover: isPopover, to: window)
        }
        return v
    }

    func updateNSView(_ nsView: WindowObserverView, context: Context) {
        nsView.onWindow = { [weak nsView] window in
            guard let nsView else { return }
            nsView.apply(isMatrix: isMatrix, isPopover: isPopover, to: window)
        }
        if let window = nsView.window {
            nsView.apply(isMatrix: isMatrix, isPopover: isPopover, to: window)
        }
    }

    final class WindowObserverView: NSView {
        var onWindow: ((NSWindow) -> Void)?
        private var lastAppliedMatrix: Bool?
        private var savedBackgroundColor: NSColor?
        private var savedIsOpaque: Bool?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            lastAppliedMatrix = nil
            if let window {
                Task { @MainActor [weak self, weak window] in
                    guard let self, let window else { return }
                    self.onWindow?(window)
                }
            }
        }

        @MainActor
        func apply(isMatrix: Bool, isPopover: Bool, to window: NSWindow) {
            guard lastAppliedMatrix != isMatrix else { return }
            lastAppliedMatrix = isMatrix

            if isPopover {
                if savedBackgroundColor == nil {
                    savedBackgroundColor = window.backgroundColor
                    savedIsOpaque = window.isOpaque
                }
                if isMatrix {
                    window.appearance = NSAppearance(named: .darkAqua)
                    window.backgroundColor = .black
                    window.isOpaque = true
                } else {
                    window.appearance = nil
                    if let bg = savedBackgroundColor { window.backgroundColor = bg }
                    if let opaque = savedIsOpaque { window.isOpaque = opaque }
                }
            } else {
                window.styleMask.insert(.resizable)
                window.minSize = NSSize(width: 440, height: 340)
                if isMatrix {
                    window.appearance = NSAppearance(named: .darkAqua)
                    window.backgroundColor = .black
                    window.titlebarAppearsTransparent = true
                    window.titlebarSeparatorStyle = .none
                    window.titleVisibility = .hidden
                    window.isMovableByWindowBackground = true
                } else {
                    window.appearance = nil
                    window.backgroundColor = .windowBackgroundColor
                    window.titlebarAppearsTransparent = false
                    window.titlebarSeparatorStyle = .automatic
                    window.titleVisibility = .visible
                    window.isMovableByWindowBackground = false
                }
            }
        }
    }
}

/// Shared popover dimension clamping so edge drags and corner drags stay consistent.
enum PopoverBounds {
    @MainActor
    static func clampedWidth(_ w: Double) -> Double {
        min(max(w, Preferences.minPopoverWidth), Preferences.maxPopoverWidth)
    }

    @MainActor
    static func clampedHeight(_ h: Double) -> Double {
        let screenMax = Double((NSScreen.main?.visibleFrame.height ?? 900) - 48)
        let maxH = max(Preferences.minPopoverHeight, min(Preferences.maxPopoverHeight, screenMax))
        return min(max(h, Preferences.minPopoverHeight), maxH)
    }
}

/// Interactive drag handle for resizing the MenuBarExtra popover window.
/// Double-click resets to the default 400×640 size.
struct PopoverResizeGrip: View {
    @Environment(\.appTheme) private var theme
    @Binding var width: Double
    @Binding var height: Double
    var onCommit: (Double, Double) -> Void

    @State private var startSize: CGSize?
    @State private var hovering = false

    var body: some View {
        let color: Color = theme.isMatrix
            ? (hovering ? Theme.Matrix.greenHi : Theme.Matrix.greenDim)
            : (hovering ? Color.primary.opacity(0.6) : Color.primary.opacity(0.22))

        Canvas { ctx, size in
            for offset in stride(from: CGFloat(4), through: 10, by: 3) {
                var p = Path()
                p.move(to: CGPoint(x: size.width - offset, y: size.height - 1))
                p.addLine(to: CGPoint(x: size.width - 1, y: size.height - offset))
                ctx.stroke(p, with: .color(color), lineWidth: 1.2)
            }
        }
        .frame(width: 14, height: 14)
        .padding(4)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .help("Drag to resize (double-click to reset)")
        .accessibilityHidden(true)
        .onTapGesture(count: 2) {
            width = Preferences.defaultPopoverWidth
            height = Preferences.defaultPopoverHeight
            onCommit(width, height)
        }
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    if startSize == nil { startSize = CGSize(width: width, height: height) }
                    guard let base = startSize else { return }
                    width = PopoverBounds.clampedWidth(base.width + value.translation.width)
                    height = PopoverBounds.clampedHeight(base.height + value.translation.height)
                }
                .onEnded { _ in
                    startSize = nil
                    onCommit(width, height)
                }
        )
    }
}

/// Dotted terminal leader line for Matrix insight rows.
struct MatrixDotLeader: View {
    var body: some View {
        Canvas { ctx, size in
            var path = Path()
            let y = size.height - 2
            path.move(to: CGPoint(x: 0, y: y))
            path.addLine(to: CGPoint(x: size.width, y: y))
            ctx.stroke(path, with: .color(Theme.Matrix.greenFaint),
                       style: StrokeStyle(lineWidth: 1, dash: [1, 3]))
        }
        .frame(minWidth: 10, maxWidth: .infinity, minHeight: 10, maxHeight: 10)
        .accessibilityHidden(true)
    }
}
