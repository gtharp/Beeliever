import SwiftUI

struct HeroCard: View {
    @Environment(Store.self) private var store
    @Environment(\.appTheme) private var theme
    @Environment(\.efficiencyMode) private var efficiencyMode
    var animate = true

    var body: some View {
        let t = store.snapshot.thermostat
        let s = store.stats
        let activity = t?.activity ?? .idle

        if theme.isMatrix {
            matrixBody(t: t, s: s, activity: activity)
        } else {
            ecobeeBody(t: t, s: s, activity: activity)
        }
    }

    private func matrixBody(t: Thermostat?, s: Stats, activity: HVACActivity) -> some View {
        let stateColor = Theme.color(for: activity, theme: .matrix)
        let climate = store.snapshot.runtime.last?.climate
        let glow = !efficiencyMode.isEco

        return Card(matrixTitle: "INDOOR_SENSOR") {
            if let climate {
                Text("SCHED:\(climate.uppercased())")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(isHeat(activity) ? Theme.Matrix.amberHi : Theme.Matrix.greenMid)
                    .accessibilityLabel("Schedule: \(climate)")
            }
        } content: {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(store.tempString(t?.temperature, decimals: 1))
                        .font(.system(size: 46, weight: .light, design: .monospaced).monospacedDigit())
                        .foregroundStyle(Theme.Matrix.greenHi)
                        .shadow(color: glow ? Theme.Matrix.greenHi.opacity(0.38) : .clear, radius: 8)
                        .contentTransition(.numericText())
                        .accessibilityLabel("Indoor temperature \(store.tempString(t?.temperature, decimals: 1, unit: true))")

                    HStack(spacing: 10) {
                        if let h = t?.humidity {
                            Text("RH \(h)%")
                                .foregroundStyle(Theme.Matrix.greenMid)
                                .accessibilityLabel("Humidity \(h) percent")
                        }
                        if let hi = s.indoorHighToday, let lo = s.indoorLowToday {
                            Text("HI \(store.tempString(hi, decimals: 1)) / LO \(store.tempString(lo, decimals: 1))")
                                .foregroundStyle(Theme.Matrix.greenDim)
                                .accessibilityLabel("Today's indoor high \(store.tempString(hi, decimals: 1)), low \(store.tempString(lo, decimals: 1))")
                        }
                    }
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced).monospacedDigit())
                }
                Spacer(minLength: 0)
                VStack(spacing: 4) {
                    MatrixReticle(activity: activity, animate: animate)
                        .frame(width: 84, height: 84)
                    Text(matrixStatusLabel(activity))
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .tracking(1.0)
                        .foregroundStyle(stateColor)
                        .shadow(color: (glow && activity.isRunning) ? stateColor.opacity(0.45) : .clear, radius: 6)
                    cycleDurationLabel(activity: activity, matrix: true)
                        .font(.system(size: 9.5, design: .monospaced).monospacedDigit())
                        .foregroundStyle(Theme.Matrix.greenDim)
                }
                .frame(width: 106)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("System status: \(activity.label), \(cycleText(activity: activity, now: Date()))")
            }

            // Borderless aligned key/value telemetry strip
            let tokens = matrixTokens(t: t, s: s)
            if !tokens.isEmpty {
                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)],
                    alignment: .leading,
                    spacing: 4
                ) {
                    ForEach(Array(tokens.enumerated()), id: \.offset) { _, tok in
                        HStack(spacing: 6) {
                            Text(tok.key)
                                .foregroundStyle(Theme.Matrix.greenDim)
                            Spacer(minLength: 4)
                            Text(tok.value)
                                .foregroundStyle(tok.color)
                                .lineLimit(1)
                        }
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced).monospacedDigit())
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.top, 4)
            }
        }
    }

    private func matrixTokens(t: Thermostat?, s: Stats) -> [(key: String, value: String, color: Color)] {
        var out: [(String, String, Color)] = []
        if let c = t?.setpointCool {
            out.append(("COOL_SP", store.tempString(c), Theme.Matrix.greenHi))
        }
        if let h = t?.setpointHeat {
            out.append(("HEAT_SP", store.tempString(h), Theme.Matrix.amberHi))
        }
        if let w = t?.weather, let ext = w.temperature {
            let hilo = (w.high != nil && w.low != nil)
                ? " (\(store.tempString(w.high).replacingOccurrences(of: "°", with: ""))/\(store.tempString(w.low).replacingOccurrences(of: "°", with: "")))"
                : ""
            out.append(("EXT_AIR", "\(store.tempString(ext))\(hilo)", Theme.Matrix.amberHi))
        }
        if let v = s.vsYesterday {
            let pct = Int((abs(v) * 100).rounded())
            let up = v >= 0
            out.append(("DELTA_24", "\(up ? "+" : "-")\(pct)% YDAY", up ? Theme.Matrix.amberHi : Theme.Matrix.greenHi))
        }
        for acc in t?.accessoryRunning ?? [] {
            out.append(("AUX_ACC", acc.uppercased(), Theme.Matrix.greenMid))
        }
        return out
    }

    private func ecobeeBody(t: Thermostat?, s: Stats, activity: HVACActivity) -> some View {
        Card {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("INDOOR")
                        .font(.system(size: 10.5, weight: .semibold)).tracking(0.8)
                        .foregroundStyle(.secondary)
                        .accessibilityAddTraits(.isHeader)
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text(store.tempString(t?.temperature, decimals: 1))
                            .font(.system(size: 50, weight: .thin, design: .rounded).monospacedDigit())
                            .contentTransition(.numericText())
                            .accessibilityLabel("Indoor temperature \(store.tempString(t?.temperature, decimals: 1, unit: true))")
                    }
                    HStack(spacing: 10) {
                        if let h = t?.humidity {
                            Label("\(h)%", systemImage: "humidity.fill")
                                .accessibilityLabel("Humidity \(h) percent")
                        }
                        if let hi = s.indoorHighToday, let lo = s.indoorLowToday {
                            Label("\(store.tempString(hi, decimals: 1)) / \(store.tempString(lo, decimals: 1))",
                                  systemImage: "arrow.up.arrow.down")
                                .accessibilityLabel("Today's indoor high \(store.tempString(hi, decimals: 1)), low \(store.tempString(lo, decimals: 1))")
                        }
                    }
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .labelStyle(TightLabel())
                }
                Spacer(minLength: 0)
                VStack(spacing: 6) {
                    StatusOrb(activity: activity, animate: animate)
                        .frame(width: 96, height: 96)
                    Text(activity.label)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.color(for: activity))
                    cycleDurationLabel(activity: activity, matrix: false)
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .frame(width: 120)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("System status: \(activity.label), \(cycleText(activity: activity, now: Date()))")
            }

            FlowRow {
                if let c = t?.setpointCool {
                    Chip(symbol: "snowflake", text: "Cool to \(store.tempString(c))", color: Theme.cool)
                }
                if let h = t?.setpointHeat {
                    Chip(symbol: "flame.fill", text: "Heat to \(store.tempString(h))", color: Theme.heat)
                }
                if let w = t?.weather, let out = w.temperature {
                    let hilo = (w.high != nil && w.low != nil)
                        ? "  H \(store.tempString(w.high))  L \(store.tempString(w.low))" : ""
                    Chip(symbol: w.symbol, text: "\(store.tempString(out)) outside\(hilo)", color: Theme.outdoor)
                }
                if let climate = store.snapshot.runtime.last?.climate {
                    Chip(symbol: "calendar", text: climate, color: .purple)
                }
                ForEach(t?.accessoryRunning ?? [], id: \.self) { acc in
                    Chip(symbol: "drop.fill", text: acc.capitalized, color: Theme.fan)
                }
            }
        }
    }

    @ViewBuilder
    private func cycleDurationLabel(activity: HVACActivity, matrix: Bool) -> some View {
        if animate {
            TimelineView(.periodic(from: .now, by: 30)) { ctx in
                Text(matrix ? matrixCycleText(activity: activity, now: ctx.date)
                            : cycleText(activity: activity, now: ctx.date))
            }
        } else {
            Text(matrix ? matrixCycleText(activity: activity, now: Date())
                        : cycleText(activity: activity, now: Date()))
        }
    }

    private func isHeat(_ activity: HVACActivity) -> Bool {
        switch activity {
        case .heating, .auxHeat: return true
        default: return false
        }
    }

    private func matrixStatusLabel(_ activity: HVACActivity) -> String {
        switch activity {
        case .cooling: return "COOLING"
        case .heating: return "HEATING"
        case .auxHeat: return "AUX_HEAT"
        case .fan: return "FAN_ONLY"
        case .idle: return "STANDBY"
        }
    }

    private func isCurrentCycleFresh(_ c: Cycle, now: Date) -> Bool {
        guard let lastSample = store.stats.lastSampleDate else { return false }
        return now.timeIntervalSince(lastSample) < 35 * 60 && c.end >= lastSample
    }

    private func cycleText(activity: HVACActivity, now: Date) -> String {
        let s = store.stats
        if activity.isRunning, activity != .fan, let c = s.currentCycle, isCurrentCycleFresh(c, now: now) {
            return "running \(Dur.short(max(0, now.timeIntervalSince(c.start))))"
        }
        if activity.isRunning { return "just started" }
        if let end = s.lastCycleEnd {
            return "idle \(Dur.short(max(0, now.timeIntervalSince(end))))"
        }
        return " "
    }

    private func matrixCycleText(activity: HVACActivity, now: Date) -> String {
        let s = store.stats
        if activity.isRunning, activity != .fan, let c = s.currentCycle, isCurrentCycleFresh(c, now: now) {
            return "RUN \(Dur.short(max(0, now.timeIntervalSince(c.start))).uppercased())"
        }
        if activity.isRunning { return "RUN INIT" }
        if let end = s.lastCycleEnd {
            return "IDLE \(Dur.short(max(0, now.timeIntervalSince(end))).uppercased())"
        }
        return " "
    }
}

/// Raw oscilloscope/radar reticle for Matrix // Raw mode.
struct MatrixReticle: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.efficiencyMode) private var efficiencyMode
    var activity: HVACActivity
    var animate = true
    @State private var spin = false

    private var shouldAnimate: Bool { animate && !reduceMotion && !efficiencyMode.isEco && activity.isRunning }

    private var mainColor: Color { Theme.color(for: activity, theme: .matrix) }
    private var dimColor: Color {
        switch activity {
        case .heating, .auxHeat: return Theme.Matrix.amberDim
        default: return Theme.Matrix.greenFaint
        }
    }
    private var subColor: Color {
        switch activity {
        case .heating, .auxHeat: return Theme.Matrix.amberMid
        case .idle: return Theme.Matrix.greenDim
        default: return Theme.Matrix.greenMid
        }
    }
    private var code: String {
        switch activity {
        case .cooling: return "COOL"
        case .heating: return "HEAT"
        case .auxHeat: return "AUX"
        case .fan: return "FAN"
        case .idle: return "IDLE"
        }
    }
    private var subCode: String {
        switch activity {
        case .cooling(let s), .heating(let s): return "STG\(s)"
        case .auxHeat: return "EMRG"
        case .fan: return "CIRC"
        case .idle: return "00%"
        }
    }

    var body: some View {
        ZStack {
            Canvas { ctx, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                let outerR = min(size.width, size.height) / 2 - 2
                let innerR = outerR * 0.68

                // 24 radial ticks
                for i in 0..<24 {
                    let angle = (Double(i) * 15 - 90) * .pi / 180
                    let r1 = (i % 6 == 0) ? outerR - 8 : outerR - 5
                    let p1 = CGPoint(x: c.x + CGFloat(cos(angle)) * r1, y: c.y + CGFloat(sin(angle)) * r1)
                    let p2 = CGPoint(x: c.x + CGFloat(cos(angle)) * outerR, y: c.y + CGFloat(sin(angle)) * outerR)
                    var tick = Path()
                    tick.move(to: p1)
                    tick.addLine(to: p2)
                    let active = activity.isRunning && i < 16
                    ctx.stroke(tick, with: .color(active ? mainColor : dimColor),
                               lineWidth: i % 6 == 0 ? 1.4 : 0.9)
                }

                // Dashed inner ring
                let circleRect = CGRect(x: c.x - innerR, y: c.y - innerR, width: innerR * 2, height: innerR * 2)
                ctx.stroke(Path(ellipseIn: circleRect), with: .color(dimColor),
                           style: StrokeStyle(lineWidth: 1, dash: [2, 3]))

                // 4 cardinal crosshair notches
                let notchOffsets: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
                    (0, -innerR - 4, 0, -innerR + 1),
                    (0, innerR - 1, 0, innerR + 4),
                    (-innerR - 4, 0, -innerR + 1, 0),
                    (innerR - 1, 0, innerR + 4, 0)
                ]
                for n in notchOffsets {
                    var p = Path()
                    p.move(to: CGPoint(x: c.x + n.0, y: c.y + n.1))
                    p.addLine(to: CGPoint(x: c.x + n.2, y: c.y + n.3))
                    ctx.stroke(p, with: .color(mainColor), lineWidth: 1)
                }
            }

            if activity.isRunning {
                Circle()
                    .inset(by: 15)
                    .trim(from: 0, to: 0.64)
                    .stroke(mainColor, style: StrokeStyle(lineWidth: 2, lineCap: .butt))
                    .rotationEffect(.degrees(spin ? 270 : -90))
                    .shadow(color: efficiencyMode.isEco ? .clear : mainColor.opacity(0.5), radius: 4)
            }

            VStack(spacing: 1) {
                Text(code)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .tracking(1.0)
                    .foregroundStyle(mainColor)
                Text(subCode)
                    .font(.system(size: 8, weight: .medium, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(subColor)
            }
        }
        .accessibilityHidden(true)
        .onAppear { syncSpin() }
        .onDisappear { stopSpin() }
        .onChange(of: shouldAnimate) { syncSpin() }
        .onChange(of: activity) { syncSpin() }
    }

    private func syncSpin() {
        stopSpin()
        guard shouldAnimate else { return }
        withAnimation(.linear(duration: activity == .fan ? 3 : 7).repeatForever(autoreverses: false)) {
            spin = true
        }
    }

    private func stopSpin() {
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) { spin = false }
    }
}

/// A glowing orb: a rotating gradient ring and an animated icon while running.
struct StatusOrb: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.efficiencyMode) private var efficiencyMode
    var activity: HVACActivity
    var animate = true
    @State private var spin = false
    @State private var breathe = false

    private var shouldAnimate: Bool { animate && !reduceMotion && !efficiencyMode.isEco && activity.isRunning }

    var body: some View {
        let color = Theme.color(for: activity)
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [color.opacity(activity.isRunning ? 0.35 : 0.10), .clear],
                                     center: .center, startRadius: 4, endRadius: 52))
                .scaleEffect(breathe ? 1.08 : 0.94)

            Circle()
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 5)

            if activity.isRunning {
                Circle()
                    .inset(by: 2.5)
                    .trim(from: 0, to: 0.72)
                    .stroke(AngularGradient(colors: [color.opacity(0), color, .white.opacity(0.9)],
                                            center: .center, startAngle: .degrees(0), endAngle: .degrees(260)),
                            style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(spin ? 360 : 0))
                    .shadow(color: efficiencyMode.isEco ? .clear : color.opacity(0.7), radius: 6)
            }

            icon
                .font(.system(size: 34, weight: .medium))
                .foregroundStyle(activity.isRunning ? AnyShapeStyle(Theme.gradient(for: activity)) : AnyShapeStyle(.secondary))
        }
        .accessibilityHidden(true)
        .onAppear { syncAnimations() }
        .onDisappear { stopAnimations() }
        .onChange(of: shouldAnimate) { syncAnimations() }
        .onChange(of: activity) { syncAnimations() }
    }

    @ViewBuilder private var icon: some View {
        let image = Image(systemName: activity.symbol)
        switch activity {
        case .cooling, .fan:
            image.rotationEffect(.degrees(spin ? (activity == .fan ? 720 : 180) : 0))
        case .heating, .auxHeat:
            image.symbolEffect(.pulse, options: .repeating, isActive: shouldAnimate)
        case .idle:
            image
        }
    }

    private func syncAnimations() {
        stopAnimations()
        guard shouldAnimate else { return }
        withAnimation(.linear(duration: activity == .fan ? 2.5 : 6).repeatForever(autoreverses: false)) { spin = true }
        withAnimation(.easeInOut(duration: 2.2).repeatForever(autoreverses: true)) { breathe = true }
    }

    private func stopAnimations() {
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) {
            spin = false
            breathe = false
        }
    }
}

struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) { configuration.icon; configuration.title }
    }
}

/// Wraps chips onto multiple lines.
struct FlowRow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 360
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for v in subviews {
            let size = v.sizeThatFits(.unspecified)
            if x + size.width > width, x > 0 { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for v in subviews {
            let size = v.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowHeight + spacing; rowHeight = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
