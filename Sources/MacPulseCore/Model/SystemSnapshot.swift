import Foundation

public struct SystemSnapshot: Sendable, Equatable {
    public var date: Date
    public var cpu: Reading<CPULoad>
    public var memory: Reading<MemoryUsage>
    public var thermal: ThermalLevel
    public var power: ChipPower
    public var sensors: SensorReadings
    public var processes: Reading<ProcessList>
    /// Primary interface throughput; sampled every time because the menu bar graph needs it.
    public var network: Reading<NetworkThroughput>
    public var networkDetails: Reading<NetworkDetails>
    public var networkApps: Reading<NetworkAppList>
    public var loadAverage: LoadAverage?
    public var uptime: TimeInterval?

    public init(
        date: Date, cpu: Reading<CPULoad>, memory: Reading<MemoryUsage>,
        thermal: ThermalLevel, power: ChipPower,
        sensors: SensorReadings, processes: Reading<ProcessList>, network: Reading<NetworkThroughput>,
        networkDetails: Reading<NetworkDetails>, networkApps: Reading<NetworkAppList>, loadAverage: LoadAverage?, uptime: TimeInterval?
    ) {
        self.date = date
        self.cpu = cpu
        self.memory = memory
        self.thermal = thermal
        self.power = power
        self.sensors = sensors
        self.processes = processes
        self.network = network
        self.networkDetails = networkDetails
        self.networkApps = networkApps
        self.loadAverage = loadAverage
        self.uptime = uptime
    }
}
