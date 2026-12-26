import SwiftUI
import AppKit

struct OnboardingView: View {
    @Environment(Store.self) private var store
    @Environment(Preferences.self) private var prefs
    @Environment(\.appTheme) private var theme
    @State private var key = ""

    var body: some View {
        if theme.isMatrix {
            matrixBody
        } else {
            ecobeeBody
        }
    }

    private var matrixBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                MatrixReticle(activity: .cooling(stage: 1)).frame(width: 58, height: 58)
                VStack(alignment: .leading, spacing: 2) {
                    Text("INIT // BEELIEVER")
                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                        .foregroundStyle(Theme.Matrix.greenHi)
                    Text("ECOBEE TELEMETRY IN YOUR MENU BAR")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Theme.Matrix.greenDim)
                }
            }

            Card(matrixTitle: "CONNECT_BEESTAT") {
                VStack(alignment: .leading, spacing: 8) {
                    matrixStep(1, "SIGN IN AT APP.BEESTAT.IO WITH ECOBEE")
                    matrixStep(2, "OPEN SETTINGS -> API KEY -> CREATE KEY")
                    matrixStep(3, "PASTE KEY BELOW")

                    Button("[OPEN BEESTAT.IO]") {
                        NSWorkspace.shared.open(URL(string: "https://app.beestat.io/")!)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.Matrix.amberHi)

                    HStack(spacing: 8) {
                        SecureField("API_KEY", text: $key)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Theme.Matrix.greenHi)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 5)
                            .background(Theme.Matrix.greenTrack)
                            .onSubmit(connect)
                        Button(action: connect) {
                            Text("[LINK]")
                                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(key.trimmingCharacters(in: .whitespaces).isEmpty ? Theme.Matrix.greenDim : Color.black)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(key.trimmingCharacters(in: .whitespaces).isEmpty ? Color.clear : Theme.Matrix.greenHi)
                        }
                        .buttonStyle(.plain)
                        .keyboardShortcut(.defaultAction)
                        .disabled(key.trimmingCharacters(in: .whitespaces).isEmpty)
                    }

                    if let error = store.lastError, prefs.hasKey {
                        Text("[ERR] \(error.uppercased())")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(Theme.Matrix.amberHi)
                    }
                }
            }

            Button {
                prefs.demoMode = true
                Task { await store.refresh() }
            } label: {
                Text("[BOOT DEMO_DATA]")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.Matrix.greenMid)
            }
            .buttonStyle(.plain)
        }
    }

    private func matrixStep(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("0\(n).")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(Theme.Matrix.amberHi)
            Text(text)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(Theme.Matrix.greenMid)
        }
    }

    private var ecobeeBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                StatusOrb(activity: .cooling(stage: 1)).frame(width: 54, height: 54)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Welcome to Beeliever").font(.system(size: 16, weight: .semibold))
                    Text("Your ecobee, live in the menu bar.").font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }

            Card("Connect beestat") {
                VStack(alignment: .leading, spacing: 8) {
                    step(1, "Sign in at app.beestat.io with your ecobee account.")
                    step(2, "Open Settings → API Key and click Create API Key.")
                    step(3, "Paste the key here.")
                    Button("Open beestat settings") {
                        NSWorkspace.shared.open(URL(string: "https://app.beestat.io/")!)
                    }
                    .buttonStyle(.link)
                    .font(.system(size: 11.5))

                    HStack {
                        SecureField("API key", text: $key)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit(connect)
                        Button("Connect", action: connect)
                            .keyboardShortcut(.defaultAction)
                            .disabled(key.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    if let error = store.lastError, prefs.hasKey {
                        Text(error).font(.system(size: 11)).foregroundStyle(Theme.aux)
                    }
                }
            }

            Button {
                prefs.demoMode = true
                Task { await store.refresh() }
            } label: {
                Label("Just looking? Try it with demo data", systemImage: "sparkles")
            }
            .buttonStyle(.link)
            .font(.system(size: 11.5))
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("\(n)")
                .font(.system(size: 10, weight: .bold))
                .frame(width: 18, height: 18)
                .background(Circle().fill(Theme.cool.opacity(0.2)))
            Text(text).font(.system(size: 12))
        }
    }

    private func connect() {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        prefs.apiKey = trimmed
        prefs.demoMode = false
        Task { await store.refresh() }
    }
}
