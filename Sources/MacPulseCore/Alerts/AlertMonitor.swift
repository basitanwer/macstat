import Foundation

public enum AlertKind: String, Sendable, CaseIterable {
    case temperature
    case thermal
    case memory
    case cpu
}

public struct AlertNotification: Sendable, Equatable {
    public var kind: AlertKind
    public var title: String
    public var body: String
}

/// Checks each snapshot against the enabled alerts and words the notifications that are due.
public struct AlertMonitor: Sendable {
    /// How far a reading must fall below its threshold before the alert can fire again.
    static let temperatureClearance = 5.0
    static let cpuClearance = 0.1

    private var rules: [AlertKind: AlertRule] = [:]

    public init() {}

    /// Process data is sampled while a sustained alert is building, so a notification can name the busiest app.
    public var needsProcesses: Bool {
        rules[.temperature]?.isPending == true || rules[.cpu]?.isPending == true
    }

    public mutating func update(_ snapshot: SystemSnapshot, settings: AlertSettings, units: DisplayUnits) -> [AlertNotification] {
        var due: [AlertNotification] = []
        let date = snapshot.date

        let temperature = settings.temperatureSource == .chipAverage
            ? snapshot.sensors.chip.value?.average : snapshot.sensors.cpu.value?.maximum
        if check(.temperature, enabled: settings.temperatureEnabled, sustain: settings.temperatureSeconds, at: date, observation: temperature.map {
            .init(isAbove: $0 > settings.temperatureThreshold, isCleared: $0 < settings.temperatureThreshold - Self.temperatureClearance)
        }), let temperature {
            let source = settings.temperatureSource == .chipAverage ? "Chip average" : "hottest P-core"
            let name = settings.temperatureSource == .chipAverage ? "Chip" : "Hottest P-core"
            due.append(AlertNotification(
                kind: .temperature,
                title: "\(name) is at \(degrees(temperature, units))",
                body: "Above \(degrees(settings.temperatureThreshold, units)) for \(Int(settings.temperatureSeconds)) s (\(source))."
                    + Self.busiestApp(snapshot)
            ))
        }

        if check(.thermal, enabled: settings.thermalEnabled, sustain: 0, at: date, observation: .init(
            isAbove: snapshot.thermal >= settings.thermalLevel, isCleared: snapshot.thermal < settings.thermalLevel
        )) {
            due.append(AlertNotification(
                kind: .thermal,
                title: "Thermal state is \(snapshot.thermal.rawValue.capitalized)",
                body: "macOS may slow the Mac down to cool it."
            ))
        }

        let pressure = snapshot.memory.value
        if check(.memory, enabled: settings.memoryEnabled, sustain: 0, at: date, observation: pressure.map {
            .init(isAbove: $0.pressure >= settings.memoryLevel, isCleared: $0.pressure < settings.memoryLevel)
        }), let pressure {
            due.append(AlertNotification(
                kind: .memory,
                title: "Memory pressure is \(pressure.pressure.rawValue.capitalized)",
                body: "\(MetricFormat.gigabytes(pressure.used)) of \(MetricFormat.gigabytes(pressure.total, decimals: 0)) in use, "
                    + "\(MetricFormat.bytes(pressure.swapUsed)) swap."
            ))
        }

        let cpu = snapshot.cpu.value?.total
        if check(.cpu, enabled: settings.cpuEnabled, sustain: settings.cpuSeconds, at: date, observation: cpu.map {
            .init(isAbove: $0 > settings.cpuThreshold, isCleared: $0 < settings.cpuThreshold - Self.cpuClearance)
        }), let cpu {
            due.append(AlertNotification(
                kind: .cpu,
                title: "CPU is at \(MetricFormat.percent(cpu))",
                body: "Above \(MetricFormat.percent(settings.cpuThreshold)) for \(Self.minutes(settings.cpuSeconds))."
                    + Self.busiestApp(snapshot)
            ))
        }
        return due
    }

    /// A disabled rule forgets its state, so turning it back on starts fresh.
    private mutating func check(
        _ kind: AlertKind, enabled: Bool, sustain: TimeInterval, at date: Date, observation: AlertRule.Observation?
    ) -> Bool {
        guard enabled else {
            rules[kind] = nil
            return false
        }
        var rule = rules[kind] ?? AlertRule(sustain: sustain)
        rule.sustain = sustain
        let fires = rule.update(observation, at: date)
        rules[kind] = rule
        return fires
    }

    private func degrees(_ celsius: Double, _ units: DisplayUnits) -> String {
        "\(Int(units.degrees(celsius).rounded())) \(units.temperatureSymbol)"
    }

    private static func minutes(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        return minutes == 1 ? "1 minute" : "\(minutes) minutes"
    }

    /// Names the app using the most CPU, only when process data was sampled.
    private static func busiestApp(_ snapshot: SystemSnapshot) -> String {
        guard let top = snapshot.processes.value?.byCPU.first else { return "" }
        return " \(top.name) is using the most CPU (\(MetricFormat.processCPU(top.cpu)))."
    }
}
