import SwiftUI

struct SensorsCard: View {
    @Environment(Store.self) private var store
    @Environment(\.appTheme) private var theme

    var body: some View {
        let sensors = store.snapshot.sensors
        let s = store.stats

        if !sensors.isEmpty {
            Card("Rooms", matrixTitle: String(format: "ROOM_NODES [%02d]", sensors.count)) {
                spreadView(s)
            } content: {
                LazyVGrid(
                    columns: [
                        GridItem(.adaptive(minimum: 155, maximum: 260), spacing: theme.isMatrix ? 16 : 8)
                    ],
                    spacing: theme.isMatrix ? 14 : 8
                ) {
                    ForEach(sensors) { sensor in
                        SensorTile(sensor: sensor,
                                   history: store.snapshot.sensorHistory[sensor.id] ?? [],
                                   reference: store.snapshot.thermostat?.temperature,
                                   isWarmest: sensor.id == s.warmestSensor?.id,
                                   isCoolest: sensor.id == s.coolestSensor?.id)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func spreadView(_ s: Stats) -> some View {
        if let w = s.warmestSensor?.temperature, let c = s.coolestSensor?.temperature {
            let spread = String(format: "%.1f", store.tempDelta(w - c))
            if theme.isMatrix {
                Text("SPREAD \(spread)°")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced).monospacedDigit())
                    .foregroundStyle(w - c > 3 ? Theme.Matrix.amberHi : Theme.Matrix.greenMid)
                    .accessibilityLabel("\(spread) degree temperature spread across rooms")
            } else {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.left.and.right")
                    Text("\(spread)° spread")
                }
                .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                .foregroundStyle(w - c > 3 ? Theme.heat : .secondary)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(spread) degree temperature spread across rooms")
            }
        }
    }
}

private struct SensorTile: View {
    @Environment(Store.self) private var store
    @Environment(\.appTheme) private var theme
    @Environment(\.efficiencyMode) private var efficiencyMode
    var sensor: Sensor
    var history: [SensorSample]
    var reference: Double?
    var isWarmest: Bool
    var isCoolest: Bool
    @State private var hovering = false

    var body: some View {
        let points: [(Date, Double)] = history.compactMap { p in
            store.temp(p.temperature).map { (p.date, $0) }
        }
        let delta = (sensor.temperature != nil && reference != nil && !sensor.isThermostat)
            ? store.tempDelta(sensor.temperature! - reference!) : nil

        Group {
            if theme.isMatrix {
                matrixTile(points: points, delta: delta)
            } else {
                ecobeeTile(points: points, delta: delta)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary(delta: delta))
    }

    private func accessibilitySummary(delta: Double?) -> String {
        var parts = ["\(sensor.name), \(store.tempString(sensor.temperature, decimals: 1, unit: true))"]
        if let delta, abs(delta) >= 0.1 {
            parts.append(String(format: "%+.1f degrees vs thermostat", delta))
        }
        if sensor.occupancy == true { parts.append("occupied") }
        if isWarmest { parts.append("warmest room") }
        if isCoolest { parts.append("coolest room") }
        return parts.joined(separator: ", ")
    }

    private func matrixTile(points: [(Date, Double)], delta: Double?) -> some View {
        let isWarmDelta = (delta ?? 0) > 0.1
        let valueColor: Color = isWarmest ? Theme.Matrix.amberHi : Theme.Matrix.greenHi
        let lineColor: Color = isWarmest ? Theme.Matrix.amberHi : (isWarmDelta ? Theme.Matrix.amberMid : Theme.Matrix.greenHi)
        let glow = !efficiencyMode.isEco

        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(Theme.Matrix.formatNodeName(sensor.name))
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .tracking(0.4)
                    .foregroundStyle(Theme.Matrix.greenDim)
                    .lineLimit(1)
                Spacer(minLength: 2)
                if sensor.occupancy == true {
                    HStack(spacing: 3) {
                        Rectangle()
                            .fill(Theme.Matrix.greenHi)
                            .frame(width: 5, height: 5)
                            .shadow(color: glow ? Theme.Matrix.greenHi.opacity(0.8) : .clear, radius: 3)
                        Text("OCC")
                            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(Theme.Matrix.greenHi)
                    }
                    .help("Someone is in this room")
                } else if isWarmest {
                    Text("MAX")
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(Theme.Matrix.amberHi)
                        .help("Warmest room")
                } else if isCoolest {
                    Text("MIN")
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(Theme.Matrix.greenMid)
                        .help("Coolest room")
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(store.tempString(sensor.temperature, decimals: 1))
                    .font(.system(size: 20, weight: .regular, design: .monospaced).monospacedDigit())
                    .foregroundStyle(valueColor)
                    .shadow(color: (glow && isWarmest) ? Theme.Matrix.amberHi.opacity(0.35) : .clear, radius: 5)
                    .contentTransition(.numericText())
                Spacer(minLength: 0)
                if let delta, abs(delta) >= 0.1 {
                    Text(String(format: "%+.1f°", delta))
                        .font(.system(size: 10, weight: .semibold, design: .monospaced).monospacedDigit())
                        .foregroundStyle(delta > 0 ? Theme.Matrix.amberHi : Theme.Matrix.greenMid)
                }
            }

            if points.count > 2, let lo = points.map(\.1).min(), let hi = points.map(\.1).max() {
                Sparkline(points: points, minVal: lo, maxVal: hi, color: lineColor, fillArea: false, lineWidth: 1.25)
                    .frame(height: 24)

                if hovering {
                    Text("24H \(String(format: "%.1f", lo))°..\(String(format: "%.1f", hi))°")
                        .font(.system(size: 9, design: .monospaced).monospacedDigit())
                        .foregroundStyle(Theme.Matrix.greenDim)
                }
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .animation(efficiencyMode.isEco ? nil : .easeOut(duration: 0.15), value: hovering)
    }

    private func ecobeeTile(points: [(Date, Double)], delta: Double?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: sensor.isThermostat ? "thermometer.medium" : "sensor.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                Text(sensor.name)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if sensor.occupancy == true {
                    Image(systemName: "figure.stand")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.occupied)
                        .help("Someone is in this room")
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(store.tempString(sensor.temperature, decimals: 1))
                    .font(.system(size: 22, weight: .regular, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText())
                if let delta, abs(delta) >= 0.1 {
                    Text(String(format: "%+.1f°", delta))
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(delta > 0 ? Theme.heat : Theme.cool)
                }
                Spacer(minLength: 0)
                if isWarmest { Image(systemName: "sun.max.fill").font(.system(size: 9)).foregroundStyle(Theme.heat).help("Warmest room") }
                if isCoolest { Image(systemName: "snowflake").font(.system(size: 9)).foregroundStyle(Theme.cool).help("Coolest room") }
            }
            if points.count > 2, let lo = points.map(\.1).min(), let hi = points.map(\.1).max() {
                Sparkline(points: points, minVal: lo, maxVal: hi, color: tint, fillArea: true, lineWidth: 1.3)
                    .frame(height: 26)
                if hovering {
                    Text("24h  \(String(format: "%.1f", lo))° – \(String(format: "%.1f", hi))°")
                        .font(.system(size: 9.5).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(hovering ? 0.08 : 0.04)))
        .onHover { hovering = $0 }
        .animation(efficiencyMode.isEco ? nil : .easeOut(duration: 0.15), value: hovering)
    }

    private var tint: Color {
        if isWarmest { return Theme.heat }
        if isCoolest { return Theme.cool }
        return Color.primary.opacity(0.7)
    }
}

/// Lightweight Canvas sparkline replacing per-tile Swift Charts overhead.
private struct Sparkline: View {
    var points: [(Date, Double)]
    var minVal: Double
    var maxVal: Double
    var color: Color
    var fillArea: Bool
    var lineWidth: CGFloat

    var body: some View {
        Canvas { ctx, size in
            guard points.count > 1,
                  let t0 = points.first?.0.timeIntervalSince1970,
                  let t1 = points.last?.0.timeIntervalSince1970 else { return }
            let tSpan = max(1, t1 - t0)
            let lo = minVal - 0.5
            let hi = maxVal + 0.3
            let vSpan = max(0.01, hi - lo)

            var line = Path()
            var firstPt = CGPoint.zero
            var lastPt = CGPoint.zero
            for (idx, p) in points.enumerated() {
                let x = CGFloat((p.0.timeIntervalSince1970 - t0) / tSpan) * size.width
                let normY = (p.1 - lo) / vSpan
                let y = size.height * CGFloat(1 - normY)
                let cg = CGPoint(x: x, y: y)
                if idx == 0 {
                    line.move(to: cg)
                    firstPt = cg
                } else {
                    line.addLine(to: cg)
                }
                lastPt = cg
            }

            if fillArea {
                var area = line
                area.addLine(to: CGPoint(x: lastPt.x, y: size.height))
                area.addLine(to: CGPoint(x: firstPt.x, y: size.height))
                area.closeSubpath()
                let gradient = Gradient(colors: [color.opacity(0.32), color.opacity(0)])
                ctx.fill(area, with: .linearGradient(gradient, startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            }
            ctx.stroke(line, with: .color(color),
                       style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}
