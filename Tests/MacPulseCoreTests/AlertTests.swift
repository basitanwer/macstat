import Foundation
import Testing
@testable import MacPulseCore

private let start = Date(timeIntervalSinceReferenceDate: 0)

private func snapshot(
    at seconds: TimeInterval, chip: Double? = 50, cpu: Double = 0.1, thermal: ThermalLevel = .nominal,
    pressure: MemoryPressure = .normal, busiest: ProcessUsage? = nil
) -> SystemSnapshot {
    let load = CPULoad(user: cpu, system: 0, perCore: [], performance: nil, efficiency: nil)
    let memory = MemoryUsage(total: 34_359_738_368, app: 10_737_418_240, wired: 0, compressed: 0, cached: 0,
                             swapUsed: 0, pressure: pressure)
    let sensors = SensorReadings(
        chip: chip.map { .value(TemperatureSummary(maximum: $0, average: $0, sensorCount: 1)) } ?? .unavailable(reason: "SMC"),
        cpu: .unavailable(reason: "idle"), gpu: .unavailable(reason: "x"), groups: [], fans: .value([])
    )
    return SystemSnapshot(
        date: start.addingTimeInterval(seconds), cpu: .value(load), memory: .value(memory), thermal: thermal,
        power: .unavailable("x"), sensors: sensors,
        processes: busiest.map { .value(ProcessList(byCPU: [$0], byMemory: [], byPower: [], hiddenCount: 0)) } ?? .unavailable(reason: "x"),
        network: .unavailable(reason: "x"), networkDetails: .unavailable(reason: "x"), networkApps: .unavailable(reason: "x"),
        loadAverage: nil, uptime: nil
    )
}

private var temperatureOn: AlertSettings {
    var settings = AlertSettings()
    settings.temperatureEnabled = true
    return settings
}

struct AlertRuleTests {
    private let above = AlertRule.Observation(isAbove: true, isCleared: false)
    private let between = AlertRule.Observation(isAbove: false, isCleared: false)
    private let clear = AlertRule.Observation(isAbove: false, isCleared: true)

    @Test func firesOnceAfterSustain() {
        var rule = AlertRule(sustain: 10)
        let fired = rule.update(above, at: start)
        #expect(!fired)
        #expect(rule.isPending)
        let fired2 = rule.update(above, at: start.addingTimeInterval(8))
        #expect(!fired2)
        let fired3 = rule.update(above, at: start.addingTimeInterval(10))
        #expect(fired3)
        let fired4 = rule.update(above, at: start.addingTimeInterval(700))
        #expect(!fired4)
    }

    @Test func dippingBelowRestartsTheSustain() {
        var rule = AlertRule(sustain: 10)
        _ = rule.update(above, at: start)
        _ = rule.update(between, at: start.addingTimeInterval(5))
        let fired = rule.update(above, at: start.addingTimeInterval(10))
        #expect(!fired)
        let fired2 = rule.update(above, at: start.addingTimeInterval(20))
        #expect(fired2)
    }

    @Test func refiresOnlyAfterClearingAndCooldown() {
        var rule = AlertRule(sustain: 0)
        let fired = rule.update(above, at: start)
        #expect(fired)
        // Dropping just under the threshold isn't clearing.
        _ = rule.update(between, at: start.addingTimeInterval(700))
        let fired2 = rule.update(above, at: start.addingTimeInterval(710))
        #expect(!fired2)
        // Cleared, but within ten minutes of firing.
        var quick = AlertRule(sustain: 0)
        _ = quick.update(above, at: start)
        _ = quick.update(clear, at: start.addingTimeInterval(60))
        let fired3 = quick.update(above, at: start.addingTimeInterval(120))
        #expect(!fired3)
        let fired4 = quick.update(above, at: start.addingTimeInterval(600))
        #expect(fired4)
    }

    @Test func missingReadingsOrGapsRestartTheSustain() {
        var rule = AlertRule(sustain: 10)
        _ = rule.update(above, at: start)
        _ = rule.update(nil, at: start.addingTimeInterval(4))
        let fired = rule.update(above, at: start.addingTimeInterval(10))
        #expect(!fired)
        // The Mac slept between these two samples.
        var slept = AlertRule(sustain: 10)
        _ = slept.update(above, at: start)
        let fired2 = slept.update(above, at: start.addingTimeInterval(300))
        #expect(!fired2)
    }
}

struct AlertMonitorTests {
    private let units = DisplayUnits()

    @Test func temperatureAlertNamesTheBusiestApp() {
        var monitor = AlertMonitor()
        let xcode = ProcessUsage(pid: 1, name: "Xcode", cpu: 3.8, memoryBytes: 0, watts: 0)
        let due = monitor.update(snapshot(at: 0, chip: 72), settings: temperatureOn, units: units)
        #expect(due.isEmpty)
        #expect(monitor.needsProcesses)
        let due2 = monitor.update(snapshot(at: 30, chip: 72, busiest: xcode), settings: temperatureOn, units: units)
        #expect(due2 == [AlertNotification(
            kind: .temperature, title: "Chip is at 72 °C",
            body: "Above 70 °C for 30 s (Chip average). Xcode is using the most CPU (380.0%)."
        )])
        #expect(!monitor.needsProcesses)
    }

    @Test func temperatureInFahrenheitWithoutProcessData() {
        var monitor = AlertMonitor()
        let fahrenheit = DisplayUnits(temperature: .fahrenheit)
        _ = monitor.update(snapshot(at: 0, chip: 72), settings: temperatureOn, units: fahrenheit)
        let due = monitor.update(snapshot(at: 30, chip: 72), settings: temperatureOn, units: fahrenheit)
        #expect(due.first?.title == "Chip is at 162 °F")
        #expect(due.first?.body == "Above 158 °F for 30 s (Chip average).")
    }

    @Test func temperatureClearsFiveDegreesBelow() {
        var monitor = AlertMonitor()
        var settings = temperatureOn
        settings.temperatureSeconds = 0
        let due = monitor.update(snapshot(at: 0, chip: 72), settings: settings, units: units)
        #expect(due.count == 1)
        _ = monitor.update(snapshot(at: 700, chip: 66), settings: settings, units: units)
        let due2 = monitor.update(snapshot(at: 702, chip: 72), settings: settings, units: units)
        #expect(due2.isEmpty)
        _ = monitor.update(snapshot(at: 704, chip: 64), settings: settings, units: units)
        let due3 = monitor.update(snapshot(at: 706, chip: 72), settings: settings, units: units)
        #expect(due3.count == 1)
    }

    @Test func missingTemperatureNeverFires() {
        var monitor = AlertMonitor()
        var settings = temperatureOn
        settings.temperatureSeconds = 0
        let due = monitor.update(snapshot(at: 0, chip: nil), settings: settings, units: units)
        #expect(due.isEmpty)
    }

    @Test func disabledAlertsStayQuiet() {
        var monitor = AlertMonitor()
        let hot = snapshot(at: 0, chip: 95, cpu: 1, thermal: .critical, pressure: .critical)
        let due = monitor.update(hot, settings: AlertSettings(), units: units)
        #expect(due.isEmpty)
        #expect(!monitor.needsProcesses)
    }

    @Test func thermalAndMemoryFireAtTheirLevel() {
        var monitor = AlertMonitor()
        var settings = AlertSettings()
        settings.thermalEnabled = true
        settings.memoryEnabled = true
        let due = monitor.update(snapshot(at: 0, thermal: .fair), settings: settings, units: units)
        #expect(due.isEmpty)
        let due2 = monitor.update(snapshot(at: 2, thermal: .serious, pressure: .warning), settings: settings, units: units)
        #expect(due2.map(\.kind) == [.thermal, .memory])
        #expect(due2.first?.title == "Thermal state is Serious")
        #expect(due2.last?.body == "10.0 GB of 32 GB in use, 0 MB swap.")
    }

    @Test func sustainedCPU() {
        var monitor = AlertMonitor()
        var settings = AlertSettings()
        settings.cpuEnabled = true
        for second in stride(from: 0.0, through: 118, by: 2) {
            let quiet = monitor.update(snapshot(at: second, cpu: 0.95), settings: settings, units: units)
            #expect(quiet.isEmpty)
        }
        let due2 = monitor.update(snapshot(at: 120, cpu: 0.95), settings: settings, units: units)
        #expect(due2.first?.title == "CPU is at 95%")
        #expect(due2.first?.body == "Above 90% for 2 minutes.")
    }
}
