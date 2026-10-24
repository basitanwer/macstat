/// Scales a rate history for a graph half: each value as a fraction of the window's peak.
public enum ThroughputScale {
    /// Full scale never drops below this, so background chatter stays a flat line instead of filling the graph.
    public static let floorBytesPerSecond = 16_000.0

    /// `nil` entries (no reading for that sample) stay `nil` and are drawn as empty columns.
    public static func fractions(_ history: [Double?]) -> [Double?] {
        let peak = max(floorBytesPerSecond, history.compactMap { $0 }.max() ?? 0)
        return history.map { $0.map { min(max($0, 0) / peak, 1) } }
    }
}
