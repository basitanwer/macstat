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

/// Where a power reading came from, shown in tooltips.
public enum PowerSource: Sendable, Equatable {
    /// IOReport energy counters (undocumented, no admin rights needed).
    case ioReport
    /// Apple's `powermetrics`, run through the user's optional sudo rule.
    case powermetrics
}

/// Average power per component over the last interval in which its counter advanced.
public struct ChipPower: Sendable, Equatable {
    public var watts: [PowerComponent: Reading<Double>]
    public var sources: [PowerComponent: PowerSource]

    public init(watts: [PowerComponent: Reading<Double>], sources: [PowerComponent: PowerSource] = [:]) {
        self.watts = watts
        self.sources = sources
    }

    /// Replaces readings with fresher privileged values where `sample` has them.
    public func overriding(with sample: PowermetricsSample) -> ChipPower {
        var merged = self
        for (component, value) in sample.watts {
            merged.watts[component] = .value(value)
            merged.sources[component] = .powermetrics
        }
        return merged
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
