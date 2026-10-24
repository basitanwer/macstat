/// Hottest and average reading across a group of temperature sensors, in °C.
public struct TemperatureSummary: Sendable, Equatable {
    public var maximum: Double
    public var average: Double
    public var sensorCount: Int

    public init(maximum: Double, average: Double, sensorCount: Int) {
        self.maximum = maximum
        self.average = average
        self.sensorCount = sensorCount
    }

    /// A running die is warmer than the ~29 °C battery and SSD sensors; idle performance-core sensors
    /// report placeholders of 0–8.4 °C.
    public static let plausible: ClosedRange<Double> = 20...110

    /// Summarises plausible values only. Returns `nil` when none remain.
    public static func summarising(_ celsius: [Double]) -> TemperatureSummary? {
        let valid = celsius.filter { plausible.contains($0) }
        guard let maximum = valid.max() else { return nil }
        return TemperatureSummary(maximum: maximum, average: valid.reduce(0, +) / Double(valid.count), sensorCount: valid.count)
    }
}

/// How worrying a chip temperature is, using the owner's experience on this Mac:
/// fans should be at full speed from 60 °C, and the machine stalls from 70 °C.
public enum TemperatureLevel: Sendable, Equatable {
    case normal
    case warm
    case hot

    public static let warmFrom = 60.0
    public static let hotFrom = 70.0

    public init(celsius: Double) {
        switch celsius {
        case Self.hotFrom...: self = .hot
        case Self.warmFrom...: self = .warm
        default: self = .normal
        }
    }
}

/// A family of SMC temperature keys that MacPulse reads.
public enum SensorGroup: Sendable, Equatable, CaseIterable {
    /// `Tp*`: performance-core die sensors. Only report while those cores are busy.
    case performanceCores
    /// `Te*`: die sensors that report at idle and follow load; Apple doesn't document where they are.
    case otherDie
    /// `Tg*`: GPU die sensors.
    case gpu
}

public struct SensorValue: Sendable, Equatable {
    public var key: String
    public var celsius: Double

    public init(key: String, celsius: Double) {
        self.key = key
        self.celsius = celsius
    }
}

/// Plausible current values of one sensor group, for the expandable sensor list.
public struct SensorGroupReading: Sendable, Equatable {
    public var group: SensorGroup
    public var values: [SensorValue]

    public init(group: SensorGroup, values: [SensorValue]) {
        self.group = group
        self.values = values
    }

    public var summary: TemperatureSummary? {
        TemperatureSummary.summarising(values.map(\.celsius))
    }
}

public struct Fan: Sendable, Equatable {
    /// Zero-based SMC fan index. Apple doesn't expose which fan is left or right.
    public var index: Int
    public var rpm: Double
    public var minimumRPM: Double?
    public var maximumRPM: Double?

    public init(index: Int, rpm: Double, minimumRPM: Double?, maximumRPM: Double?) {
        self.index = index
        self.rpm = rpm
        self.minimumRPM = minimumRPM
        self.maximumRPM = maximumRPM
    }

    /// Apple Silicon stops the fans completely at low load.
    public var isOff: Bool { rpm < 1 }
}

public struct SensorReadings: Sendable, Equatable {
    /// The always-reporting die sensors (GPU and other die). Performance-core sensors are left out so the
    /// number doesn't jump when those cores wake and their warmer sensors start reporting.
    public var chip: Reading<TemperatureSummary>
    /// Performance-core sensors only.
    public var cpu: Reading<TemperatureSummary>
    public var gpu: Reading<TemperatureSummary>
    public var groups: [SensorGroupReading]
    public var fans: Reading<[Fan]>

    public init(
        chip: Reading<TemperatureSummary>, cpu: Reading<TemperatureSummary>, gpu: Reading<TemperatureSummary>,
        groups: [SensorGroupReading], fans: Reading<[Fan]>
    ) {
        self.chip = chip
        self.cpu = cpu
        self.gpu = gpu
        self.groups = groups
        self.fans = fans
    }

    public static let performanceCoresIdleReason =
        "The performance-core sensors aren't reporting right now. On this Mac they only report while those cores are busy."

    public static func unavailable(_ reason: String) -> SensorReadings {
        SensorReadings(
            chip: .unavailable(reason: reason), cpu: .unavailable(reason: reason), gpu: .unavailable(reason: reason),
            groups: [], fans: .unavailable(reason: reason)
        )
    }
}
