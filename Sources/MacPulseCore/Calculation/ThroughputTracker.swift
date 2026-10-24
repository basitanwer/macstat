import Foundation

/// Turns two readings of an interface's byte counters into upload and download rates.
public struct ThroughputTracker: Sendable {
    /// A longer gap between samples (sleep, a suspended process) starts a new baseline rather than
    /// averaging across it. Three times the slowest refresh interval.
    static let maxInterval: TimeInterval = 15

    static let collectingReason = "Collecting first sample"
    static let resetReason = "Interface counters were reset; collecting a new sample"

    private var previous: (counters: InterfaceCounters, date: Date)?

    public init() {}

    /// The baseline belongs to one interface (name and index), so a change of primary interface or a
    /// re-attached interface never produces a rate across two different counters.
    public mutating func update(_ counters: InterfaceCounters, at date: Date) -> Reading<NetworkThroughput> {
        defer { previous = (counters, date) }
        guard let previous, previous.counters.name == counters.name, previous.counters.index == counters.index else {
            return .unavailable(reason: Self.collectingReason)
        }
        let interval = date.timeIntervalSince(previous.date)
        guard interval > 0, interval <= Self.maxInterval else { return .unavailable(reason: Self.collectingReason) }
        guard counters.bytesIn >= previous.counters.bytesIn, counters.bytesOut >= previous.counters.bytesOut else {
            return .unavailable(reason: Self.resetReason)
        }
        return .value(NetworkThroughput(
            interface: counters.name,
            uploadBytesPerSecond: Double(counters.bytesOut - previous.counters.bytesOut) / interval,
            downloadBytesPerSecond: Double(counters.bytesIn - previous.counters.bytesIn) / interval
        ))
    }

    /// Forgets the baseline, e.g. while offline or after a read error.
    public mutating func reset() {
        previous = nil
    }
}
