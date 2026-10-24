import Foundation

/// Ranks processes by CPU, memory and power between two scans.
public struct ProcessTracker: Sendable {
    struct Key: Hashable, Sendable {
        let pid: Int32
        let startTime: UInt64
    }

    /// A ranked process before its name is looked up.
    public struct Ranked: Sendable, Equatable {
        public var pid: Int32
        public var startTime: UInt64
        public var cpu: Double
        public var memoryBytes: UInt64
        public var watts: Double
    }

    public struct Rankings: Sendable, Equatable {
        public var byCPU: [Ranked]
        public var byMemory: [Ranked]
        public var byPower: [Ranked]
        public var hiddenCount: Int
    }

    private var previous: [Key: ProcessCounters] = [:]
    private var previousDate: Date?
    private let limit: Int

    public init(limit: Int = 5) {
        self.limit = limit
    }

    /// Returns `nil` for the first scan. Processes without a baseline (new, or a reused pid) are left out
    /// rather than shown at 0 %, and exited processes simply disappear.
    public mutating func update(_ scan: ProcessScan, at date: Date) -> Rankings? {
        defer {
            previous = Dictionary(scan.processes.map { (Key(pid: $0.pid, startTime: $0.startTime), $0) }, uniquingKeysWith: { _, new in new })
            previousDate = date
        }
        guard let previousDate else { return nil }
        let interval = date.timeIntervalSince(previousDate)
        guard interval > 0 else { return nil }

        let ranked = scan.processes.compactMap { current -> Ranked? in
            guard let before = previous[Key(pid: current.pid, startTime: current.startTime)] else { return nil }
            let cpu = Double(current.cpuNanoseconds &- before.cpuNanoseconds) / 1e9 / interval
            let watts = Double(current.energyNanojoules &- before.energyNanojoules) / 1e9 / interval
            // Counters only grow; a decrease means bad data, so the process is skipped for this interval.
            guard current.cpuNanoseconds >= before.cpuNanoseconds, current.energyNanojoules >= before.energyNanojoules else {
                return nil
            }
            return Ranked(pid: current.pid, startTime: current.startTime, cpu: cpu, memoryBytes: current.footprintBytes, watts: watts)
        }

        return Rankings(
            byCPU: top(ranked, by: \.cpu),
            byMemory: Array(ranked.sorted { $0.memoryBytes > $1.memoryBytes }.prefix(limit)),
            byPower: top(ranked, by: \.watts),
            hiddenCount: scan.hiddenCount
        )
    }

    private func top(_ ranked: [Ranked], by value: KeyPath<Ranked, Double>) -> [Ranked] {
        Array(ranked.filter { $0[keyPath: value] > 0 }.sorted { $0[keyPath: value] > $1[keyPath: value] }.prefix(limit))
    }
}
