import SwiftUI
import Charts

struct SensorsCard: View {
    @Environment(Store.self) private var store
    @Environment(\.appTheme) private var theme

    var body: some View {
        let sensors = store.snapshot.sensors
        let s = store.stats

        if !sensors.isEmpty {
            Card(
                "Rooms",
                matrixTitle: String(format: "ROOM_NODES [%02d]", sensors.count),
                trailing: spreadView(s)
            ) {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: theme.isMatrix ? 16 : 8),
                        GridItem(.flexible(), spacing: theme.isMatrix ? 16 : 8)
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

    private func spreadView(_ s: Stats) -> AnyView? {
        guard let w = s.warmestSensor?.temperature, let c = s.coolestSensor?.temperature else { return nil }
        let spread = String(format: "%.1f", store.tempDelta(w - c))
        if theme.isMatrix {
            return AnyView(
                Text("SPREAD \(spread)°")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced).monospacedDigit())
                    .foregroundStyle(w - c > 3 ? Theme.Matrix.amberHi : Theme.Matrix.greenMid)
            )
        }
        return AnyView(
            HStack(spacing: 4) {
                Image(systemName: "arrow.left.and.right")
                Text("\(spread)° spread")
            }
            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
            .foregroundStyle(w - c > 3 ? Theme.heat : .secondary)
        )
    }
}

private struct SensorTile: View {
    @Environment(Store.self) private var store
    @Environment(\.appTheme) private var theme
    var sensor: Sensor
    var history: [SensorSample]
    var reference: Double?
    var isWarmest: Bool
    var isCoolest: Bool
    @State private var hovering = false

    var body: some View {
        let temps = history.compactMap { store.temp($0.temperature) }
        let delta = (sensor.temperature != nil && reference != nil && !sensor.isThermostat)
            ? store.tempDelta(sensor.temperature! - reference!) : nil

        if theme.isMatrix {
            matrixTile(temps: temps, delta: delta)
        } else {
            ecobeeTile(temps: temps, delta: delta)
        }
    }

    private func matrixTile(temps: [Double], delta: Double?) -> some View {
        let isWarmDelta = (delta ?? 0) > 0.1
        let valueColor: Color = isWarmest ? Theme.Matrix.amberHi : Theme.Matrix.greenHi
        let lineColor: Color = isWarmest ? Theme.Matrix.amberHi : (isWarmDelta ? Theme.Matrix.amberMid : Theme.Matrix.greenHi)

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
                            .shadow(color: Theme.Matrix.greenHi.opacity(0.8), radius: 3)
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
                    .shadow(color: isWarmest ? Theme.Matrix.amberHi.opacity(0.35) : .clear, radius: 5)
                    .contentTransition(.numericText())
                Spacer(minLength: 0)
                if let delta, abs(delta) >= 0.1 {
                    Text(String(format: "%+.1f°", delta))
                        .font(.system(size: 10, weight: .semibold, design: .monospaced).monospacedDigit())
                        .foregroundStyle(delta > 0 ? Theme.Matrix.amberHi : Theme.Matrix.greenMid)
                }
            }

            if temps.count > 2, let lo = temps.min(), let hi = temps.max() {
                Chart {
                    ForEach(history) { p in
                        if let v = store.temp(p.temperature) {
                            LineMark(x: .value("t", p.date), y: .value("v", v))
                                .foregroundStyle(lineColor)
                                .lineStyle(StrokeStyle(lineWidth: 1.25))
                        }
                    }
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartYScale(domain: (lo - 0.5)...(hi + 0.3))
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
        .animation(.easeOut(duration: 0.15), value: hovering)
    }

    private func ecobeeTile(temps: [Double], delta: Double?) -> some View {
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
            if temps.count > 2, let lo = temps.min(), let hi = temps.max() {
                Chart {
                    ForEach(history) { p in
                        if let v = store.temp(p.temperature) {
                            AreaMark(x: .value("t", p.date), yStart: .value("lo", lo - 0.5), yEnd: .value("v", v))
                                .foregroundStyle(LinearGradient(colors: [tint.opacity(0.35), tint.opacity(0)],
                                                                startPoint: .top, endPoint: .bottom))
                                .interpolationMethod(.catmullRom)
                            LineMark(x: .value("t", p.date), y: .value("v", v))
                                .foregroundStyle(tint)
                                .lineStyle(StrokeStyle(lineWidth: 1.3))
                                .interpolationMethod(.catmullRom)
                        }
                    }
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartYScale(domain: (lo - 0.5)...(hi + 0.3))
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
        .animation(.easeOut(duration: 0.15), value: hovering)
    }

    private var tint: Color {
        if isWarmest { return Theme.heat }
        if isCoolest { return Theme.cool }
        return Color.primary.opacity(0.7)
    }
}
