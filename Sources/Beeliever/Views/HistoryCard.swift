import SwiftUI
import Charts

enum HistoryRange: String, CaseIterable, Identifiable {
    case day = "24 Hours", week = "7 Days", month = "30 Days"
    var id: String { rawValue }
    var shortLabel: String {
        switch self {
        case .day: return "24H"
        case .week: return "7D"
        case .month: return "30D"
        }
    }
}

struct HistoryCard: View {
    @Environment(Store.self) private var store
    @Environment(\.appTheme) private var theme
    @State private var range: HistoryRange = .day

    var body: some View {
        if theme.isMatrix {
            Card(matrixTitle: "HISTORY") {
                HStack(spacing: 8) {
                    ForEach(HistoryRange.allCases) { item in
                        let active = range == item
                        Button {
                            range = item
                        } label: {
                            Text(item.shortLabel)
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .tracking(0.6)
                                .foregroundStyle(active ? Color.black : Theme.Matrix.greenDim)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(active ? Theme.Matrix.greenHi : Color.clear)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.rawValue)
                        .accessibilityAddTraits(active ? .isSelected : [])
                    }
                }
            } content: {
                switch range {
                case .day: DayChart()
                case .week: WeekChart()
                case .month: MonthChart()
                }
            }
        } else {
            Card {
                Picker("", selection: $range) {
                    ForEach(HistoryRange.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                switch range {
                case .day: DayChart()
                case .week: WeekChart()
                case .month: MonthChart()
                }
            }
        }
    }
}

// MARK: - 24 hours

private struct DayChart: View {
    @Environment(Store.self) private var store
    @Environment(\.appTheme) private var theme
    /// Raw hover position; changes on every mouse move, so the body never reads it.
    @State private var hover: Date?
    /// Timestamp of the 5-minute sample nearest the pointer; changes only when that sample does.
    @State private var pickedDate: Date?

    var body: some View {
        let isMatrix = theme.isMatrix
        let s = store.stats
        let samples = s.day24Samples
        let anyHeat = s.day24AnyHeat, anyCool = s.day24AnyCool
        let lo = (store.temp(s.day24MinTempF) ?? 60) - 1.5
        let hi = (store.temp(s.day24MaxTempF) ?? 90) + 1.5
        let active = s.day24Active
        let pick = pickedDate.flatMap { d in samples.first { $0.date == d } }

        let indoorColor: Color = isMatrix ? Theme.Matrix.greenHi : .primary
        let outdoorColor: Color = isMatrix ? Theme.Matrix.amberHi : Theme.outdoor
        let coolSpColor: Color = isMatrix ? Theme.Matrix.greenDim : Theme.cool.opacity(0.8)
        let heatSpColor: Color = isMatrix ? Theme.Matrix.amberMid : Theme.heat.opacity(0.8)
        let gridColor: Color = isMatrix ? Theme.Matrix.greenFaint : Color.primary.opacity(0.06)

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: isMatrix ? 10 : 12) {
                legend(isMatrix ? "INDOOR" : "Indoor", indoorColor)
                legend(isMatrix ? "EXT" : "Outdoor", outdoorColor, dashed: true)
                if anyHeat { legend(isMatrix ? "HEAT_SP" : "Heat to", heatSpColor, dashed: true) }
                if anyCool { legend(isMatrix ? "COOL_SP" : "Cool to", coolSpColor, dashed: true) }
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: isMatrix ? 0 : 2)
                        .fill((isMatrix ? Theme.Matrix.greenHi : Theme.cool).opacity(0.28))
                        .frame(width: 10, height: 8)
                    Text(isMatrix ? "RUN" : "Running")
                }
            }
            .font(isMatrix ? .system(size: 9.5, design: .monospaced) : .system(size: 10))
            .foregroundStyle(isMatrix ? Theme.Matrix.greenDim : .secondary)

            Chart {
                ForEach(active) { r in
                    RectangleMark(xStart: .value("t", r.date), xEnd: .value("t", r.date.addingTimeInterval(300)))
                        .foregroundStyle(Theme.color(for: r.dominantActivity, theme: theme).opacity(isMatrix ? 0.14 : 0.22))
                }
                ForEach(samples) { r in
                    if let v = store.temp(r.outdoorTemperature) {
                        LineMark(x: .value("Time", r.date), y: .value("Temp", v), series: .value("s", "Outdoor"))
                            .foregroundStyle(outdoorColor)
                            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                            .interpolationMethod(.catmullRom)
                    }
                    if let v = store.temp(r.setpointCool), showsCool(r) {
                        LineMark(x: .value("Time", r.date), y: .value("Temp", v), series: .value("s", "Cool setpoint"))
                            .foregroundStyle(coolSpColor)
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 2]))
                            .interpolationMethod(.stepEnd)
                    }
                    if let v = store.temp(r.setpointHeat), showsHeat(r) {
                        LineMark(x: .value("Time", r.date), y: .value("Temp", v), series: .value("s", "Heat setpoint"))
                            .foregroundStyle(heatSpColor)
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 2]))
                            .interpolationMethod(.stepEnd)
                    }
                    if let v = store.temp(r.indoorTemperature) {
                        LineMark(x: .value("Time", r.date), y: .value("Temp", v), series: .value("s", "Indoor"))
                            .foregroundStyle(indoorColor)
                            .lineStyle(StrokeStyle(lineWidth: 2))
                            .interpolationMethod(.catmullRom)
                    }
                }
                if let pick {
                    RuleMark(x: .value("Selected", pick.date))
                        .foregroundStyle(isMatrix ? Theme.Matrix.greenMid : Color.primary.opacity(0.35))
                        .annotation(position: .top, spacing: 0, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                            DayTooltip(store: store, sample: pick, theme: theme)
                        }
                    if let v = store.temp(pick.indoorTemperature) {
                        PointMark(x: .value("Time", pick.date), y: .value("Temp", v))
                            .foregroundStyle(indoorColor).symbolSize(40)
                    }
                }
            }
            .chartYScale(domain: lo...hi)
            .chartXSelection(value: $hover)
            .onChange(of: hover) { _, d in
                let nearest = d.flatMap { Self.nearestSampleDate(to: $0, in: samples) }
                if nearest != pickedDate { pickedDate = nearest }
            }
            .chartXAxis {
                AxisMarks(preset: .aligned, values: .stride(by: .hour, count: 6)) { _ in
                    AxisGridLine(stroke: isMatrix ? StrokeStyle(lineWidth: 0.75, dash: [1, 4]) : StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(gridColor)
                    if isMatrix {
                        AxisValueLabel(format: .dateTime.hour())
                            .font(.system(size: 8.5, design: .monospaced))
                            .foregroundStyle(Theme.Matrix.greenDim)
                    } else {
                        AxisValueLabel(format: .dateTime.hour())
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { v in
                    AxisGridLine(stroke: isMatrix ? StrokeStyle(lineWidth: 0.75, dash: [1, 4]) : StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(gridColor)
                    AxisValueLabel {
                        if let d = v.as(Double.self) {
                            Text("\(Int(d))°")
                                .font(isMatrix ? .system(size: 8.5, design: .monospaced) : .system(size: 9.5))
                                .foregroundStyle(isMatrix ? Theme.Matrix.greenDim : .secondary)
                        }
                    }
                }
            }
            .frame(height: 170)

            ActivityStrip(samples: samples, theme: theme)
                .frame(height: 10)
                .padding(.trailing, 26)
        }
    }

    /// O(log n) lookup in time-sorted samples to avoid linear scans on every hover pixel.
    private static func nearestSampleDate(to target: Date, in samples: [RuntimeSample]) -> Date? {
        guard !samples.isEmpty else { return nil }
        var lo = 0, hi = samples.count - 1
        while lo < hi {
            let mid = (lo + hi) / 2
            if samples[mid].date < target { lo = mid + 1 } else { hi = mid }
        }
        if lo == 0 { return samples[0].date }
        let before = samples[lo - 1].date
        let after = samples[lo].date
        return abs(before.timeIntervalSince(target)) <= abs(after.timeIntervalSince(target)) ? before : after
    }

    /// Which setpoints matter depends on the mode the thermostat was in.
    private func showsCool(_ r: RuntimeSample) -> Bool { ["cool", "auto"].contains(r.systemMode ?? "") }
    private func showsHeat(_ r: RuntimeSample) -> Bool { ["heat", "auto", "auxiliary_heat"].contains(r.systemMode ?? "") }

    private func legend(_ name: String, _ color: Color, dashed: Bool = false) -> some View {
        HStack(spacing: 4) {
            Path { p in p.move(to: .init(x: 0, y: 4)); p.addLine(to: .init(x: 12, y: 4)) }
                .stroke(color, style: StrokeStyle(lineWidth: 2, dash: dashed ? [3, 2] : []))
                .frame(width: 12, height: 8)
            Text(name)
        }
    }
}

/// Rendered inside a Charts annotation, which doesn't carry the app's custom
/// environment (reading @Environment(Store.self) there crashes), so the store and theme are passed in.
private struct DayTooltip: View {
    var store: Store
    var sample: RuntimeSample
    var theme: AppTheme

    var body: some View {
        if theme.isMatrix {
            VStack(alignment: .leading, spacing: 2) {
                Text(sample.date, format: .dateTime.weekday(.abbreviated).hour().minute())
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.Matrix.greenMid)
                HStack(spacing: 8) {
                    Text("IN \(store.tempString(sample.indoorTemperature, decimals: 1))")
                        .foregroundStyle(Theme.Matrix.greenHi)
                    Text("EXT \(store.tempString(sample.outdoorTemperature))")
                        .foregroundStyle(Theme.Matrix.amberHi)
                }
                Text((sample.dominantActivity.label + (sample.climate.map { " · \($0)" } ?? "")).uppercased())
                    .foregroundStyle(Theme.color(for: sample.dominantActivity, theme: .matrix))
            }
            .font(.system(size: 9.5, design: .monospaced).monospacedDigit())
            .padding(6)
            .background(Color.black)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Text(sample.date, format: .dateTime.weekday(.abbreviated).hour().minute())
                    .font(.system(size: 10, weight: .semibold))
                HStack(spacing: 8) {
                    Text("In \(store.tempString(sample.indoorTemperature, decimals: 1))")
                    Text("Out \(store.tempString(sample.outdoorTemperature))").foregroundStyle(Theme.outdoor)
                }
                Text(sample.dominantActivity.label + (sample.climate.map { " · \($0)" } ?? ""))
                    .foregroundStyle(Theme.color(for: sample.dominantActivity))
            }
            .font(.system(size: 10).monospacedDigit())
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 7).fill(.regularMaterial))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.primary.opacity(0.1)))
        }
    }
}

/// A thin barcode of every 5-minute interval, colored by what was running.
private struct ActivityStrip: View {
    var samples: [RuntimeSample]
    var theme: AppTheme

    var body: some View {
        let isMatrix = theme.isMatrix
        Canvas { ctx, size in
            guard let first = samples.first?.date, let last = samples.last?.date else { return }
            let span = max(300, last.addingTimeInterval(300).timeIntervalSince(first))
            for s in samples where s.dominantActivity != .idle {
                let x = s.date.timeIntervalSince(first) / span * size.width
                let w = max(1, 300 / span * size.width)
                let intensity = Double(max(s.anyConditioning, s.fan)) / 300
                let rect = CGRect(x: x, y: 0, width: w + 0.4, height: size.height)
                let path = isMatrix ? Path(rect) : Path(roundedRect: rect, cornerRadius: 1)
                ctx.fill(path,
                         with: .color(Theme.color(for: s.dominantActivity, theme: theme).opacity(0.35 + 0.65 * intensity)))
            }
        }
        .background(
            RoundedRectangle(cornerRadius: isMatrix ? 0 : 3)
                .fill(isMatrix ? Theme.Matrix.greenTrack : Color.primary.opacity(0.06))
        )
        .clipShape(RoundedRectangle(cornerRadius: isMatrix ? 0 : 3))
        .accessibilityLabel("24-hour HVAC activity timeline")
    }
}

// MARK: - 7 days

private struct RuntimeBar: Identifiable {
    var id: String { day.dateString + kind }
    var day: DaySummary
    var kind: String
    var hours: Double
}

private func bars(_ days: [DaySummary]) -> [RuntimeBar] {
    days.flatMap { d in
        [RuntimeBar(day: d, kind: "Cooling", hours: Dur.hours(d.cool)),
         RuntimeBar(day: d, kind: "Heating", hours: Dur.hours(d.heat)),
         RuntimeBar(day: d, kind: "Aux heat", hours: Dur.hours(d.aux))]
    }.filter { $0.hours > 0 }
}

private let ecobeeKindColors: KeyValuePairs<String, Color> = ["Cooling": Theme.cool, "Heating": Theme.heat, "Aux heat": Theme.aux]
private let matrixKindColors: KeyValuePairs<String, Color> = ["Cooling": Theme.Matrix.greenHi, "Heating": Theme.Matrix.amberHi, "Aux heat": Theme.Matrix.amberMid]

private struct WeekChart: View {
    @Environment(Store.self) private var store
    @Environment(\.appTheme) private var theme
    /// Raw hover position; changes on every mouse move, so the body never reads it.
    @State private var hover: Date?
    /// The hovered day; only changes when the pointer crosses into another day.
    @State private var pickedDay: String?

    var body: some View {
        let isMatrix = theme.isMatrix
        let s = store.stats
        let week = s.week
        let pickDay = pickedDay.flatMap { key in week.first { $0.dateString == key } }
        let highs = Dictionary(week.compactMap { d in d.maxOutdoor.map { (d.dateString, $0) } },
                               uniquingKeysWith: { a, _ in a })
        let cal = s.calendar
        let gridColor: Color = isMatrix ? Theme.Matrix.greenFaint : Color.primary.opacity(0.06)

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Dur.short(s.weekConditioning))
                    .font(isMatrix
                          ? .system(size: 18, weight: .bold, design: .monospaced).monospacedDigit()
                          : .system(size: 22, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(isMatrix ? (s.coolingSeason ? Theme.Matrix.greenHi : Theme.Matrix.amberHi) : .primary)
                Text(isMatrix ? "7D TOTAL" : "this week")
                    .font(isMatrix ? .system(size: 9.5, design: .monospaced) : .system(size: 11))
                    .foregroundStyle(isMatrix ? Theme.Matrix.greenDim : .secondary)
                if let v = s.vsLastWeek { DeltaBadge(fraction: v) }
                Spacer()
                Text(String(format: isMatrix ? "EST $%.2f" : "≈ $%.2f", s.costWeek))
                    .font(isMatrix ? .system(size: 11, weight: .semibold, design: .monospaced).monospacedDigit()
                                   : .system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(isMatrix ? Theme.Matrix.amberHi : .secondary)
            }

            let weekBars = bars(week)
            let xStart = week.first?.date ?? s.startOfToday
            let xEnd = (week.last?.date ?? s.startOfToday).addingTimeInterval(86_400)
            Chart(weekBars) { b in
                BarMark(x: .value("Day", b.day.date, unit: .day), y: .value("Hours", b.hours))
                    .foregroundStyle(by: .value("Kind", b.kind))
                    .cornerRadius(isMatrix ? 0 : 4)
                    .opacity(pickDay == nil || pickDay?.dateString == b.day.dateString ? 1 : 0.4)
            }
            .chartXScale(domain: xStart...xEnd)
            .chartForegroundStyleScale(isMatrix ? matrixKindColors : ecobeeKindColors)
            .chartLegend(.hidden)
            .chartXSelection(value: $hover)
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) { _ in
                    if isMatrix {
                        AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(Theme.Matrix.greenDim)
                    } else {
                        AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
                    }
                }
            }
            // Outdoor highs under the weekday labels. An overlay (not annotations,
            // which Charts re-lays out on hover and made the bars jitter) can't move the plot.
            .chartOverlay { proxy in
                GeometryReader { geo in
                    if let anchor = proxy.plotFrame {
                        let plot = geo[anchor]
                        ForEach(week) { d in
                            if let hi = highs[d.dateString],
                               let x = proxy.position(forX: d.date.addingTimeInterval(12 * 3600)) {
                                Text(store.tempString(hi))
                                    .font(isMatrix
                                          ? .system(size: 9, weight: .medium, design: .monospaced).monospacedDigit()
                                          : .system(size: 9.5, weight: .medium).monospacedDigit())
                                    .foregroundStyle(isMatrix ? Theme.Matrix.amberHi : Theme.outdoor)
                                    .fixedSize()
                                    .position(x: plot.minX + x, y: plot.maxY + 26)
                            }
                        }
                    }
                }
                .allowsHitTesting(false)
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { v in
                    AxisGridLine(stroke: isMatrix ? StrokeStyle(lineWidth: 0.75, dash: [1, 4]) : StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(gridColor)
                    AxisValueLabel {
                        if let h = v.as(Double.self) {
                            Text("\(Int(h))h")
                                .font(isMatrix ? .system(size: 8.5, design: .monospaced) : .system(size: 9.5))
                                .foregroundStyle(isMatrix ? Theme.Matrix.greenDim : .secondary)
                        }
                    }
                }
            }
            .frame(height: 160)
            .padding(.bottom, 14)
            .onChange(of: hover) { _, d in
                let key = d.map { Fmt.ymdString(from: $0, calendar: cal) }
                if key != pickedDay { pickedDay = key }
            }

            // Fixed-size area so swapping hint ↔ details never shifts the layout.
            Group {
                if let d = pickDay {
                    DayDetail(day: d)
                } else {
                    Text(isMatrix
                         ? "BARS=RUNTIME HRS · AMBER=OUTDOOR HIGH · HOVER FOR DETAIL"
                         : "Bars show hours of heating or cooling. The yellow number under each day is the outdoor high. Hover a day for details.")
                        .font(isMatrix ? .system(size: 9.5, design: .monospaced) : .system(size: 10))
                        .foregroundStyle(isMatrix ? AnyShapeStyle(Theme.Matrix.greenDim) : AnyShapeStyle(.tertiary))
                }
            }
            .lineLimit(2)
            .frame(maxWidth: .infinity, minHeight: 28, maxHeight: 28, alignment: .topLeading)
        }
    }
}

private struct DayDetail: View {
    @Environment(Store.self) private var store
    @Environment(\.appTheme) private var theme
    var day: DaySummary

    var body: some View {
        if theme.isMatrix {
            HStack(spacing: 8) {
                Text(day.date, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                    .fontWeight(.bold)
                    .foregroundStyle(Theme.Matrix.greenHi)
                if day.cool > 0 { Text("C:\(Dur.short(day.cool))").foregroundStyle(Theme.Matrix.greenHi) }
                if day.heat + day.aux > 0 { Text("H:\(Dur.short(day.heat + day.aux))").foregroundStyle(Theme.Matrix.amberHi) }
                Text("F:\(Dur.short(day.fan))").foregroundStyle(Theme.Matrix.greenMid)
                if let a = day.avgOutdoor { Text("EXT \(store.tempString(a))").foregroundStyle(Theme.Matrix.amberMid) }
            }
            .font(.system(size: 10, design: .monospaced).monospacedDigit())
        } else {
            HStack(spacing: 10) {
                Text(day.date, format: .dateTime.weekday(.wide).month(.abbreviated).day())
                    .font(.system(size: 11, weight: .semibold))
                if day.cool > 0 { Label(Dur.short(day.cool), systemImage: "snowflake").foregroundStyle(Theme.cool) }
                if day.heat + day.aux > 0 { Label(Dur.short(day.heat + day.aux), systemImage: "flame.fill").foregroundStyle(Theme.heat) }
                Label(Dur.short(day.fan), systemImage: "fan.fill").foregroundStyle(Theme.fan)
                if let a = day.avgOutdoor { Text("avg \(store.tempString(a)) out").foregroundStyle(.secondary) }
            }
            .font(.system(size: 10.5).monospacedDigit())
            .labelStyle(TightLabel())
        }
    }
}

// MARK: - 30 days

private struct MonthChart: View {
    @Environment(Store.self) private var store
    @Environment(\.appTheme) private var theme
    /// Raw hover position; changes on every mouse move, so the body never reads it.
    @State private var hover: Date?
    /// The hovered day; only changes when the pointer crosses into another day.
    @State private var pickedDay: String?

    var body: some View {
        let isMatrix = theme.isMatrix
        let s = store.stats
        let month = s.month
        let pickDay = pickedDay.flatMap { key in month.first { $0.dateString == key } }
        let cal = s.calendar
        let total = month.reduce(0) { $0 + $1.cool + $1.heat + $1.aux }
        let gridColor: Color = isMatrix ? Theme.Matrix.greenFaint : Color.primary.opacity(0.06)

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Dur.short(total))
                    .font(isMatrix
                          ? .system(size: 18, weight: .bold, design: .monospaced).monospacedDigit()
                          : .system(size: 22, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(isMatrix ? (s.coolingSeason ? Theme.Matrix.greenHi : Theme.Matrix.amberHi) : .primary)
                Text(isMatrix ? "30D TOTAL" : "in 30 days")
                    .font(isMatrix ? .system(size: 9.5, design: .monospaced) : .system(size: 11))
                    .foregroundStyle(isMatrix ? Theme.Matrix.greenDim : .secondary)
                Spacer()
                Text(String(format: isMatrix ? "EST $%.0f" : "≈ $%.0f", s.costMonth))
                    .font(isMatrix ? .system(size: 11, weight: .semibold, design: .monospaced).monospacedDigit()
                                   : .system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(isMatrix ? Theme.Matrix.amberHi : .secondary)
            }

            let monthBars = bars(month)
            let xStart = month.first?.date ?? s.startOfToday
            let xEnd = (month.last?.date ?? s.startOfToday).addingTimeInterval(86_400)
            Chart(monthBars) { b in
                BarMark(x: .value("Day", b.day.date, unit: .day), y: .value("Hours", b.hours))
                    .foregroundStyle(by: .value("Kind", b.kind))
                    .cornerRadius(isMatrix ? 0 : 2)
                    .opacity(pickDay == nil || pickDay?.dateString == b.day.dateString ? 1 : 0.4)
            }
            .chartXScale(domain: xStart...xEnd)
            .chartForegroundStyleScale(isMatrix ? matrixKindColors : ecobeeKindColors)
            .chartLegend(.hidden)
            .chartXSelection(value: $hover)
            .onChange(of: hover) { _, d in
                let key = d.map { Fmt.ymdString(from: $0, calendar: cal) }
                if key != pickedDay { pickedDay = key }
            }
            .chartXAxis {
                AxisMarks(preset: .aligned, values: .stride(by: .day, count: 7)) { _ in
                    if isMatrix {
                        AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                            .font(.system(size: 8.5, design: .monospaced))
                            .foregroundStyle(Theme.Matrix.greenDim)
                    } else {
                        AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { v in
                    AxisGridLine(stroke: isMatrix ? StrokeStyle(lineWidth: 0.75, dash: [1, 4]) : StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(gridColor)
                    AxisValueLabel {
                        if let h = v.as(Double.self) {
                            Text("\(Int(h))h")
                                .font(isMatrix ? .system(size: 8.5, design: .monospaced) : .system(size: 9.5))
                                .foregroundStyle(isMatrix ? Theme.Matrix.greenDim : .secondary)
                        }
                    }
                }
            }
            .frame(height: 120)

            // Always reserve the row so the scatter below doesn't jump on hover.
            Group {
                if let d = pickDay { DayDetail(day: d) } else { Color.clear }
            }
            .frame(maxWidth: .infinity, minHeight: 16, maxHeight: 16, alignment: .leading)

            WeatherScatter()
        }
    }
}

enum ScatterMode: String, CaseIterable, Identifiable {
    case cooling = "Cooling", heating = "Heating"
    var id: String { rawValue }
    var shortLabel: String { self == .cooling ? "COOL" : "HEAT" }
}

private struct ScatterPoint: Identifiable {
    var id: String { day.dateString }
    var day: DaySummary
    var x: Double   // average outdoor temp, display units
    var y: Double   // hours of runtime
}

/// beestat's signature insight: how much harder the system works as it gets
/// hotter (or colder) outside, with a fitted trend line.
private struct WeatherScatter: View {
    @Environment(Store.self) private var store
    @Environment(\.appTheme) private var theme
    /// nil = follow the season automatically.
    @State private var choice: ScatterMode?
    /// Day under the pointer; changes only when the nearest dot changes.
    @State private var hovered: String?

    private static let minDaysForSwitch = 3

    var body: some View {
        let isMatrix = theme.isMatrix
        let s = store.stats
        let days = Array(s.month.dropLast())   // full days only
        let coolPoints = points(days) { $0.cool }
        let heatPoints = points(days) { $0.heat + $0.aux }
        let both = coolPoints.count >= Self.minDaysForSwitch && heatPoints.count >= Self.minDaysForSwitch
        let auto: ScatterMode = s.coolingSeason ? .cooling : .heating
        let mode: ScatterMode = both ? (choice ?? auto)
            : (coolPoints.count >= heatPoints.count ? .cooling : .heating)
        let pts = mode == .cooling ? coolPoints : heatPoints

        if !coolPoints.isEmpty || !heatPoints.isEmpty {
            if !isMatrix {
                Divider().opacity(0.5)
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(isMatrix
                         ? (mode == .cooling ? "// COOLING_VS_EXT" : "// HEATING_VS_EXT")
                         : (mode == .cooling ? "COOLING VS. OUTDOOR TEMP" : "HEATING VS. OUTDOOR TEMP"))
                        .font(isMatrix ? .system(size: 10, weight: .semibold, design: .monospaced)
                                       : .system(size: 10.5, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(isMatrix ? Theme.Matrix.greenDim : .secondary)
                    Spacer()
                    if both {
                        if isMatrix {
                            HStack(spacing: 6) {
                                ForEach(ScatterMode.allCases) { m in
                                    let active = mode == m
                                    Button {
                                        choice = m; hovered = nil
                                    } label: {
                                        Text(m.shortLabel)
                                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                            .foregroundStyle(active ? Color.black : Theme.Matrix.greenDim)
                                            .padding(.horizontal, 4).padding(.vertical, 1)
                                            .background(active ? (m == .cooling ? Theme.Matrix.greenHi : Theme.Matrix.amberHi) : Color.clear)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(m.rawValue)
                                    .accessibilityAddTraits(active ? .isSelected : [])
                                }
                            }
                        } else {
                            Picker("", selection: Binding(get: { mode }, set: { choice = $0; hovered = nil })) {
                                ForEach(ScatterMode.allCases) { Text($0.rawValue).tag($0) }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .controlSize(.mini)
                            .frame(width: 128)
                        }
                    }
                }
                if pts.count >= 5 {
                    chart(pts, mode: mode)
                } else {
                    Text(isMatrix
                         ? "INSUFFICIENT \(mode == .cooling ? "COOLING" : "HEATING") SAMPLES"
                         : "Not enough \(mode == .cooling ? "cooling" : "heating") days yet to compare with the weather.")
                        .font(isMatrix ? .system(size: 10, design: .monospaced) : .system(size: 10.5))
                        .foregroundStyle(isMatrix ? AnyShapeStyle(Theme.Matrix.greenDim) : AnyShapeStyle(.tertiary))
                }
            }
            .padding(.top, isMatrix ? 4 : 0)
        }
    }

    @ViewBuilder
    private func chart(_ pts: [ScatterPoint], mode: ScatterMode) -> some View {
        let isMatrix = theme.isMatrix
        let color: Color = isMatrix
            ? (mode == .cooling ? Theme.Matrix.greenHi : Theme.Matrix.amberHi)
            : (mode == .cooling ? Theme.cool : Theme.heat)
        let fitColor: Color = isMatrix ? Theme.Matrix.greenMid : Color.primary.opacity(0.6)
        let crossColor: Color = isMatrix ? Theme.Matrix.greenDim : Color.primary.opacity(0.3)
        let gridColor: Color = isMatrix ? Theme.Matrix.greenFaint : Color.primary.opacity(0.06)
        let fit = linearFit(pts.map { ($0.x, $0.y) })
        let xs = pts.map(\.x)
        let pick = hovered.flatMap { key in pts.first { $0.id == key } }

        Chart {
            ForEach(pts) { p in
                PointMark(x: .value("Outdoor", p.x), y: .value("Hours", p.y))
                    .foregroundStyle(color.opacity(pick == nil || pick?.id == p.id ? 0.85 : 0.35))
                    .symbolSize(28)
            }
            if let fit, let x0 = xs.min(), let x1 = xs.max() {
                LineMark(x: .value("Outdoor", x0), y: .value("Hours", max(0, fit.a + fit.b * x0)), series: .value("s", "fit"))
                    .foregroundStyle(fitColor)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                LineMark(x: .value("Outdoor", x1), y: .value("Hours", max(0, fit.a + fit.b * x1)), series: .value("s", "fit"))
                    .foregroundStyle(fitColor)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            }
            if let pick {
                RuleMark(x: .value("Outdoor", pick.x))
                    .foregroundStyle(crossColor)
                    .lineStyle(StrokeStyle(lineWidth: 1))
                RuleMark(y: .value("Hours", pick.y))
                    .foregroundStyle(crossColor)
                    .lineStyle(StrokeStyle(lineWidth: 1))
                PointMark(x: .value("Outdoor", pick.x), y: .value("Hours", pick.y))
                    .foregroundStyle(color)
                    .symbolSize(70)
            }
        }
        .chartXScale(domain: .automatic(includesZero: false))
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { v in
                AxisGridLine(stroke: isMatrix ? StrokeStyle(lineWidth: 0.75, dash: [1, 4]) : StrokeStyle(lineWidth: 0.5))
                    .foregroundStyle(gridColor)
                AxisValueLabel {
                    if let d = v.as(Double.self) {
                        Text("\(Int(d))°")
                            .font(isMatrix ? .system(size: 8.5, design: .monospaced) : .system(size: 9.5))
                            .foregroundStyle(isMatrix ? Theme.Matrix.greenDim : .secondary)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { v in
                AxisGridLine(stroke: isMatrix ? StrokeStyle(lineWidth: 0.75, dash: [1, 4]) : StrokeStyle(lineWidth: 0.5))
                    .foregroundStyle(gridColor)
                AxisValueLabel {
                    if let h = v.as(Double.self) {
                        Text("\(Int(h))h")
                            .font(isMatrix ? .system(size: 8.5, design: .monospaced) : .system(size: 9.5))
                            .foregroundStyle(isMatrix ? Theme.Matrix.greenDim : .secondary)
                    }
                }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onContinuousHover { phase in
                        var key: String?
                        if case .active(let loc) = phase, let anchor = proxy.plotFrame {
                            let plot = geo[anchor]
                            let here = CGPoint(x: loc.x - plot.minX, y: loc.y - plot.minY)
                            var best = CGFloat.infinity
                            for p in pts {
                                guard let at = proxy.position(for: (p.x, p.y)) else { continue }
                                let d = hypot(at.x - here.x, at.y - here.y)
                                if d < best { best = d; key = p.id }
                            }
                            if best > 40 { key = nil }
                        }
                        if key != hovered { hovered = key }
                    }
            }
        }
        .frame(height: 110)

        // Fixed-height line: the trend sentence, or the hovered day's numbers.
        Group {
            if let pick {
                HStack(spacing: 10) {
                    Text(pick.day.date, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                        .fontWeight(.semibold)
                        .foregroundStyle(isMatrix ? Theme.Matrix.greenHi : .primary)
                    Text(isMatrix ? "EXT \(store.tempString(pick.day.avgOutdoor))" : "avg \(store.tempString(pick.day.avgOutdoor)) out")
                        .foregroundStyle(isMatrix ? Theme.Matrix.amberHi : Theme.outdoor)
                    if isMatrix {
                        Text(Dur.short(Int(pick.y * 3600))).foregroundStyle(color)
                    } else {
                        Label(Dur.short(Int(pick.y * 3600)), systemImage: mode == .cooling ? "snowflake" : "flame.fill")
                            .foregroundStyle(color)
                    }
                }
                .labelStyle(TightLabel())
                .monospacedDigit()
            } else if let fit {
                let minutes = Int(abs(fit.b * 60).rounded())
                Text(isMatrix
                     ? "+\(minutes)M/DAY PER \(store.useCelsius ? "1°C" : "1°F") \(mode == .cooling ? "HOTTER" : "COLDER")"
                     : "Each \(store.useCelsius ? "1°C" : "1°F") \(mode == .cooling ? "hotter" : "colder") outside adds about \(minutes) min of \(mode == .cooling ? "cooling" : "heating") a day.")
                    .foregroundStyle(isMatrix ? Theme.Matrix.amberMid : .secondary)
            }
        }
        .font(isMatrix ? .system(size: 10, design: .monospaced) : .system(size: 10.5))
        .lineLimit(1)
        .frame(maxWidth: .infinity, minHeight: 14, maxHeight: 14, alignment: .leading)
    }

    private func points(_ days: [DaySummary], _ seconds: (DaySummary) -> Int) -> [ScatterPoint] {
        days.compactMap { d in
            guard let x = store.temp(d.avgOutdoor) else { return nil }
            let secs = seconds(d)
            return secs > 0 ? ScatterPoint(day: d, x: x, y: Dur.hours(secs)) : nil
        }
    }

    private func linearFit(_ p: [(Double, Double)]) -> (a: Double, b: Double)? {
        let n = Double(p.count)
        let sx = p.reduce(0) { $0 + $1.0 }, sy = p.reduce(0) { $0 + $1.1 }
        let sxx = p.reduce(0) { $0 + $1.0 * $1.0 }, sxy = p.reduce(0) { $0 + $1.0 * $1.1 }
        let d = n * sxx - sx * sx
        guard abs(d) > 0.0001 else { return nil }
        let b = (n * sxy - sx * sy) / d
        return (a: (sy - b * sx) / n, b: b)
    }
}
