import AppKit
import MacPulseCore
import Observation

enum AppearanceSetting: String, CaseIterable {
    case system
    case light
    case dark

    /// For the popover and windows only; the menu bar item always follows macOS.
    var nsAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

/// The user's settings, saved in UserDefaults. An observable model rather than `@AppStorage`, because the
/// menu bar item and the sampling loop read these too, not only SwiftUI views.
@MainActor
@Observable
final class AppSettings {
    static let refreshChoices = [1, 2, 5]

    var refreshSeconds: Int { didSet { save(refreshSeconds, "refreshSeconds") } }
    var units: DisplayUnits {
        didSet {
            save(units.temperature.rawValue, "temperatureUnit")
            save(units.throughput.rawValue, "throughputUnit")
        }
    }
    var appearance: AppearanceSetting { didSet { save(appearance.rawValue, "appearance") } }
    var keepsHistory: Bool { didSet { save(keepsHistory, "keepsHistory") } }
    var menuBar: MenuBarOptions {
        didSet {
            save(menuBar.cpu.rawValue, "menuBarCPU")
            save(menuBar.memory.rawValue, "menuBarMemory")
            save(menuBar.network.rawValue, "menuBarNetwork")
            save(menuBar.extras.rawValue, "menuBarExtras")
        }
    }
    var alerts: AlertSettings {
        didSet {
            save(alerts.temperatureEnabled, "alertTemperature")
            save(alerts.temperatureSource.rawValue, "alertTemperatureSource")
            save(alerts.temperatureThreshold, "alertTemperatureThreshold")
            save(alerts.temperatureSeconds, "alertTemperatureSeconds")
            save(alerts.thermalEnabled, "alertThermal")
            save(alerts.thermalLevel.rawValue, "alertThermalLevel")
            save(alerts.memoryEnabled, "alertMemory")
            save(alerts.memoryLevel.rawValue, "alertMemoryLevel")
            save(alerts.cpuEnabled, "alertCPU")
            save(alerts.cpuThreshold, "alertCPUThreshold")
            save(alerts.cpuSeconds, "alertCPUSeconds")
        }
    }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let refresh = defaults.integer(forKey: "refreshSeconds")
        refreshSeconds = Self.refreshChoices.contains(refresh) ? refresh : 2
        units = DisplayUnits(
            temperature: defaults.string(forKey: "temperatureUnit").flatMap(TemperatureUnit.init) ?? .celsius,
            throughput: defaults.string(forKey: "throughputUnit").flatMap(ThroughputUnit.init) ?? .bytes
        )
        appearance = defaults.string(forKey: "appearance").flatMap(AppearanceSetting.init) ?? .system
        keepsHistory = defaults.object(forKey: "keepsHistory") as? Bool ?? true
        menuBar = MenuBarOptions(
            cpu: defaults.string(forKey: "menuBarCPU").flatMap(CPUStyle.init) ?? .bars,
            memory: defaults.string(forKey: "menuBarMemory").flatMap(MemoryStyle.init) ?? .pie,
            network: defaults.string(forKey: "menuBarNetwork").flatMap(NetworkStyle.init) ?? .graphAndRates,
            extras: MenuBarExtras(rawValue: defaults.integer(forKey: "menuBarExtras"))
        ).normalised

        var alerts = AlertSettings()
        alerts.temperatureEnabled = defaults.bool(forKey: "alertTemperature")
        alerts.temperatureSource = defaults.string(forKey: "alertTemperatureSource").flatMap(TemperatureSource.init) ?? alerts.temperatureSource
        alerts.temperatureThreshold = defaults.object(forKey: "alertTemperatureThreshold") as? Double ?? alerts.temperatureThreshold
        alerts.temperatureSeconds = defaults.object(forKey: "alertTemperatureSeconds") as? Double ?? alerts.temperatureSeconds
        alerts.thermalEnabled = defaults.bool(forKey: "alertThermal")
        alerts.thermalLevel = defaults.string(forKey: "alertThermalLevel").flatMap(ThermalLevel.init) ?? alerts.thermalLevel
        alerts.memoryEnabled = defaults.bool(forKey: "alertMemory")
        alerts.memoryLevel = defaults.string(forKey: "alertMemoryLevel").flatMap(MemoryPressure.init) ?? alerts.memoryLevel
        alerts.cpuEnabled = defaults.bool(forKey: "alertCPU")
        alerts.cpuThreshold = defaults.object(forKey: "alertCPUThreshold") as? Double ?? alerts.cpuThreshold
        alerts.cpuSeconds = defaults.object(forKey: "alertCPUSeconds") as? Double ?? alerts.cpuSeconds
        self.alerts = alerts
    }

    private func save(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
    }
}
