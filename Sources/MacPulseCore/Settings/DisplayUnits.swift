import Foundation

public enum TemperatureUnit: String, Sendable, CaseIterable {
    case celsius
    case fahrenheit
}

/// Network rates in bytes (KB/s, MB/s) or bits (Mbps), as the user chose.
public enum ThroughputUnit: String, Sendable, CaseIterable {
    case bytes
    case bits
}

/// Formats temperatures and network rates in the user's units. Readings stay in °C and bytes per second internally.
public struct DisplayUnits: Sendable, Equatable {
    public var temperature: TemperatureUnit
    public var throughput: ThroughputUnit

    public init(temperature: TemperatureUnit = .celsius, throughput: ThroughputUnit = .bytes) {
        self.temperature = temperature
        self.throughput = throughput
    }

    /// Whole degrees with a bare degree sign, like the popover's tiles.
    public func temperature(_ celsius: Double) -> String {
        "\(Int(degrees(celsius).rounded()))°"
    }

    /// The value on the chosen scale, for charts and thresholds.
    public func degrees(_ celsius: Double) -> Double {
        switch temperature {
        case .celsius: celsius
        case .fahrenheit: celsius * 9 / 5 + 32
        }
    }

    public func celsius(fromDegrees degrees: Double) -> Double {
        switch temperature {
        case .celsius: degrees
        case .fahrenheit: (degrees - 32) * 5 / 9
        }
    }

    public var temperatureSymbol: String {
        switch temperature {
        case .celsius: "°C"
        case .fahrenheit: "°F"
        }
    }

    public func throughput(_ bytesPerSecond: Double) -> String {
        switch throughput {
        case .bytes: MetricFormat.throughput(bytesPerSecond)
        case .bits: MetricFormat.bitRate(bytesPerSecond)
        }
    }

    /// The widest text `throughput` can produce, for fixed-width layouts.
    public var widestThroughputSamples: [String] {
        switch throughput {
        case .bytes: ["999 KB/s", "9.9 MB/s", "999 MB/s", "9.9 GB/s"]
        case .bits: ["<0.1 Mbps", "9.9 Mbps", "999 Mbps", "9.9 Gbps"]
        }
    }
}
