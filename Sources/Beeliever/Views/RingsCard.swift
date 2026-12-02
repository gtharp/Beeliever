import SwiftUI

/// Apple Watch–style rings: share of today each piece of equipment has run.
struct RingsCard: View {
    @Environment(Store.self) private var store
    @State private var appeared = false

    var body: some View {
        let s = store.stats
        let rings: [(String, Color, Double, Int)] = [
            ("Cooling", Theme.cool, s.dutyCycleCool, s.todayCool),
            ("Heating", Theme.heat, s.dutyCycleHeat, s.todayHeat + s.todayAux),
            ("Fan", Theme.fan, s.dutyCycleFan, s.todayFan)
        ]

        Card("Today",
             trailing: s.vsYesterday.map { v in
                 AnyView(HStack(spacing: 4) {
                     DeltaBadge(fraction: v)
                     Text("vs. this time yesterday").font(.system(size: 10.5)).foregroundStyle(.secondary)
                 })
             }) {
            HStack(spacing: 16) {
                ZStack {
                    ForEach(Array(rings.enumerated()), id: \.offset) { i, ring in
                        Ring(progress: appeared ? ring.2 : 0, color: ring.1, lineWidth: 10)
                            .padding(CGFloat(i) * 12)
                    }
                    VStack(spacing: 0) {
                        Text(Dur.short(s.todayConditioning))
                            .font(.system(size: 10.5, weight: .bold, design: .rounded).monospacedDigit())
                            .minimumScaleFactor(0.7)
                            .lineLimit(1)
                        Text("runtime").font(.system(size: 8)).foregroundStyle(.secondary)
                    }
                    .frame(width: 44)
                }
                .frame(width: 116, height: 116)

                VStack(alignment: .leading, spacing: 9) {
                    ForEach(Array(rings.enumerated()), id: \.offset) { _, ring in
                        HStack(spacing: 8) {
                            Circle().fill(ring.1).frame(width: 8, height: 8)
                            Text(ring.0).font(.system(size: 12, weight: .medium))
                            Spacer()
                            Text(Dur.short(ring.3))
                                .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                            Text("\(Int((ring.2 * 100).rounded()))%")
                                .font(.system(size: 10.5).monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 30, alignment: .trailing)
                        }
                    }
                    Text("Percent of the day so far (\(Dur.short(s.elapsedToday))).")
                        .font(.system(size: 10)).foregroundStyle(.tertiary)
                }
            }
        }
        .onAppear { withAnimation(.spring(response: 1.1, dampingFraction: 0.8).delay(0.1)) { appeared = true } }
    }
}

struct Ring: View {
    var progress: Double
    var color: Color
    var lineWidth: CGFloat

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.16), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(progress, 1)))
                .stroke(
                    AngularGradient(colors: [color.opacity(0.75), color], center: .center,
                                    startAngle: .degrees(0), endAngle: .degrees(360 * max(progress, 0.01))),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: color.opacity(0.35), radius: 3)
        }
        .padding(lineWidth / 2)
    }
}
