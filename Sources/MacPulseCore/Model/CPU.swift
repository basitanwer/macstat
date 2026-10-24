public enum CoreKind: Sendable, Hashable {
    case performance
    case efficiency
    case unknown
}

/// Cumulative scheduler ticks for one logical CPU, as reported by `host_processor_info`.
public struct CoreTicks: Sendable, Equatable {
    public var user: UInt32
    public var system: UInt32
    public var idle: UInt32
    public var nice: UInt32

    public init(user: UInt32, system: UInt32, idle: UInt32, nice: UInt32) {
        self.user = user
        self.system = system
        self.idle = idle
        self.nice = nice
    }
}

/// CPU utilisation over one sampling interval. Fractions are in 0...1.
public struct CPULoad: Sendable, Equatable {
    public var user: Double
    public var system: Double
    public var perCore: [Double]
    public var performance: Double?
    public var efficiency: Double?

    public var total: Double { min(1, user + system) }

    public init(user: Double, system: Double, perCore: [Double], performance: Double?, efficiency: Double?) {
        self.user = user
        self.system = system
        self.perCore = perCore
        self.performance = performance
        self.efficiency = efficiency
    }
}

public struct LoadAverage: Sendable, Equatable {
    public var one: Double
    public var five: Double
    public var fifteen: Double

    public init(one: Double, five: Double, fifteen: Double) {
        self.one = one
        self.five = five
        self.fifteen = fifteen
    }
}
