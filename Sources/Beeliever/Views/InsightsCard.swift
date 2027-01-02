import SwiftUI

struct InsightsCard: View {
    @Environment(Store.self) private var store
    @Environment(Preferences.self) private var prefs
    @Environment(\.appTheme) private var theme

    var body: some View {
        let s = store.stats
        let t = store.snapshot.thermostat

        if theme.isMatrix {
            matrixBody(s: s, t: t)
        } else {
            ecobeeBody(s: s, t: t)
        }
    }

    private func matrixBody(s: Stats, t: Thermostat?) -> some View {
        Card(matrixTitle: "SYSTEM_INSIGHTS") {
            Text("30D WINDOW")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(Theme.Matrix.greenDim)
        } content: {
            VStack(spacing: 7) {
                matrixRow(
                    "CYCLES_TODAY",
                    s.cyclesToday.isEmpty ? "NONE"
                        : "\(s.cyclesToday.count)" + (s.averageCycleToday.map { " · AVG \(Dur.short($0))" } ?? ""),
                    valueColor: Theme.Matrix.greenHi,
                    accessibleTitle: "Cycles today"
                )

                if let longest = s.longestCycleToday {
                    matrixRow(
                        "LONGEST_CYCLE",
                        "\(Dur.short(longest.duration)) @ \(longest.start.formatted(.dateTime.hour().minute()))",
                        valueColor: Theme.Matrix.greenMid,
                        accessibleTitle: "Longest cycle"
                    )
                }

                matrixRow(
                    "EST_COST",
                    String(format: "$%.2f · $%.0fw · $%.0fm", s.costToday, s.costWeek, s.costMonth),
                    valueColor: Theme.Matrix.amberHi,
                    accessibleTitle: "Estimated cost"
                )

                if let busiest = s.busiestDay, busiest.cool + busiest.heat + busiest.aux > 0 {
                    matrixRow(
                        "BUSIEST_30D",
                        "\(busiest.date.formatted(.dateTime.month(.abbreviated).day()).uppercased()) · \(Dur.short(busiest.cool + busiest.heat + busiest.aux))",
                        valueColor: Theme.Matrix.amberHi,
                        accessibleTitle: "Busiest day in 30 days"
                    )
                }

                if let slope = s.coolingSeason ? s.coolingSlope : s.heatingSlope {
                    let perDegree = store.useCelsius ? slope * 9 / 5 : slope
                    matrixRow(
                        "SENSITIVITY",
                        "+\(Int(abs(perDegree).rounded()))m/d per \(store.useCelsius ? "°C" : "°F")",
                        valueColor: Theme.Matrix.amberHi,
                        accessibleTitle: "Weather sensitivity"
                    )
                }

                ForEach(t?.filters ?? []) { filter in
                    if let used = filter.used {
                        MatrixFilterRow(filter: filter, used: used)
                    }
                }

                if let last = s.lastSampleDate {
                    matrixRow(
                        "LAST_SAMPLE",
                        last.addingTimeInterval(300).formatted(.dateTime.hour().minute()),
                        valueColor: Theme.Matrix.greenMid,
                        accessibleTitle: "History through"
                    )
                }
            }
        }
    }

    private func matrixRow(_ key: String, _ value: String, valueColor: Color, accessibleTitle: String) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 6) {
            Text(key)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(Theme.Matrix.greenDim)
                .fixedSize()
            MatrixDotLeader()
            Text(value)
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced).monospacedDigit())
                .foregroundStyle(valueColor)
                .lineLimit(1)
                .fixedSize()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(accessibleTitle): \(value)")
    }

    private func ecobeeBody(s: Stats, t: Thermostat?) -> some View {
        Card("Insights") {
            VStack(spacing: 9) {
                row("arrow.triangle.2.circlepath", Theme.cool, "Cycles today",
                    s.cyclesToday.isEmpty ? "None yet"
                        : "\(s.cyclesToday.count)" + (s.averageCycleToday.map { " · avg \(Dur.short($0))" } ?? ""))

                if let longest = s.longestCycleToday {
                    row("timer", Theme.fan, "Longest cycle",
                        "\(Dur.short(longest.duration)) at \(longest.start.formatted(.dateTime.hour().minute()))")
                }

                row("dollarsign.circle.fill", .green, "Estimated cost",
                    String(format: "$%.2f today · $%.0f wk · $%.0f mo", s.costToday, s.costWeek, s.costMonth))

                if let busiest = s.busiestDay, busiest.cool + busiest.heat + busiest.aux > 0 {
                    row("trophy.fill", Theme.outdoor, "Busiest day (30d)",
                        "\(busiest.date.formatted(.dateTime.month(.abbreviated).day())) · \(Dur.short(busiest.cool + busiest.heat + busiest.aux))")
                }

                if let slope = s.coolingSeason ? s.coolingSlope : s.heatingSlope {
                    let perDegree = store.useCelsius ? slope * 9 / 5 : slope
                    row("thermometer.sun.fill", Theme.heat, "Weather sensitivity",
                        "+\(Int(abs(perDegree).rounded())) min/day per \(store.useCelsius ? "°C" : "°F") \(s.coolingSeason ? "hotter" : "colder")")
                }

                ForEach(t?.filters ?? []) { filter in
                    if let used = filter.used {
                        FilterRow(filter: filter, used: used)
                    }
                }

                if let last = s.lastSampleDate {
                    row("clock.arrow.circlepath", .secondary, "History through",
                        last.addingTimeInterval(300).formatted(.dateTime.hour().minute()))
                }
            }
        }
    }

    private func row(_ symbol: String, _ color: Color, _ title: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 18)
            Text(title).font(.system(size: 11.5)).foregroundStyle(.secondary)
            Spacer(minLength: 6)
            Text(value)
                .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(value)")
    }
}

private struct MatrixFilterRow: View {
    var filter: FilterInfo
    var used: Double

    var body: some View {
        let clamped = max(0, used)
        let warn = clamped > 0.7
        let activeColor = warn ? Theme.Matrix.amberHi : Theme.Matrix.greenHi
        let inactiveColor = warn ? Theme.Matrix.amberFaint : Theme.Matrix.greenFaint
        let key = filter.key == "furnace" ? "FILTER_LIFE" : Theme.Matrix.formatNodeName(filter.name)
        let pct = Int((clamped * 100).rounded())

        HStack(alignment: .center, spacing: 6) {
            Text(key)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(Theme.Matrix.greenDim)
                .fixedSize()
            MatrixDotLeader()
            MatrixBlockBar(
                fraction: clamped,
                segments: 12,
                activeColor: activeColor,
                inactiveColor: inactiveColor,
                height: 8,
                spacing: 1.5,
                glow: false
            )
            .frame(width: 66)
            Text("\(pct)%")
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced).monospacedDigit())
                .foregroundStyle(activeColor)
                .fixedSize()
        }
        .help(filter.lastChanged.map { "Last changed \($0)" } ?? "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(filter.name): \(pct) percent used")
    }
}

private struct FilterRow: View {
    var filter: FilterInfo
    var used: Double

    var body: some View {
        let clamped = max(0, used)
        let color: Color = clamped > 0.9 ? Theme.aux : clamped > 0.7 ? Theme.outdoor : Theme.fan
        let pct = Int((clamped * 100).rounded())
        HStack(spacing: 8) {
            Image(systemName: "aqi.medium")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 18)
            Text(filter.name).font(.system(size: 11.5)).foregroundStyle(.secondary)
            Spacer(minLength: 6)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.08))
                    Capsule().fill(color).frame(width: g.size.width * min(clamped, 1))
                }
            }
            .frame(width: 70, height: 6)
            Text("\(pct)% used")
                .font(.system(size: 11.5, weight: .medium).monospacedDigit())
        }
        .help(filter.lastChanged.map { "Last changed \($0)" } ?? "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(filter.name): \(pct) percent used")
    }
}
