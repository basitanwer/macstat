import Foundation

/// Turns cumulative energy counters into watts, trusting a counter only while it keeps advancing.
///
/// Components share a "liveness" counter when they come from the same driver: CPU energy is never
/// legitimately flat, so when it stops changing, the neural engine and memory counters from the same
/// power manager are treated as stale too. On macOS 27 these counters stay frozen for this app and jump
/// only occasionally, so a jump after a long pause is discarded rather than shown as a spike. The first change after
/// a new baseline is discarded too: the baseline may have been taken while the counter was frozen (before
/// `powermetrics` woke it), so that change can hold energy from long before the baseline.
public struct EnergyTracker: Sendable {
    struct Group: Sendable {
        let liveness: PowerComponent
        let members: [PowerComponent]
    }

    static let groups = [
        Group(liveness: .cpu, members: [.cpu, .neuralEngine, .memory]),
        Group(liveness: .gpu, members: [.gpu]),
    ]

    static let minimumWindow: TimeInterval = 0.9

    private let staleAfter: TimeInterval
    private var baselines: [PowerComponent: Int64] = [:]
    private var lastChange: [PowerComponent: Date] = [:]
    private var lastReadings: [PowerComponent: Reading<Double>] = [:]
    /// Liveness counters seen changing since their baseline, so `lastChange` is a real change time.
    private var confirmed: Set<PowerComponent> = []

    public init(staleAfter: TimeInterval = 10) {
        self.staleAfter = staleAfter
    }

    var frozenReason: String {
        "macOS hasn't updated this energy counter in the last \(Int(staleAfter)) seconds."
    }

    public mutating func update(_ counters: EnergyCounters, at date: Date) -> ChipPower {
        var watts: [PowerComponent: Reading<Double>] = [:]
        for group in Self.groups {
            for (component, reading) in update(group, counters: counters, at: date) {
                watts[component] = reading
            }
        }
        return ChipPower(watts: watts, sources: watts.compactMapValues { $0.value == nil ? nil : .ioReport })
    }

    private mutating func update(_ group: Group, counters: EnergyCounters, at date: Date) -> [(PowerComponent, Reading<Double>)] {
        guard let key = counters.nanojoules[group.liveness] else {
            return group.members.map { ($0, .unavailable(reason: "Not reported by this Mac")) }
        }
        guard let previousKey = baselines[group.liveness], let changedAt = lastChange[group.liveness] else {
            rebase(group, counters: counters, at: date)
            return group.members.map { ($0, .unavailable(reason: "Collecting first sample")) }
        }

        if key == previousKey {
            let stale = date.timeIntervalSince(changedAt) > staleAfter
            return group.members.map { component in
                (component, stale ? .unavailable(reason: frozenReason) : lastReadings[component] ?? .unavailable(reason: "Collecting first sample"))
            }
        }

        let window = date.timeIntervalSince(changedAt)
        // The counters advance in steps of about a second, so a much shorter window can turn one step into a
        // spike (0.2 J over 0.01 s reads as 20 W). Keep the baseline and wait for a longer window.
        if window >= 0, window < Self.minimumWindow {
            return group.members.map { ($0, lastReadings[$0] ?? .unavailable(reason: "Collecting first sample")) }
        }
        defer { rebase(group, counters: counters, at: date) }
        guard key > previousKey else {
            confirmed.insert(group.liveness)
            return markAll(group, .unavailable(reason: "Energy counter reset"))
        }
        guard window > 0, window <= staleAfter else {
            confirmed.insert(group.liveness)
            return markAll(group, .unavailable(reason: frozenReason))
        }
        guard confirmed.contains(group.liveness) else {
            confirmed.insert(group.liveness)
            return markAll(group, .unavailable(reason: "Collecting first sample"))
        }

        return group.members.map { component in
            let reading: Reading<Double>
            if let value = counters.nanojoules[component], let baseline = baselines[component], value >= baseline {
                reading = .value(Double(value - baseline) / 1e9 / window)
            } else if counters.nanojoules[component] == nil {
                reading = .unavailable(reason: "Not reported by this Mac")
            } else {
                reading = .unavailable(reason: "Collecting first sample")
            }
            lastReadings[component] = reading
            return (component, reading)
        }
    }

    /// Records the same reading for every member, so a flat counter afterwards repeats it instead of an older value.
    private mutating func markAll(_ group: Group, _ reading: Reading<Double>) -> [(PowerComponent, Reading<Double>)] {
        group.members.map { component in
            lastReadings[component] = reading
            return (component, reading)
        }
    }

    private mutating func rebase(_ group: Group, counters: EnergyCounters, at date: Date) {
        for component in group.members {
            baselines[component] = counters.nanojoules[component]
        }
        lastChange[group.liveness] = date
    }
}
