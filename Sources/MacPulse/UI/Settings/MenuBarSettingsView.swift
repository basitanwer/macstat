import AppKit
import MacPulseCore
import SwiftUI

struct MenuBarSettingsView: View {
    @Bindable var settings: AppSettings
    let coreKinds: [CoreKind]
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Form {
            Section {
                preview
            } footer: {
                Text("Preview with sample values. The real item updates every refresh.").foregroundStyle(.secondary)
            }
            Section {
                // Explicit rows: a labelled segmented picker this wide gets moved under its label.
                LabeledContent("CPU") {
                    Picker("CPU", selection: $settings.menuBar.cpu) {
                        Text("P/E bars").tag(CPUStyle.bars)
                        Text("Graph").tag(CPUStyle.graph)
                        Text("Number").tag(CPUStyle.number)
                        if settings.menuBar.canHideCPU { Text("Hidden").tag(CPUStyle.hidden) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                LabeledContent("Memory") {
                    Picker("Memory", selection: $settings.menuBar.memory) {
                        Text("Pie").tag(MemoryStyle.pie)
                        Text("Number").tag(MemoryStyle.number)
                        if settings.menuBar.canHideMemory { Text("Hidden").tag(MemoryStyle.hidden) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                LabeledContent("Network") {
                    Picker("Network", selection: $settings.menuBar.network) {
                        Text("Graph + speeds").tag(NetworkStyle.graphAndRates)
                        Text("Graph").tag(NetworkStyle.graph)
                        Text("Speeds").tag(NetworkStyle.rates)
                        if settings.menuBar.canHideNetwork { Text("Hidden").tag(NetworkStyle.hidden) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            } footer: {
                Text("At least one part always stays visible.").foregroundStyle(.secondary)
            }
            .pickerStyle(.segmented)
            Section {
                extra(.chipTemperature, "Chip temperature", "Average of the GPU and other die sensors, like the popover.")
                extra(.fanSpeed, "Fan speed", "Fan 1 in rpm, or \"Off\".")
                extra(.chipPower, "Chip power", "CPU + GPU + memory + Neural Engine. Needs the admin rule; otherwise \"—\".")
            } header: {
                Text("Extras")
            } footer: {
                Text(Self.extrasCost).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .focusable(false)
    }

    /// Measured in M5 (Release, M2 Pro, 2 s refresh, popover closed; docs/plan.md).
    static let extrasCost = "Each extra is read on every refresh, even with the popover closed. "
        + "Chip temperature or fan speed adds about 0.2 % CPU; chip power runs powermetrics, about 2 % more."

    private var preview: some View {
        let ink: NSColor = colorScheme == .dark ? .white : .black
        let content = MenuBarContent(previewWith: settings.menuBar, units: settings.units, coreKinds: coreKinds)
        let image = MenuBarRenderer.image(for: content, palette: .init(ink: ink, down: .systemRed))
        return HStack {
            Spacer()
            Image(nsImage: image)
            Text("Sat 24 Oct  21:30").font(.system(size: 13)).monospacedDigit().padding(.leading, 8)
        }
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Menu bar preview: \(content.accessibilityLabel)")
    }

    private func extra(_ extra: MenuBarExtras, _ title: String, _ hint: String) -> some View {
        Toggle(isOn: Binding(
            get: { settings.menuBar.extras.contains(extra) },
            set: { isOn in
                if isOn { settings.menuBar.extras.insert(extra) } else { settings.menuBar.extras.remove(extra) }
            }
        )) {
            Text(title)
            Text(hint)
        }
        .toggleStyle(.checkbox)
    }
}
