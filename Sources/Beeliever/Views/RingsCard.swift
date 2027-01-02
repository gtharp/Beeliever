import SwiftUI

/// Apple Watch–style rings in Ecobee mode; segmented phosphor duty-cycle meters in Matrix mode.
struct RingsCard: View {
    @Environment(Store.self) private var store
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.efficiencyMode) private var efficiencyMode
    @State private var appeared = false

    private var instantRings: Bool { reduceMotion || efficiencyMode.isEco }

    var body: some View {
        let s = store.stats
        if theme.isMatrix {
            matrixBody(s)
        } else {
            ecobeeBody(s)
        }
    }

    private func matrixBody(_ s: Stats) -> some View {
        Card(matrixTitle: "TODAY_DUTY") {
            Text("TOTAL \(Dur.short(s.todayConditioning).uppercased()) // \(Dur.short(s.elapsedToday).uppercased())")
                .font(.system(size: 10, weight: .medium, design: .monospaced).monospacedDigit())
                .foregroundStyle(Theme.Matrix.greenMid)
        } content: {
            VStack(spacing: 7) {
                matrixMeterRow(
                    label: "COOL",
                    accessibleName: "Cooling",
                    fraction: s.dutyCycleCool,
                    seconds: s.todayCool,
                    labelColor: Theme.Matrix.greenHi,
                    barColor: Theme.Matrix.greenHi,
                    trackColor: Theme.Matrix.greenFaint,
                    valueColor: s.todayCool > 0 ? Theme.Matrix.greenHi : Theme.Matrix.greenDim,
                    pctColor: Theme.Matrix.greenDim,
                    glow: true
                )
                matrixMeterRow(
                    label: "HEAT",
                    accessibleName: "Heating",
                    fraction: s.dutyCycleHeat,
                    seconds: s.todayHeat + s.todayAux,
                    labelColor: Theme.Matrix.amberHi,
                    barColor: Theme.Matrix.amberHi,
                    trackColor: Theme.Matrix.amberFaint,
                    valueColor: (s.todayHeat + s.todayAux) > 0 ? Theme.Matrix.amberHi : Theme.Matrix.amberDim,
                    pctColor: Theme.Matrix.amberDim,
                    glow: true
                )
                matrixMeterRow(
                    label: "FAN",
                    accessibleName: "Fan",
                    fraction: s.dutyCycleFan,
                    seconds: s.todayFan,
                    labelColor: Theme.Matrix.greenMid,
                    barColor: Theme.Matrix.greenMid,
                    trackColor: Theme.Matrix.greenFaint,
                    valueColor: s.todayFan > 0 ? Theme.Matrix.greenMid : Theme.Matrix.greenDim,
                    pctColor: Theme.Matrix.greenDim,
                    glow: false
                )
            }
        }
    }

    private func matrixMeterRow(
        label: String,
        accessibleName: String,
        fraction: Double,
        seconds: Int,
        labelColor: Color,
        barColor: Color,
        trackColor: Color,
        valueColor: Color,
        pctColor: Color,
        glow: Bool
    ) -> some View {
        let pct = Int((fraction * 100).rounded())
        return HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(labelColor)
                .frame(width: 38, alignment: .leading)

            MatrixBlockBar(
                fraction: fraction,
                segments: 20,
                activeColor: barColor,
                inactiveColor: trackColor,
                height: 9,
                spacing: 2,
                glow: glow
            )

            Text(Dur.short(seconds))
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced).monospacedDigit())
                .foregroundStyle(valueColor)
                .frame(width: 42, alignment: .trailing)

            Text(String(format: "%02d%%", pct))
                .font(.system(size: 10, design: .monospaced).monospacedDigit())
                .foregroundStyle(pctColor)
                .frame(width: 28, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(accessibleName): \(Dur.short(seconds)), \(pct) percent of today")
    }

    private func ecobeeBody(_ s: Stats) -> some View {
        let rings: [(String, Color, Double, Int)] = [
            ("Cooling", Theme.cool, s.dutyCycleCool, s.todayCool),
            ("Heating", Theme.heat, s.dutyCycleHeat, s.todayHeat + s.todayAux),
            ("Fan", Theme.fan, s.dutyCycleFan, s.todayFan)
        ]

        return Card("Today") {
            if let v = s.vsYesterday {
                HStack(spacing: 4) {
                    DeltaBadge(fraction: v)
                    Text("vs. this time yesterday").font(.system(size: 10.5)).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        } content: {
            HStack(spacing: 16) {
                ZStack {
                    ForEach(Array(rings.enumerated()), id: \.offset) { i, ring in
                        Ring(progress: (appeared || instantRings) ? ring.2 : 0,
                             color: ring.1, lineWidth: 10, shadow: !efficiencyMode.isEco)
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
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Total runtime today: \(Dur.short(s.todayConditioning))")

                VStack(alignment: .leading, spacing: 9) {
                    ForEach(Array(rings.enumerated()), id: \.offset) { _, ring in
                        let pct = Int((ring.2 * 100).rounded())
                        HStack(spacing: 8) {
                            Circle().fill(ring.1).frame(width: 8, height: 8)
                            Text(ring.0).font(.system(size: 12, weight: .medium))
                            Spacer()
                            Text(Dur.short(ring.3))
                                .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                            Text("\(pct)%")
                                .font(.system(size: 10.5).monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 30, alignment: .trailing)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(ring.0): \(Dur.short(ring.3)), \(pct) percent of today")
                    }
                    Text("Percent of the day so far (\(Dur.short(s.elapsedToday))).")
                        .font(.system(size: 10)).foregroundStyle(.tertiary)
                }
            }
        }
        .onAppear {
            if instantRings {
                appeared = true
            } else {
                withAnimation(.spring(response: 1.1, dampingFraction: 0.8).delay(0.1)) { appeared = true }
            }
        }
    }
}

struct Ring: View {
    var progress: Double
    var color: Color
    var lineWidth: CGFloat
    var shadow = true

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
                .shadow(color: shadow ? color.opacity(0.35) : .clear, radius: 3)
        }
        .padding(lineWidth / 2)
        .accessibilityHidden(true)
    }
}
