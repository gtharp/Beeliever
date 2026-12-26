import SwiftUI
import AppKit

struct SettingsView: View {
    @Environment(Store.self) private var store
    @Environment(Preferences.self) private var prefs
    @State private var tab: Int

    init(tab: Int = 0) { _tab = State(initialValue: tab) }

    var body: some View {
        TabView(selection: $tab) {
            ConnectionSettings().tabItem { Label("Connection", systemImage: "link") }.tag(0)
            DisplaySettings().tabItem { Label("Display", systemImage: "menubar.rectangle") }.tag(1)
            CostSettings().tabItem { Label("Energy cost", systemImage: "dollarsign.circle") }.tag(2)
            UpdateSettings().tabItem { Label("Updates", systemImage: "arrow.down.circle") }.tag(3)
        }
        // Resizable; ideal size shows every tab without scrolling.
        .frame(minWidth: 460, idealWidth: 540, maxWidth: .infinity,
               minHeight: 360, idealHeight: 560, maxHeight: .infinity)
    }
}

private struct ConnectionSettings: View {
    @Environment(Store.self) private var store
    @Environment(Preferences.self) private var prefs
    @State private var key = ""
    @State private var status: String?
    @State private var testing = false
    @State private var launchAtLogin = false

    var body: some View {
        @Bindable var prefs = prefs
        Form {
            Section {
                LabeledContent("API key") {
                    SecureField("API key", text: $key)
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: 300)
                }
                .onAppear { key = prefs.apiKey; launchAtLogin = prefs.launchAtLogin }
                HStack {
                    Button(testing ? "Testing…" : "Save & test") { Task { await saveAndTest() } }
                        .disabled(testing)
                    if let status { Text(status).font(.callout).foregroundStyle(.secondary).lineLimit(2) }
                }
                Text("Create a key at app.beestat.io → Settings → API Key. It's stored in your keychain.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                LabeledContent("Server") {
                    TextField("Server", text: $prefs.baseURL)
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: 300)
                }
                Text("Leave as \(Preferences.defaultBaseURL) unless you self-host beestat.")
                    .font(.caption).foregroundStyle(.secondary)
                Picker("Refresh every", selection: $prefs.refreshMinutes) {
                    Text("2 minutes").tag(2)
                    Text("5 minutes").tag(5)
                    Text("10 minutes").tag(10)
                    Text("15 minutes").tag(15)
                }
                .onChange(of: prefs.refreshMinutes) { store.reschedule() }
                Toggle("Demo mode (made-up data)", isOn: $prefs.demoMode)
                    .onChange(of: prefs.demoMode) { Task { await store.refresh() } }
                Toggle("Open at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, v in prefs.launchAtLogin = v }
            }
        }
        .formStyle(.grouped)
    }

    private func saveAndTest() async {
        testing = true
        defer { testing = false }
        prefs.apiKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if prefs.demoMode { prefs.demoMode = false }
        status = nil
        await store.refresh()
        if let error = store.lastError {
            status = "⚠️ " + error
        } else if let t = store.snapshot.thermostat {
            status = "✅ Connected to \(t.name)"
        }
    }
}

private struct DisplaySettings: View {
    @Environment(Store.self) private var store
    @Environment(Preferences.self) private var prefs

    var body: some View {
        @Bindable var prefs = prefs
        Form {
            Picker("Theme", selection: $prefs.theme) {
                ForEach(AppTheme.allCases) { Text($0.label).tag($0) }
            }
            Picker("Temperature", selection: $prefs.unit) {
                ForEach(TempUnitPref.allCases) { Text($0.label).tag($0) }
            }
            Picker("Menu bar style", selection: $prefs.menuBarStyle) {
                ForEach(MenuBarStyle.allCases) { Text($0.label).tag($0) }
            }
            Toggle("Show today's runtime in the menu bar", isOn: $prefs.showRuntimeInMenuBar)
            Toggle("Show outdoor temperature in the menu bar", isOn: $prefs.showOutdoorInMenuBar)
        }
        .formStyle(.grouped)
    }
}

private struct UpdateSettings: View {
    @Environment(UpdateChecker.self) private var updates

    var body: some View {
        @Bindable var updates = updates
        Form {
            Section {
                LabeledContent("Installed version", value: updates.currentVersion ?? "Development build")
                HStack {
                    Button(updates.status == .checking ? "Checking…" : "Check for updates") {
                        Task { await updates.check() }
                    }
                    .disabled(updates.status == .checking)
                    if let message { Text(message).font(.callout).foregroundStyle(.secondary) }
                }
                if let version = updates.available {
                    LabeledContent("Version \(version) is available") {
                        Button("Download from GitHub") { NSWorkspace.shared.open(UpdateChecker.releasesPage) }
                    }
                }
                Toggle("Check once a week", isOn: $updates.automatic)
            } footer: {
                Text("To update, quit Beeliever, then drag the new version into Applications and click Replace. Your API key and settings are kept.")
                    .font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
    }

    private var message: String? {
        switch updates.status {
        case .failed: return "Couldn't reach GitHub. Try again later."
        case .upToDate where updates.available == nil: return "You're up to date."
        default: return nil
        }
    }
}

private struct CostSettings: View {
    @Environment(Store.self) private var store
    @Environment(Preferences.self) private var prefs

    var body: some View {
        @Bindable var prefs = prefs
        let gas = prefs.usesGasHeat(thermostat: store.snapshot.thermostat)
        Form {
            Section {
                NumberField(title: "Price per kWh", prefix: "$", unit: "per kWh", value: $prefs.pricePerKWh, decimals: 3)
                NumberField(title: "AC power draw", unit: "kW", value: $prefs.coolingKW, decimals: 1)
            } header: {
                Text("Electricity")
            } footer: {
                Text("Add up the per‑kWh lines on your bill (energy, fuel, regulatory). A typical 3‑ton central AC draws about 3–3.5 kW.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Picker("Heat source", selection: $prefs.heatSource) {
                    ForEach(HeatSourcePref.allCases) { Text($0.label).tag($0) }
                }
                if prefs.heatSource == .auto {
                    LabeledContent("Detected") {
                        Text(gas ? "Gas furnace" : "Heat pump / electric").foregroundStyle(.secondary)
                    }
                }
                if gas {
                    NumberField(title: "Furnace size (input)", unit: "BTU/h", value: $prefs.furnaceBTU, decimals: 0, width: 90)
                    NumberField(title: "Gas price", prefix: "$", unit: "per ccf", value: $prefs.gasPricePerCCF, decimals: 3)
                    NumberField(title: "Blower power draw", unit: "kW", value: $prefs.blowerKW, decimals: 2)
                } else {
                    NumberField(title: "Heat power draw", unit: "kW", value: $prefs.heatingKW, decimals: 1)
                }
                LabeledContent("Heating costs about") {
                    Text(String(format: "$%.2f per hour", prefs.heatingCostPerHour(gas: gas)))
                        .monospacedDigit().fontWeight(.medium)
                }
            } header: {
                Text("Heating")
            } footer: {
                Text(gas
                     ? "Furnace size is the BTU input on the furnace label. For gas price, add the per‑ccf lines on your bill (energy + fuel adjustment)."
                     : "Electric heat strips typically draw 10–15 kW. A heat pump draws about 3–4 kW.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onChange(of: prefs.pricePerKWh) { store.recomputeStats() }
        .onChange(of: prefs.coolingKW) { store.recomputeStats() }
        .onChange(of: prefs.heatingKW) { store.recomputeStats() }
        .onChange(of: prefs.heatSource) { store.recomputeStats() }
        .onChange(of: prefs.furnaceBTU) { store.recomputeStats() }
        .onChange(of: prefs.gasPricePerCCF) { store.recomputeStats() }
        .onChange(of: prefs.blowerKW) { store.recomputeStats() }
    }
}

/// A clearly editable number: label on the left, bordered field plus unit on the right.
private struct NumberField: View {
    var title: String
    var prefix: String? = nil
    var unit: String
    @Binding var value: Double
    var decimals: Int
    var width: CGFloat = 70

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                if let prefix { Text(prefix).foregroundStyle(.secondary) }
                TextField(title, value: $value,
                          format: .number.precision(.fractionLength(decimals)).grouping(decimals == 0 ? .automatic : .never))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(width: width)
                Text(unit).foregroundStyle(.secondary).frame(minWidth: 48, alignment: .leading)
            }
        }
    }
}
