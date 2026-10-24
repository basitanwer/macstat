import Foundation

/// Per-process download and upload rates from two nettop samples, tracked connection by connection.
///
/// nettop's per-process totals cover only connections that are still open, so they fall when one closes. Tracking
/// each connection instead loses at most one interval of a closed connection's traffic. A connection seen for the
/// first time opened during the interval, so all of its bytes count. Transfers that open and close entirely between
/// two samples are missed.
public struct ConnectionTrafficTracker: Sendable {
    public struct Rate: Sendable, Equatable {
        public var pid: Int32
        /// nettop's (shortened) executable name, used when no better name can be looked up.
        public var name: String
        public var downloadBytesPerSecond: Double
        public var uploadBytesPerSecond: Double
    }

    private struct Key: Hashable {
        var pid: Int32
        var name: String
        var endpoints: String
    }

    private var previous: [Key: (bytesIn: UInt64, bytesOut: UInt64)] = [:]
    private var previousDate: Date?

    public init() {}

    /// Returns `nil` for the first sample and after a gap longer than `ThroughputTracker.maxInterval`.
    public mutating func update(_ processes: [NettopParser.Process], at date: Date) -> [Rate]? {
        var current: [Key: (bytesIn: UInt64, bytesOut: UInt64)] = [:]
        for process in processes {
            for connection in process.connections {
                current[Key(pid: process.pid, name: process.name, endpoints: connection.endpoints)] = (connection.bytesIn, connection.bytesOut)
            }
        }
        defer {
            previous = current
            previousDate = date
        }
        guard let previousDate else { return nil }
        let interval = date.timeIntervalSince(previousDate)
        guard interval > 0, interval <= ThroughputTracker.maxInterval else { return nil }

        var totals: [Int32: Rate] = [:]
        for (key, counts) in current {
            let before = previous[key] ?? (0, 0)
            // A decrease means a duplicate endpoint lost a socket; count only growth.
            let bytesIn = counts.bytesIn >= before.bytesIn ? counts.bytesIn - before.bytesIn : 0
            let bytesOut = counts.bytesOut >= before.bytesOut ? counts.bytesOut - before.bytesOut : 0
            var rate = totals[key.pid] ?? Rate(pid: key.pid, name: key.name, downloadBytesPerSecond: 0, uploadBytesPerSecond: 0)
            rate.downloadBytesPerSecond += Double(bytesIn) / interval
            rate.uploadBytesPerSecond += Double(bytesOut) / interval
            totals[key.pid] = rate
        }
        return totals.values.sorted { $0.pid < $1.pid }
    }

    public mutating func reset() {
        previous = [:]
        previousDate = nil
    }
}
