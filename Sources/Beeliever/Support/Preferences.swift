import Foundation
import Observation
import OSLog
import ServiceManagement

enum AppTheme: String, CaseIterable, Identifiable, Sendable {
    case ecobee, matrix
    var id: String { rawValue }
    var label: String {
        switch self {
        case .ecobee: return "Ecobee (Default)"
        case .matrix: return "Matrix // Raw"
        }
    }
    var isMatrix: Bool { self == .matrix }
}

enum EfficiencyMode: String, CaseIterable, Identifiable, Sendable {
    case full, eco
    var id: String { rawValue }
    var label: String {
        switch self {
        case .full: return "Full (Default)"
        case .eco: return "Light (Eco)"
        }
    }
    var matrixLabel: String {
        switch self {
        case .full: return "FULL"
        case .eco: return "ECO"
        }
    }
    var isEco: Bool { self == .eco }
}

enum TempUnitPref: String, CaseIterable, Identifiable, Sendable {
    case auto, fahrenheit, celsius
    var id: String { rawValue }
    var label: String {
        switch self {
        case .auto: return "Match thermostat"
        case .fahrenheit: return "°F"
        case .celsius: return "°C"
        }
    }
}

enum MenuBarStyle: String, CaseIterable, Identifiable, Sendable {
    case pill, minimal
    var id: String { rawValue }
    var label: String { label(for: .ecobee) }
    func label(for theme: AppTheme) -> String {
        switch (theme, self) {
        case (.matrix, .pill): return "Green / amber (transparent)"
        case (.ecobee, .pill): return "Colored pill when running"
        case (_, .minimal): return "Monochrome"
        }
    }
}

enum HeatSourcePref: String, CaseIterable, Identifiable, Sendable {
    case auto, gas, electric
    var id: String { rawValue }
    var label: String {
        switch self {
        case .auto: return "Detect from thermostat"
        case .gas: return "Gas furnace"
        case .electric: return "Electric / heat pump"
        }
    }
}

/// User settings, persisted in UserDefaults (API key lives in the keychain).
@MainActor
@Observable
final class Preferences {
    private static let log = Logger(subsystem: "com.beeliever.mac", category: "preferences")

    /// nil keeps everything in memory, so tests never touch real settings or the keychain.
    private let d: UserDefaults?

    var apiKey: String {
        didSet {
            let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            if d != nil && trimmed != oldValue.trimmingCharacters(in: .whitespacesAndNewlines) {
                Keychain.write(trimmed)
            }
        }
    }
    var baseURL: String { didSet { d?.set(baseURL, forKey: "baseURL") } }
    var refreshMinutes: Int { didSet { d?.set(refreshMinutes, forKey: "refreshMinutes") } }
    var efficiencyMode: EfficiencyMode { didSet { d?.set(efficiencyMode.rawValue, forKey: "efficiencyMode") } }
    var unit: TempUnitPref { didSet { d?.set(unit.rawValue, forKey: "unit") } }
    var theme: AppTheme { didSet { d?.set(theme.rawValue, forKey: "theme") } }
    var menuBarStyle: MenuBarStyle { didSet { d?.set(menuBarStyle.rawValue, forKey: "menuBarStyle") } }
    var showRuntimeInMenuBar: Bool { didSet { d?.set(showRuntimeInMenuBar, forKey: "showRuntimeInMenuBar") } }
    var showOutdoorInMenuBar: Bool { didSet { d?.set(showOutdoorInMenuBar, forKey: "showOutdoorInMenuBar") } }
    var selectedThermostatId: Int { didSet { d?.set(selectedThermostatId, forKey: "selectedThermostatId") } }
    var coolingKW: Double { didSet { d?.set(max(0, coolingKW), forKey: "coolingKW") } }
    var heatingKW: Double { didSet { d?.set(max(0, heatingKW), forKey: "heatingKW") } }
    var pricePerKWh: Double { didSet { d?.set(max(0, pricePerKWh), forKey: "pricePerKWh") } }
    var heatSource: HeatSourcePref { didSet { d?.set(heatSource.rawValue, forKey: "heatSource") } }
    var furnaceBTU: Double { didSet { d?.set(max(0, furnaceBTU), forKey: "furnaceBTU") } }
    var gasPricePerCCF: Double { didSet { d?.set(max(0, gasPricePerCCF), forKey: "gasPricePerCCF") } }
    var blowerKW: Double { didSet { d?.set(max(0, blowerKW), forKey: "blowerKW") } }
    var demoMode: Bool { didSet { d?.set(demoMode, forKey: "demoMode") } }
    var popoverWidth: Double { didSet { d?.set(popoverWidth, forKey: "popoverWidth") } }
    var popoverHeight: Double { didSet { d?.set(popoverHeight, forKey: "popoverHeight") } }

    static let defaultPopoverWidth = 400.0
    static let defaultPopoverHeight = 640.0
    static let minPopoverWidth = 340.0
    static let maxPopoverWidth = 760.0
    static let minPopoverHeight = 420.0
    static let maxPopoverHeight = 1000.0

    static let defaultBaseURL = "https://app.beestat.io/api/"

    init(persistent: Bool = true) {
        let d: UserDefaults? = persistent ? .standard : nil
        self.d = d
        apiKey = persistent ? Keychain.read() : ""
        baseURL = d?.string(forKey: "baseURL") ?? Self.defaultBaseURL
        refreshMinutes = max(1, d?.object(forKey: "refreshMinutes") as? Int ?? 5)
        efficiencyMode = EfficiencyMode(rawValue: d?.string(forKey: "efficiencyMode") ?? "") ?? .full
        unit = TempUnitPref(rawValue: d?.string(forKey: "unit") ?? "") ?? .auto
        theme = AppTheme(rawValue: d?.string(forKey: "theme") ?? "") ?? .ecobee
        menuBarStyle = MenuBarStyle(rawValue: d?.string(forKey: "menuBarStyle") ?? "") ?? .pill
        showRuntimeInMenuBar = d?.object(forKey: "showRuntimeInMenuBar") as? Bool ?? false
        showOutdoorInMenuBar = d?.object(forKey: "showOutdoorInMenuBar") as? Bool ?? false
        selectedThermostatId = d?.integer(forKey: "selectedThermostatId") ?? 0
        coolingKW = max(0, d?.object(forKey: "coolingKW") as? Double ?? 3.5)
        heatingKW = max(0, d?.object(forKey: "heatingKW") as? Double ?? 3.5)
        pricePerKWh = max(0, d?.object(forKey: "pricePerKWh") as? Double ?? 0.15)
        heatSource = HeatSourcePref(rawValue: d?.string(forKey: "heatSource") ?? "") ?? .auto
        furnaceBTU = max(0, d?.object(forKey: "furnaceBTU") as? Double ?? 60000)
        gasPricePerCCF = max(0, d?.object(forKey: "gasPricePerCCF") as? Double ?? 1.30)
        blowerKW = max(0, d?.object(forKey: "blowerKW") as? Double ?? 0.5)
        demoMode = d?.object(forKey: "demoMode") as? Bool ?? false
        let savedW = d?.object(forKey: "popoverWidth") as? Double ?? Self.defaultPopoverWidth
        let savedH = d?.object(forKey: "popoverHeight") as? Double ?? Self.defaultPopoverHeight
        popoverWidth = min(max(savedW, Self.minPopoverWidth), Self.maxPopoverWidth)
        popoverHeight = min(max(savedH, Self.minPopoverHeight), Self.maxPopoverHeight)
    }

    var resolvedBaseURL: URL {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: trimmed),
           let scheme = url.scheme?.lowercased(),
           (scheme == "https" || scheme == "http"),
           url.host?.isEmpty == false {
            return url
        }
        return URL(string: Self.defaultBaseURL)!
    }

    var isBaseURLValid: Bool {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              (scheme == "https" || scheme == "http"),
              url.host?.isEmpty == false else { return false }
        return true
    }

    /// 1 ccf of natural gas ≈ 1.037 therms ≈ 103,700 BTU.
    nonisolated static let btuPerCCF = 103_700.0

    /// Is heat gas-fired? `.auto` trusts the thermostat: no heat pump means a furnace.
    func usesGasHeat(thermostat: Thermostat?) -> Bool {
        switch heatSource {
        case .gas: return true
        case .electric: return false
        case .auto: return !(thermostat?.hasHeatPump ?? false)
        }
    }

    /// Cost of one hour of heating.
    func heatingCostPerHour(gas: Bool) -> Double {
        let rate = gas
            ? max(0, furnaceBTU) / Self.btuPerCCF * max(0, gasPricePerCCF) + max(0, blowerKW) * max(0, pricePerKWh)
            : max(0, heatingKW) * max(0, pricePerKWh)
        return max(0, rate)
    }

    var hasKey: Bool { !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    // MARK: Launch at login (works once the app is in an .app bundle)

    var launchAtLogin: Bool {
        SMAppService.mainApp.status == .enabled
    }

    @discardableResult
    func setLaunchAtLogin(_ enabled: Bool) -> String? {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            return nil
        } catch {
            Self.log.error("Launch at login change failed: \(error.localizedDescription)")
            return error.localizedDescription
        }
    }
}
