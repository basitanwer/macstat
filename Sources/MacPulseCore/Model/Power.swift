/// A part of the chip with its own energy counter.
public enum PowerComponent: Sendable, Hashable, CaseIterable {
    case cpu
    case gpu
    case neuralEngine
    case memory
}

/// Cumulative energy per component in nanojoules, as read from the hardware counters.
public struct EnergyCounters: Sendable, Equatable {
    public var nanojoules: [PowerComponent: Int64]

    public init(nanojoules: [PowerComponent: Int64]) {
        self.nanojoules = nanojoules
    }
}

/// Average power per component over the last interval in which its counter advanced.
public struct ChipPower: Sendable, Equatable {
    public var watts: [PowerComponent: Reading<Double>]

    public init(watts: [PowerComponent: Reading<Double>]) {
        self.watts = watts
    }

    public subscript(component: PowerComponent) -> Reading<Double> {
        watts[component] ?? .unavailable(reason: "Not measured")
    }

    /// Sum of all components, only when every component has a reading.
    public var total: Double? {
        PowerComponent.allCases.reduce(0.0) { sum, component in
            guard let sum, let watts = self[component].value else { return nil }
            return sum + watts
        }
    }

    public static func unavailable(_ reason: String) -> ChipPower {
        ChipPower(watts: Dictionary(uniqueKeysWithValues: PowerComponent.allCases.map { ($0, .unavailable(reason: reason)) }))
    }
}
