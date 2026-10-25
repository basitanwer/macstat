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

    /// Whole RPM with a comma thousands separator, independent of locale.
    public static func rpm(_ rpm: Double) -> String {
        rpmDigits(rpm) + " rpm"
    }

    /// `rpm` without the unit, for compact labels.
    public static func rpmDigits(_ rpm: Double) -> String {
        let digits = String(Int(max(0, rpm).rounded()))
        var grouped = ""
        for (offset, digit) in digits.enumerated() {
            if offset > 0, (digits.count - offset) % 3 == 0 { grouped.append(",") }
            grouped.append(digit)
        }
        return grouped
    }

    /// Process CPU with one decimal, where 100% is one core (Activity Monitor's convention).
    public static func processCPU(_ fraction: Double) -> String {
        String(format: "%.1f%%", max(0, fraction) * 100)
    }

    /// Megabytes below 1 GB, otherwise gigabytes (binary units, as in Activity Monitor).
    public static func bytes(_ bytes: UInt64) -> String {
        bytes < 1_073_741_824 ? String(format: "%.0f MB", Double(bytes) / 1_048_576) : gigabytes(bytes)
    }

    /// Network rate in decimal units (1 KB = 1,000 bytes), unlike the binary memory formats: KB/s below
    /// 1 MB/s, one decimal below 10 MB/s. A little traffic reads "<1 KB/s", so it isn't mistaken for none.
    public static func throughput(_ bytesPerSecond: Double) -> String {
        let value = max(0, bytesPerSecond)
        if value > 0, value < 500 { return "<1 KB/s" }
        if value < 999_500 { return "\(Int((value / 1_000).rounded())) KB/s" }
        if value < 9_950_000 { return String(format: "%.1f MB/s", value / 1_000_000) }
        if value < 999_500_000 { return String(format: "%.0f MB/s", value / 1_000_000) }
        return String(format: "%.1f GB/s", value / 1_000_000_000)
    }

    /// Network rate in decimal megabits per second, the unit ISPs quote. A little traffic reads "<0.1 Mbps".
    public static func bitRate(_ bytesPerSecond: Double) -> String {
        let megabits = max(0, bytesPerSecond) * 8 / 1_000_000
        if megabits > 0, megabits < 0.05 { return "<0.1 Mbps" }
        if megabits < 9.95 { return String(format: "%.1f Mbps", megabits) }
        if megabits < 999.5 { return String(format: "%.0f Mbps", megabits) }
        return String(format: "%.1f Gbps", megabits / 1_000)
    }

    public static func loadAverage(_ load: LoadAverage) -> String {
        String(format: "%.2f · %.2f · %.2f", load.one, load.five, load.fifteen)
    }
}
