import Foundation

/// Fixed, locale-independent formatting for compact readings.
public enum MetricFormat {
    public static func percent(_ fraction: Double) -> String {
        "\(Int((min(max(fraction, 0), 1) * 100).rounded()))%"
    }

    /// Binary gigabytes labelled "GB", matching Activity Monitor.
    public static func gigabytes(_ bytes: UInt64, decimals: Int = 1) -> String {
        String(format: "%.\(decimals)f GB", Double(bytes) / 1_073_741_824)
    }

    public static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        let days = minutes / 1440
        let hours = minutes % 1440 / 60
        if days > 0 { return "\(days) d \(hours) h" }
        if hours > 0 { return "\(hours) h \(minutes % 60) m" }
        return "\(minutes) m"
    }

    public static func loadAverage(_ load: LoadAverage) -> String {
        String(format: "%.2f · %.2f · %.2f", load.one, load.five, load.fifteen)
    }
}
