import Foundation

/// Ranks apps and services by CPU, memory and power between two scans, adding up the processes each is
/// responsible for (a browser and its helpers count as one).
public struct ProcessTracker: Sendable {
    struct Key: Hashable, Sendable {
        let pid: Int32
        let startTime: UInt64
    }

    /// An app or service with its processes' usage added up, before its name is looked up.
    public struct Ranked: Sendable, Equatable {
        /// The responsible process.
        public var pid: Int32
        /// Start time of the responsible process if it was readable, otherwise 0.
        public var startTime: UInt64
        public var processCount: Int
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

        var groups: [Int32: Ranked] = [:]
        for current in scan.processes {
            guard let before = previous[Key(pid: current.pid, startTime: current.startTime)],
                  // Counters only grow; a decrease means bad data, so the process is skipped for this interval.
                  current.cpuNanoseconds >= before.cpuNanoseconds, current.energyNanojoules >= before.energyNanojoules else { continue }
            var group = groups[current.responsiblePid]
                ?? Ranked(pid: current.responsiblePid, startTime: 0, processCount: 0, cpu: 0, memoryBytes: 0, watts: 0)
            group.processCount += 1
            group.cpu += Double(current.cpuNanoseconds - before.cpuNanoseconds) / 1e9 / interval
            group.watts += Double(current.energyNanojoules - before.energyNanojoules) / 1e9 / interval
            group.memoryBytes += current.footprintBytes
            if current.pid == current.responsiblePid { group.startTime = current.startTime }
            groups[current.responsiblePid] = group
        }
        let ranked = Array(groups.values)

        return Rankings(
            byCPU: top(ranked, by: \.cpu),
            byMemory: Array(ranked.sorted { ($0.memoryBytes, $1.pid) > ($1.memoryBytes, $0.pid) }.prefix(limit)),
            byPower: top(ranked, by: \.watts),
            hiddenCount: scan.hiddenCount
        )
    }

    private func top(_ ranked: [Ranked], by value: KeyPath<Ranked, Double>) -> [Ranked] {
        // Ties are broken by pid so the order doesn't shuffle between samples.
        Array(ranked.filter { $0[keyPath: value] > 0 }.sorted { ($0[keyPath: value], $1.pid) > ($1[keyPath: value], $0.pid) }.prefix(limit))
    }
}
