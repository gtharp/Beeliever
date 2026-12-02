import SwiftUI

struct InsightsCard: View {
    @Environment(Store.self) private var store
    @Environment(Preferences.self) private var prefs

    var body: some View {
        let s = store.stats
        let t = store.snapshot.thermostat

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
    }
}

private struct FilterRow: View {
    var filter: FilterInfo
    var used: Double

    var body: some View {
        let color: Color = used > 0.9 ? Theme.aux : used > 0.7 ? Theme.outdoor : Theme.fan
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
                    Capsule().fill(color).frame(width: g.size.width * min(used, 1))
                }
            }
            .frame(width: 70, height: 6)
            Text("\(Int((used * 100).rounded()))% used")
                .font(.system(size: 11.5, weight: .medium).monospacedDigit())
        }
        .help(filter.lastChanged.map { "Last changed \($0)" } ?? "")
    }
}
