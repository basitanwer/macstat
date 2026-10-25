import AppKit
import MacPulseCore
import SwiftUI

struct GeneralSettingsView: View {
    @Bindable var settings: AppSettings
    let launchAtLogin: LaunchAtLogin
    @State private var adminRuleInstalled: Bool?

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { launchAtLogin.isEnabled }, set: { launchAtLogin.set($0) })) {
                    Text("Launch at login")
                    if let error = launchAtLogin.error {
                        Text(error)
                    } else if launchAtLogin.needsApproval {
                        Text("Waiting for approval in System Settings › General › Login Items.")
                    }
                }
                Picker(selection: $settings.refreshSeconds) {
                    ForEach(AppSettings.refreshChoices, id: \.self) { Text("\($0) s").tag($0) }
                } label: {
                    Text("Refresh every")
                    Text("Faster costs more CPU while the popover is closed.")
                }
                Picker("Temperature", selection: $settings.units.temperature) {
                    Text("°C").tag(TemperatureUnit.celsius)
                    Text("°F").tag(TemperatureUnit.fahrenheit)
                }
                Picker("Network speeds", selection: $settings.units.throughput) {
                    Text("KB/s").tag(ThroughputUnit.bytes)
                    Text("Mbps").tag(ThroughputUnit.bits)
                }
                Picker(selection: $settings.appearance) {
                    Text("System").tag(AppearanceSetting.system)
                    Text("Light").tag(AppearanceSetting.light)
                    Text("Dark").tag(AppearanceSetting.dark)
                } label: {
                    Text("Appearance")
                    Text("Popover and Dashboard. The menu bar follows macOS.")
                }
            }
            Section("History") {
                Toggle(isOn: $settings.keepsHistory) {
                    Text("Keep 24-hour history while closed")
                    Text("Reads temperatures, fans and GPU power once a minute for the Dashboard. Kept in memory only and cleared when MacPulse quits.")
                }
            }
            Section("Live CPU power") {
                LabeledContent {
                    Button("How it works…", action: openAdminGuide).focusable(false)
                } label: {
                    Text(adminRuleTitle).foregroundStyle(adminRuleInstalled == true ? Color.statusGreen : .secondary)
                    Text("CPU power comes from powermetrics while a power view is open. Without the rule, CPU power shows \"—\".")
                }
            }
        }
        .formStyle(.grouped)
        .pickerStyle(.segmented)
        .focusable(false)
        .task {
            launchAtLogin.refresh()
            // Runs `sudo -n -l`, which never prompts; off the main thread because it waits for the process.
            adminRuleInstalled = await Task.detached { PowermetricsMonitor.isAuthorized() }.value
        }
    }

    private var adminRuleTitle: String {
        switch adminRuleInstalled {
        case nil: "Checking the admin rule…"
        case true?: "Admin rule installed"
        case false?: "Admin rule not installed"
        }
    }

    /// The setup steps ship inside the app (`docs/admin-power.md`); MacPulse never installs the rule itself.
    private func openAdminGuide() {
        guard let url = Bundle.main.url(forResource: "admin-power", withExtension: "md") else { return }
        NSWorkspace.shared.open(url)
    }
}
