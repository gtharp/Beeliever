import SwiftUI

struct HeroCard: View {
    @Environment(Store.self) private var store
    var animate = true

    var body: some View {
        let t = store.snapshot.thermostat
        let s = store.stats
        let activity = t?.activity ?? .idle

        Card {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("INDOOR")
                        .font(.system(size: 10.5, weight: .semibold)).tracking(0.8)
                        .foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text(store.tempString(t?.temperature, decimals: 1))
                            .font(.system(size: 50, weight: .thin, design: .rounded).monospacedDigit())
                            .contentTransition(.numericText())
                    }
                    HStack(spacing: 10) {
                        if let h = t?.humidity {
                            Label("\(h)%", systemImage: "humidity.fill")
                        }
                        if let hi = s.indoorHighToday, let lo = s.indoorLowToday {
                            Label("\(store.tempString(hi, decimals: 1)) / \(store.tempString(lo, decimals: 1))",
                                  systemImage: "arrow.up.arrow.down")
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
                    Text(cycleText(activity: activity))
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .frame(width: 120)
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

    private func cycleText(activity: HVACActivity) -> String {
        let s = store.stats
        if activity.isRunning, activity != .fan, let c = s.currentCycle {
            return "running \(Dur.short(Date().timeIntervalSince(c.start)))"
        }
        if activity.isRunning { return "just started" }
        if let end = s.lastCycleEnd {
            return "idle \(Dur.short(max(0, Date().timeIntervalSince(end))))"
        }
        return " "
    }
}

/// A glowing orb: a rotating gradient ring and an animated icon while running.
struct StatusOrb: View {
    var activity: HVACActivity
    var animate = true
    @State private var spin = false
    @State private var breathe = false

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
                    .shadow(color: color.opacity(0.7), radius: 6)
            }

            icon
                .font(.system(size: 34, weight: .medium))
                .foregroundStyle(activity.isRunning ? AnyShapeStyle(Theme.gradient(for: activity)) : AnyShapeStyle(.secondary))
        }
        .onAppear { startAnimations() }
        .onChange(of: activity) { startAnimations() }
    }

    @ViewBuilder private var icon: some View {
        let image = Image(systemName: activity.symbol)
        switch activity {
        case .cooling, .fan:
            image.rotationEffect(.degrees(spin ? (activity == .fan ? 720 : 180) : 0))
        case .heating, .auxHeat:
            image.symbolEffect(.pulse, options: .repeating, isActive: animate)
        case .idle:
            image
        }
    }

    private func startAnimations() {
        guard animate, activity.isRunning else { spin = false; breathe = false; return }
        spin = false
        breathe = false
        withAnimation(.linear(duration: activity == .fan ? 2.5 : 6).repeatForever(autoreverses: false)) { spin = true }
        withAnimation(.easeInOut(duration: 2.2).repeatForever(autoreverses: true)) { breathe = true }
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
