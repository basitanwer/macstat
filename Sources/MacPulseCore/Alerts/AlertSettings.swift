import Foundation

public enum TemperatureSource: String, Sendable, CaseIterable {
    /// The popover's Chip tile: steady, the default.
    case chipAverage
    /// Reacts to the cores that throttle; they only report while busy.
    case hottestPerformanceCore
}

/// The four v1 alerts. All are off by default.
public struct AlertSettings: Sendable, Equatable {
    public var temperatureEnabled = false
    public var temperatureSource = TemperatureSource.chipAverage
    public var temperatureThreshold = 70.0
    public var temperatureSeconds = 30.0

    public var thermalEnabled = false
    public var thermalLevel = ThermalLevel.serious

    public var memoryEnabled = false
    public var memoryLevel = MemoryPressure.warning

    public var cpuEnabled = false
    /// Total CPU, 0...1.
    public var cpuThreshold = 0.9
    public var cpuSeconds = 120.0

    public init() {}

    public var anyEnabled: Bool { temperatureEnabled || thermalEnabled || memoryEnabled || cpuEnabled }

    /// Readings the enabled alerts need on every sample. Thermal state, memory and CPU are always read.
    public var sampleDetail: SampleDetail {
        temperatureEnabled ? .sensors : []
    }
}
