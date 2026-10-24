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

    /// Two decimals below 1 W, so a small but real draw (an idle GPU at 0.02 W) doesn't read as zero.
    public static func watts(_ watts: Double) -> String {
        let value = max(0, watts)
        return String(format: value < 1 ? "%.2f W" : "%.1f W", value)
    }

    public static func celsius(_ celsius: Double) -> String {
        "\(Int(celsius.rounded()))°"
    }

    /// Whole RPM with a comma thousands separator, independent of locale.
    public static func rpm(_ rpm: Double) -> String {
        let digits = String(Int(max(0, rpm).rounded()))
        var grouped = ""
        for (offset, digit) in digits.enumerated() {
            if offset > 0, (digits.count - offset) % 3 == 0 { grouped.append(",") }
            grouped.append(digit)
        }
        return grouped + " rpm"
    }

    /// Process CPU with one decimal, where 100% is one core (Activity Monitor's convention).
    public static func processCPU(_ fraction: Double) -> String {
        String(format: "%.1f%%", max(0, fraction) * 100)
    }

    /// Megabytes below 1 GB, otherwise gigabytes (binary units, as in Activity Monitor).
    public static func bytes(_ bytes: UInt64) -> String {
        bytes < 1_073_741_824 ? String(format: "%.0f MB", Double(bytes) / 1_048_576) : gigabytes(bytes)
    }

    public static func loadAverage(_ load: LoadAverage) -> String {
        String(format: "%.2f · %.2f · %.2f", load.one, load.five, load.fifteen)
    }
}
