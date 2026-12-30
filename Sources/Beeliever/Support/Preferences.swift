import Foundation
import Observation
import ServiceManagement

enum AppTheme: String, CaseIterable, Identifiable {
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

enum TempUnitPref: String, CaseIterable, Identifiable {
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

enum MenuBarStyle: String, CaseIterable, Identifiable {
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

enum HeatSourcePref: String, CaseIterable, Identifiable {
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
@Observable
final class Preferences {
    /// nil keeps everything in memory, so tests never touch real settings or the keychain.
    private let d: UserDefaults?

    var apiKey: String { didSet { if d != nil { Keychain.write(apiKey.trimmingCharacters(in: .whitespacesAndNewlines)) } } }
    var baseURL: String { didSet { d?.set(baseURL, forKey: "baseURL") } }
    var refreshMinutes: Int { didSet { d?.set(refreshMinutes, forKey: "refreshMinutes") } }
    var unit: TempUnitPref { didSet { d?.set(unit.rawValue, forKey: "unit") } }
    var theme: AppTheme { didSet { d?.set(theme.rawValue, forKey: "theme") } }
    var menuBarStyle: MenuBarStyle { didSet { d?.set(menuBarStyle.rawValue, forKey: "menuBarStyle") } }
    var showRuntimeInMenuBar: Bool { didSet { d?.set(showRuntimeInMenuBar, forKey: "showRuntimeInMenuBar") } }
    var showOutdoorInMenuBar: Bool { didSet { d?.set(showOutdoorInMenuBar, forKey: "showOutdoorInMenuBar") } }
    var selectedThermostatId: Int { didSet { d?.set(selectedThermostatId, forKey: "selectedThermostatId") } }
    var coolingKW: Double { didSet { d?.set(coolingKW, forKey: "coolingKW") } }
    var heatingKW: Double { didSet { d?.set(heatingKW, forKey: "heatingKW") } }
    var pricePerKWh: Double { didSet { d?.set(pricePerKWh, forKey: "pricePerKWh") } }
    var heatSource: HeatSourcePref { didSet { d?.set(heatSource.rawValue, forKey: "heatSource") } }
    var furnaceBTU: Double { didSet { d?.set(furnaceBTU, forKey: "furnaceBTU") } }
    var gasPricePerCCF: Double { didSet { d?.set(gasPricePerCCF, forKey: "gasPricePerCCF") } }
    var blowerKW: Double { didSet { d?.set(blowerKW, forKey: "blowerKW") } }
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
        refreshMinutes = d?.object(forKey: "refreshMinutes") as? Int ?? 5
        unit = TempUnitPref(rawValue: d?.string(forKey: "unit") ?? "") ?? .auto
        theme = AppTheme(rawValue: d?.string(forKey: "theme") ?? "") ?? .ecobee
        menuBarStyle = MenuBarStyle(rawValue: d?.string(forKey: "menuBarStyle") ?? "") ?? .pill
        showRuntimeInMenuBar = d?.object(forKey: "showRuntimeInMenuBar") as? Bool ?? false
        showOutdoorInMenuBar = d?.object(forKey: "showOutdoorInMenuBar") as? Bool ?? false
        selectedThermostatId = d?.integer(forKey: "selectedThermostatId") ?? 0
        coolingKW = d?.object(forKey: "coolingKW") as? Double ?? 3.5
        heatingKW = d?.object(forKey: "heatingKW") as? Double ?? 3.5
        pricePerKWh = d?.object(forKey: "pricePerKWh") as? Double ?? 0.15
        heatSource = HeatSourcePref(rawValue: d?.string(forKey: "heatSource") ?? "") ?? .auto
        furnaceBTU = d?.object(forKey: "furnaceBTU") as? Double ?? 60000
        gasPricePerCCF = d?.object(forKey: "gasPricePerCCF") as? Double ?? 1.30
        blowerKW = d?.object(forKey: "blowerKW") as? Double ?? 0.5
        demoMode = d?.object(forKey: "demoMode") as? Bool ?? false
        let savedW = d?.object(forKey: "popoverWidth") as? Double ?? Self.defaultPopoverWidth
        let savedH = d?.object(forKey: "popoverHeight") as? Double ?? Self.defaultPopoverHeight
        popoverWidth = min(max(savedW, Self.minPopoverWidth), Self.maxPopoverWidth)
        popoverHeight = min(max(savedH, Self.minPopoverHeight), Self.maxPopoverHeight)
    }

    var resolvedBaseURL: URL {
        URL(string: baseURL.trimmingCharacters(in: .whitespaces)) ?? URL(string: Self.defaultBaseURL)!
    }

    /// 1 ccf of natural gas ≈ 1.037 therms ≈ 103,700 BTU.
    static let btuPerCCF = 103_700.0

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
        gas ? furnaceBTU / Self.btuPerCCF * gasPricePerCCF + blowerKW * pricePerKWh
            : heatingKW * pricePerKWh
    }

    var hasKey: Bool { !apiKey.trimmingCharacters(in: .whitespaces).isEmpty }

    // MARK: Launch at login (works once the app is in an .app bundle)

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() }
                else { try SMAppService.mainApp.unregister() }
            } catch {
                NSLog("Beeliever: launch at login change failed: \(error)")
            }
        }
    }
}
