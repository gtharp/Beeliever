import SwiftUI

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

    static func color(for activity: HVACActivity) -> Color {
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

/// The rounded "glass" card every section sits in.
struct Card<Content: View>: View {
    var title: String?
    var trailing: AnyView?
    @ViewBuilder var content: Content

    init(_ title: String? = nil, trailing: AnyView? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.trailing = trailing
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if title != nil || trailing != nil {
                HStack(alignment: .firstTextBaseline) {
                    if let title {
                        Text(title.uppercased())
                            .font(.system(size: 10.5, weight: .semibold))
                            .tracking(0.8)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    trailing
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
    var fraction: Double
    /// For runtime, up is "worse", so color it warm.
    var upIsBad = true

    var body: some View {
        let up = fraction >= 0
        let color: Color = (up == upIsBad) ? Theme.heat : Theme.fan
        HStack(spacing: 2) {
            Image(systemName: up ? "arrow.up.right" : "arrow.down.right")
            Text("\(Int((abs(fraction) * 100).rounded()))%")
        }
        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
        .foregroundStyle(color)
        .padding(.horizontal, 6).padding(.vertical, 2)
        .background(Capsule().fill(color.opacity(0.14)))
    }
}
