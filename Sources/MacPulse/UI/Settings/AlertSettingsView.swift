import AppKit
import MacPulseCore
import SwiftUI

struct AlertSettingsView: View {
    @Bindable var settings: AppSettings
    let notifier: AlertNotifier
    @State private var showsExample = false

    private var units: DisplayUnits { settings.units }

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    Text(permissionText).foregroundStyle(notifier.permission == .allowed ? Color.statusGreen : .secondary)
                } label: {
                    Text("Notifications")
                    Text("MacPulse asks macOS for permission when you turn on the first alert.")
                }
            }
            Section {
                alertToggle("High temperature", isOn: $settings.alerts.temperatureEnabled)
                HStack(spacing: 4) {
                    Text("When")
                    Picker("Temperature source", selection: $settings.alerts.temperatureSource) {
                        Text("the Chip average").tag(TemperatureSource.chipAverage)
                        Text("the hottest P-core").tag(TemperatureSource.hottestPerformanceCore)
                    }
                    .labelsHidden()
                    .fixedSize()
                    Text("stays above")
                    number(temperatureThreshold, range: units.degrees(50)...units.degrees(100), label: "Threshold")
                    Text("\(units.temperatureSymbol) for")
                    number($settings.alerts.temperatureSeconds, range: 5...600, label: "Seconds")
                    Text("s")
                }
                .disabled(!settings.alerts.temperatureEnabled)

                alertToggle("Thermal state", isOn: $settings.alerts.thermalEnabled)
                HStack(spacing: 4) {
                    Text("When macOS reports")
                    Picker("Thermal level", selection: $settings.alerts.thermalLevel) {
                        Text("Fair").tag(ThermalLevel.fair)
                        Text("Serious").tag(ThermalLevel.serious)
                        Text("Critical").tag(ThermalLevel.critical)
                    }
                    .labelsHidden()
                    .fixedSize()
                    Text("or worse")
                }
                .disabled(!settings.alerts.thermalEnabled)

                alertToggle("Memory pressure", isOn: $settings.alerts.memoryEnabled)
                HStack(spacing: 4) {
                    Text("When pressure reaches")
                    Picker("Pressure level", selection: $settings.alerts.memoryLevel) {
                        Text("Warning").tag(MemoryPressure.warning)
                        Text("Critical").tag(MemoryPressure.critical)
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                .disabled(!settings.alerts.memoryEnabled)

                alertToggle("Sustained CPU", isOn: $settings.alerts.cpuEnabled)
                HStack(spacing: 4) {
                    Text("When total CPU stays above")
                    number(cpuPercent, range: 50...100, label: "Percent")
                    Text("% for")
                    number(cpuMinutes, range: 1...30, label: "Minutes")
                    Text("min, naming the busiest app")
                }
                .disabled(!settings.alerts.cpuEnabled)
            } footer: {
                Text("Each alert fires once, then again only after it has cleared (\(clearance) or 10 % below) and 10 minutes have passed.")
                    .foregroundStyle(.secondary)
            }
            Section {
                VStack(spacing: 10) {
                    Button(showsExample ? "Hide example" : "Show example") { showsExample.toggle() }
                        .buttonStyle(.link)
                        .focusable(false)
                    if showsExample {
                        ExampleNotification(title: exampleTitle, message: exampleBody)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .formStyle(.grouped)
        .focusable(false)
        .onAppear { notifier.refreshPermission() }
    }

    private func alertToggle(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: Binding(get: { isOn.wrappedValue }, set: { enabled in
            isOn.wrappedValue = enabled
            if enabled { notifier.requestPermissionIfNeeded() }
        })) {
            Text(title).fontWeight(.semibold)
        }
        .toggleStyle(.switch)
    }

    private func number(_ value: Binding<Double>, range: ClosedRange<Double>, label: String) -> some View {
        TextField(label, value: Binding(get: { value.wrappedValue.rounded() }, set: { value.wrappedValue = min(max($0, range.lowerBound), range.upperBound) }),
                  format: .number.precision(.fractionLength(0)))
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            .frame(width: 48)
    }

    /// Edited in the user's unit, stored in °C.
    private var temperatureThreshold: Binding<Double> {
        Binding(
            get: { units.degrees(settings.alerts.temperatureThreshold) },
            set: { settings.alerts.temperatureThreshold = units.celsius(fromDegrees: $0) }
        )
    }

    private var cpuPercent: Binding<Double> {
        Binding(get: { settings.alerts.cpuThreshold * 100 }, set: { settings.alerts.cpuThreshold = $0 / 100 })
    }

    private var cpuMinutes: Binding<Double> {
        Binding(get: { settings.alerts.cpuSeconds / 60 }, set: { settings.alerts.cpuSeconds = $0 * 60 })
    }

    private var clearance: String {
        units.temperature == .celsius ? "5 °C" : "9 °F"
    }

    private var permissionText: String {
        switch notifier.permission {
        case .unknown: "Checking…"
        case .notAsked: "Not asked yet"
        case .allowed: "Allowed"
        case .denied: "Turned off in System Settings › Notifications"
        }
    }

    private var exampleTitle: String {
        let name = settings.alerts.temperatureSource == .chipAverage ? "Chip" : "Hottest P-core"
        return "\(name) is at \(Int(units.degrees(72).rounded())) \(units.temperatureSymbol)"
    }

    private var exampleBody: String {
        let source = settings.alerts.temperatureSource == .chipAverage ? "Chip average" : "hottest P-core"
        let threshold = Int(units.degrees(settings.alerts.temperatureThreshold).rounded())
        return "Above \(threshold) \(units.temperatureSymbol) for \(Int(settings.alerts.temperatureSeconds)) s (\(source)). "
            + "Xcode is using the most CPU (380.0%)."
    }
}

/// A look-alike of the banner, so the wording can be checked without waiting for a real alert.
private struct ExampleNotification: View {
    let title: String
    let message: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12.5, weight: .semibold))
                Text(message).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(width: 340)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Example notification. \(title). \(message)")
    }
}
