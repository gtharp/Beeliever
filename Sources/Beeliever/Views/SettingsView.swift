import SwiftUI
import AppKit

struct SettingsView: View {
    @Environment(Store.self) private var store
    @Environment(Preferences.self) private var prefs
    @State private var tab: Int

    init(tab: Int = 0) { _tab = State(initialValue: tab) }

    var body: some View {
        let isMatrix = prefs.theme.isMatrix
        Group {
            if isMatrix {
                MatrixSettingsView(tab: $tab)
            } else {
                TabView(selection: $tab) {
                    ConnectionSettings().tabItem { Label("Connection", systemImage: "link") }.tag(0)
                    DisplaySettings().tabItem { Label("Display", systemImage: "menubar.rectangle") }.tag(1)
                    CostSettings().tabItem { Label("Energy cost", systemImage: "dollarsign.circle") }.tag(2)
                    UpdateSettings().tabItem { Label("Updates", systemImage: "arrow.down.circle") }.tag(3)
                }
            }
        }
        .background(MatrixWindowChrome(isMatrix: isMatrix, isPopover: false))
        .environment(\.efficiencyMode, prefs.efficiencyMode)
        .preferredColorScheme(isMatrix ? .dark : nil)
        // Resizable; ideal size shows every tab without scrolling.
        .frame(minWidth: 460, idealWidth: 540, maxWidth: .infinity,
               minHeight: 360, idealHeight: 560, maxHeight: .infinity)
    }
}

// MARK: - Matrix // Raw Settings

private struct MatrixSettingsView: View {
    @Environment(Store.self) private var store
    @Environment(Preferences.self) private var prefs
    @Environment(UpdateChecker.self) private var updates
    @Binding var tab: Int

    private let tabs: [(Int, String)] = [
        (0, "CONN"), (1, "DISPLAY"), (2, "COST"), (3, "UPDATES")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text("> CFG // BEELIEVER")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(Theme.Matrix.greenHi)
                Spacer()
                HStack(spacing: 8) {
                    ForEach(tabs, id: \.0) { idx, title in
                        let active = tab == idx
                        Button {
                            tab = idx
                        } label: {
                            Text(title)
                                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                .tracking(0.8)
                                .foregroundStyle(active ? Color.black : Theme.Matrix.greenDim)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(active ? Theme.Matrix.greenHi : Color.clear)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(active ? .isSelected : [])
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 16)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    switch tab {
                    case 0: MatrixConnectionTab()
                    case 1: MatrixDisplayTab()
                    case 2: MatrixCostTab()
                    default: MatrixUpdatesTab()
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.Matrix.bg.ignoresSafeArea())
        .overlay {
            if !prefs.efficiencyMode.isEco { ScanlineOverlay().ignoresSafeArea() }
        }
        .environment(\.appTheme, .matrix)
    }
}

private struct MatrixConnectionTab: View {
    @Environment(Store.self) private var store
    @Environment(Preferences.self) private var prefs
    @State private var key = ""
    @State private var status: String?
    @State private var isError = false
    @State private var testing = false
    @State private var launchAtLogin = false
    @State private var loginError: String?

    var body: some View {
        @Bindable var prefs = prefs
        VStack(alignment: .leading, spacing: 18) {
            MatrixSettingsSection("BEESTAT_AUTH") {
                MatrixFieldRow("API_KEY") {
                    SecureField("ENTER_API_KEY", text: $key)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.Matrix.greenHi)
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .background(Theme.Matrix.greenTrack)
                        .frame(maxWidth: 280)
                }
                .onAppear { key = prefs.apiKey; launchAtLogin = prefs.launchAtLogin }

                HStack(spacing: 12) {
                    Button {
                        Task { await saveAndTest() }
                    } label: {
                        Text(testing ? "[TESTING...]" : "[SAVE & TEST]")
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(testing ? Theme.Matrix.greenDim : Color.black)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(testing ? Color.clear : Theme.Matrix.greenHi)
                    }
                    .buttonStyle(.plain)
                    .disabled(testing)

                    if let status {
                        Text(status)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(isError ? Theme.Matrix.amberHi : Theme.Matrix.greenHi)
                            .lineLimit(2)
                    }
                }

                Text("CREATE A KEY AT APP.BEESTAT.IO -> SETTINGS -> API KEY (STORED IN KEYCHAIN)")
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(Theme.Matrix.greenDim)
            }

            MatrixSettingsSection("TELEMETRY_POLL") {
                MatrixFieldRow("SERVER_URL") {
                    TextField("SERVER", text: $prefs.baseURL)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.Matrix.greenHi)
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .background(Theme.Matrix.greenTrack)
                        .frame(maxWidth: 280)
                }

                Text(prefs.isBaseURLValid
                     ? "DEFAULT: \(Preferences.defaultBaseURL.uppercased())"
                     : "[WARN] INVALID URL — FALLING BACK TO \(Preferences.defaultBaseURL.uppercased())")
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(prefs.isBaseURLValid ? Theme.Matrix.greenDim : Theme.Matrix.amberHi)

                MatrixChoiceRow(
                    "RESOURCE_MODE",
                    options: [(.full, "FULL"), (.eco, "LIGHT / ECO")],
                    selection: $prefs.efficiencyMode
                )
                .onChange(of: prefs.efficiencyMode) { store.reschedule() }

                Text("LIGHT / ECO PAUSES ANIMATIONS, POLLS AT >=10M IN BACKGROUND, AND LOADS CHARTS ON DEMAND.")
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(Theme.Matrix.greenDim)

                MatrixChoiceRow(
                    "REFRESH_INTERVAL",
                    options: [(2, "2M"), (5, "5M"), (10, "10M"), (15, "15M")],
                    selection: $prefs.refreshMinutes
                )
                .onChange(of: prefs.refreshMinutes) { store.reschedule() }

                MatrixToggleRow("DEMO_MODE", isOn: $prefs.demoMode)
                    .onChange(of: prefs.demoMode) { Task { await store.refresh() } }

                MatrixToggleRow("OPEN_AT_LOGIN", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, v in
                        guard v != prefs.launchAtLogin else { return }
                        loginError = prefs.setLaunchAtLogin(v)
                        launchAtLogin = prefs.launchAtLogin
                    }

                if let loginError {
                    Text("[ERR] \(loginError.uppercased())")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(Theme.Matrix.amberHi)
                }
            }
        }
    }

    private func saveAndTest() async {
        testing = true
        defer { testing = false }
        prefs.apiKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if prefs.demoMode { prefs.demoMode = false }
        status = nil
        isError = false
        await store.refresh()
        if let error = store.lastError {
            isError = true
            status = "[ERR] " + error.uppercased()
        } else if let t = store.snapshot.thermostat {
            status = "[OK] LINKED TO \(Theme.Matrix.formatNodeName(t.name))"
        }
    }
}

private struct MatrixDisplayTab: View {
    @Environment(Preferences.self) private var prefs

    var body: some View {
        @Bindable var prefs = prefs
        MatrixSettingsSection("INTERFACE") {
            MatrixChoiceRow(
                "THEME",
                options: [(.ecobee, "ECOBEE"), (.matrix, "MATRIX // RAW")],
                selection: $prefs.theme
            )
            MatrixChoiceRow(
                "TEMP_UNIT",
                options: [(.auto, "AUTO"), (.fahrenheit, "°F"), (.celsius, "°C")],
                selection: $prefs.unit
            )
            MatrixChoiceRow(
                "MENU_BAR_STYLE",
                options: [(.pill, "GREEN/AMBER"), (.minimal, "MONOCHROME")],
                selection: $prefs.menuBarStyle
            )
            MatrixToggleRow("MENU_BAR_RUNTIME", isOn: $prefs.showRuntimeInMenuBar)
            MatrixToggleRow("MENU_BAR_OUTDOOR", isOn: $prefs.showOutdoorInMenuBar)
        }
    }
}

private struct MatrixCostTab: View {
    @Environment(Store.self) private var store
    @Environment(Preferences.self) private var prefs

    var body: some View {
        @Bindable var prefs = prefs
        let gas = prefs.usesGasHeat(thermostat: store.snapshot.thermostat)

        VStack(alignment: .leading, spacing: 18) {
            MatrixSettingsSection("ELECTRICITY") {
                MatrixNumberRow("PRICE_PER_KWH", prefix: "$", unit: "/KWH", value: $prefs.pricePerKWh, decimals: 3)
                MatrixNumberRow("AC_POWER_DRAW", unit: "KW", value: $prefs.coolingKW, decimals: 1)
                Text("SUM PER-KWH LINES ON YOUR BILL. TYPICAL 3-TON AC DRAWS ~3.0-3.5 KW.")
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(Theme.Matrix.greenDim)
            }

            MatrixSettingsSection("HEATING") {
                MatrixChoiceRow(
                    "HEAT_SOURCE",
                    options: [(.auto, "AUTO"), (.gas, "GAS"), (.electric, "ELECTRIC")],
                    selection: $prefs.heatSource
                )
                if prefs.heatSource == .auto {
                    MatrixValueRow("DETECTED", gas ? "GAS_FURNACE" : "HEAT_PUMP / ELEC", color: Theme.Matrix.greenMid)
                }
                if gas {
                    MatrixNumberRow("FURNACE_INPUT", unit: "BTU/H", value: $prefs.furnaceBTU, decimals: 0, width: 88)
                    MatrixNumberRow("GAS_PRICE", prefix: "$", unit: "/CCF", value: $prefs.gasPricePerCCF, decimals: 3)
                    MatrixNumberRow("BLOWER_DRAW", unit: "KW", value: $prefs.blowerKW, decimals: 2)
                } else {
                    MatrixNumberRow("HEAT_POWER_DRAW", unit: "KW", value: $prefs.heatingKW, decimals: 1)
                }
                MatrixValueRow(
                    "EST_HEATING_RATE",
                    String(format: "$%.2f / HR", prefs.heatingCostPerHour(gas: gas)),
                    color: Theme.Matrix.amberHi
                )
            }
        }
        .onChange(of: prefs.pricePerKWh) { store.recomputeStats() }
        .onChange(of: prefs.coolingKW) { store.recomputeStats() }
        .onChange(of: prefs.heatingKW) { store.recomputeStats() }
        .onChange(of: prefs.heatSource) { store.recomputeStats() }
        .onChange(of: prefs.furnaceBTU) { store.recomputeStats() }
        .onChange(of: prefs.gasPricePerCCF) { store.recomputeStats() }
        .onChange(of: prefs.blowerKW) { store.recomputeStats() }
    }
}

private struct MatrixUpdatesTab: View {
    @Environment(UpdateChecker.self) private var updates

    var body: some View {
        @Bindable var updates = updates
        MatrixSettingsSection("RELEASE_CHANNEL") {
            MatrixValueRow("INSTALLED_VER", (updates.currentVersion ?? "DEV_BUILD").uppercased(), color: Theme.Matrix.greenHi)

            HStack(spacing: 12) {
                Button {
                    Task { await updates.check() }
                } label: {
                    Text(updates.status == .checking ? "[CHECKING...]" : "[CHECK_NOW]")
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(updates.status == .checking ? Theme.Matrix.greenDim : Color.black)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(updates.status == .checking ? Color.clear : Theme.Matrix.greenHi)
                }
                .buttonStyle(.plain)
                .disabled(updates.isBusy)

                if case .notInstalled(let reason) = updates.status {
                    Text("[ERR] \(reason.uppercased())")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Theme.Matrix.amberHi)
                        .lineLimit(2)
                } else if updates.status == .failed {
                    Text("[ERR] GITHUB UNREACHABLE")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Theme.Matrix.amberHi)
                } else if updates.status == .upToDate, updates.available == nil {
                    Text("[OK] UP TO DATE")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Theme.Matrix.greenMid)
                }
            }

            if let version = updates.available {
                HStack {
                    Text("VER \(version) AVAILABLE")
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(Theme.Matrix.amberHi)
                    Spacer()
                    Button(updates.status == .installing ? "[UPDATING...]" : updates.canInstall ? "[UPDATE]" : "[DOWNLOAD]") {
                        Task { await updates.update() }
                    }
                        .disabled(updates.isBusy)
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(Theme.Matrix.greenHi)
                }
            }

            MatrixToggleRow("WEEKLY_CHECK", isOn: $updates.automatic)

            Text(updates.canInstall ? "UPDATING RESTARTS BEELIEVER. KEYCHAIN & SETTINGS ARE PRESERVED."
                 : "TO UPDATE: QUIT BEELIEVER, DRAG NEW APP INTO APPLICATIONS AND CLICK REPLACE. KEYCHAIN & SETTINGS ARE PRESERVED.")
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(Theme.Matrix.greenDim)
        }
    }
}

private struct MatrixSettingsSection<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("// \(title)")
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .tracking(1.0)
                .foregroundStyle(Theme.Matrix.greenDim)
            content
        }
    }
}

private struct MatrixFieldRow<Field: View>: View {
    var label: String
    @ViewBuilder var field: Field

    init(_ label: String, @ViewBuilder field: () -> Field) {
        self.label = label
        self.field = field()
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Theme.Matrix.greenMid)
            Spacer(minLength: 8)
            field
        }
    }
}

private struct MatrixValueRow: View {
    var label: String
    var value: String
    var color: Color

    init(_ label: String, _ value: String, color: Color) {
        self.label = label
        self.value = value
        self.color = color
    }

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: 6) {
            Text(label)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Theme.Matrix.greenMid)
                .fixedSize()
            MatrixDotLeader()
            Text(value)
                .font(.system(size: 11, weight: .semibold, design: .monospaced).monospacedDigit())
                .foregroundStyle(color)
                .fixedSize()
        }
    }
}

private struct MatrixToggleRow: View {
    var label: String
    @Binding var isOn: Bool

    init(_ label: String, isOn: Binding<Bool>) {
        self.label = label
        self._isOn = isOn
    }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(label)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Theme.Matrix.greenMid)
                .fixedSize()
            MatrixDotLeader()
            Button {
                isOn.toggle()
            } label: {
                Text(isOn ? "[ON]" : "[OFF]")
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(isOn ? Color.black : Theme.Matrix.greenDim)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(isOn ? Theme.Matrix.greenHi : Color.clear)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label.replacingOccurrences(of: "_", with: " ").lowercased())
            .accessibilityValue(isOn ? "On" : "Off")
        }
    }
}

private struct MatrixChoiceRow<T: Hashable>: View {
    var label: String
    var options: [(T, String)]
    @Binding var selection: T

    init(_ label: String, options: [(T, String)], selection: Binding<T>) {
        self.label = label
        self.options = options
        self._selection = selection
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Theme.Matrix.greenMid)
                .fixedSize()
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                ForEach(Array(options.enumerated()), id: \.offset) { _, opt in
                    let active = selection == opt.0
                    Button {
                        selection = opt.0
                    } label: {
                        Text(opt.1)
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(active ? Color.black : Theme.Matrix.greenDim)
                            .padding(.horizontal, 6).padding(.vertical, 3)
                            .background(active ? Theme.Matrix.greenHi : Color.clear)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
        }
    }
}

private struct MatrixNumberRow: View {
    var title: String
    var prefix: String? = nil
    var unit: String
    @Binding var value: Double
    var decimals: Int
    var width: CGFloat = 72

    init(_ title: String, prefix: String? = nil, unit: String, value: Binding<Double>, decimals: Int, width: CGFloat = 72) {
        self.title = title
        self.prefix = prefix
        self.unit = unit
        self._value = value
        self.decimals = decimals
        self.width = width
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Theme.Matrix.greenMid)
            Spacer(minLength: 8)
            if let prefix {
                Text(prefix)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.Matrix.amberHi)
            }
            TextField(title, value: $value,
                      format: .number.precision(.fractionLength(decimals)).grouping(decimals == 0 ? .automatic : .never))
                .labelsHidden()
                .textFieldStyle(.plain)
                .multilineTextAlignment(.trailing)
                .font(.system(size: 11, weight: .semibold, design: .monospaced).monospacedDigit())
                .foregroundStyle(Theme.Matrix.greenHi)
                .padding(.horizontal, 6).padding(.vertical, 4)
                .background(Theme.Matrix.greenTrack)
                .frame(width: width)
            Text(unit)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(Theme.Matrix.greenDim)
                .frame(minWidth: 42, alignment: .leading)
        }
    }
}

// MARK: - Default Ecobee Settings

private struct ConnectionSettings: View {
    @Environment(Store.self) private var store
    @Environment(Preferences.self) private var prefs
    @State private var key = ""
    @State private var status: String?
    @State private var testing = false
    @State private var launchAtLogin = false
    @State private var loginError: String?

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
                Text(prefs.isBaseURLValid
                     ? "Leave as \(Preferences.defaultBaseURL) unless you self-host beestat."
                     : "Enter a full http:// or https:// URL; using default until valid.")
                    .font(.caption)
                    .foregroundStyle(prefs.isBaseURLValid ? AnyShapeStyle(.secondary) : AnyShapeStyle(Theme.heat))
                Picker("Resource mode", selection: $prefs.efficiencyMode) {
                    ForEach(EfficiencyMode.allCases) { Text($0.label).tag($0) }
                }
                .onChange(of: prefs.efficiencyMode) { store.reschedule() }
                Text("Light (Eco) pauses animations, polls at least every 10 minutes in the background, and loads charts only when you open the menu bar panel.")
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
                    .onChange(of: launchAtLogin) { _, v in
                        guard v != prefs.launchAtLogin else { return }
                        loginError = prefs.setLaunchAtLogin(v)
                        launchAtLogin = prefs.launchAtLogin
                    }
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(Theme.aux)
                }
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
                ForEach(MenuBarStyle.allCases) { Text($0.label(for: prefs.theme)).tag($0) }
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
                    .disabled(updates.isBusy)
                    if let message { Text(message).font(.callout).foregroundStyle(.secondary) }
                }
                if let version = updates.available {
                    LabeledContent("Version \(version) is available") {
                        Button(updates.status == .installing ? "Updating…" : updates.canInstall ? "Update and restart" : "Download from GitHub") {
                            Task { await updates.update() }
                        }
                        .disabled(updates.isBusy)
                    }
                }
                Toggle("Check once a week", isOn: $updates.automatic)
            } footer: {
                Text(updates.canInstall ? "Updating restarts Beeliever. Your API key and settings are kept."
                     : "To update, quit Beeliever, then drag the new version into Applications and click Replace. Your API key and settings are kept.")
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
        case .notInstalled(let reason): return "The update wasn't installed. \(reason)"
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
