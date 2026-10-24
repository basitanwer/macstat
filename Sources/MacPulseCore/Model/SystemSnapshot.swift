import Foundation

public struct SystemSnapshot: Sendable, Equatable {
    public var date: Date
    public var cpu: Reading<CPULoad>
    public var memory: Reading<MemoryUsage>
    public var thermal: ThermalLevel
    public var power: ChipPower
    public var sensors: SensorReadings
    public var processes: Reading<ProcessList>
    public var loadAverage: LoadAverage?
    public var uptime: TimeInterval?

    public init(
        date: Date, cpu: Reading<CPULoad>, memory: Reading<MemoryUsage>,
        thermal: ThermalLevel, power: ChipPower,
        sensors: SensorReadings, processes: Reading<ProcessList>, loadAverage: LoadAverage?, uptime: TimeInterval?
    ) {
        self.date = date
        self.cpu = cpu
        self.memory = memory
        self.thermal = thermal
        self.power = power
        self.sensors = sensors
        self.processes = processes
        self.loadAverage = loadAverage
        self.uptime = uptime
    }
}
