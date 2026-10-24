/// Converts two cumulative tick samples into utilisation for the interval between them.
public enum CPULoadCalculator {
    /// Returns `nil` when the samples cannot be compared (different core counts or no cores).
    public static func load(from previous: [CoreTicks], to current: [CoreTicks], kinds: [CoreKind]) -> CPULoad? {
        guard !current.isEmpty, previous.count == current.count else { return nil }

        var user: UInt64 = 0
        var system: UInt64 = 0
        var all: UInt64 = 0
        var perCore: [Double] = []
        perCore.reserveCapacity(current.count)
        var clusters: [CoreKind: (busy: UInt64, all: UInt64)] = [:]

        for (index, (before, after)) in zip(previous, current).enumerated() {
            let delta = TickDelta(from: before, to: after)
            user += delta.user
            system += delta.system
            all += delta.all
            perCore.append(fraction(delta.busy, of: delta.all))

            let kind = kinds.indices.contains(index) ? kinds[index] : .unknown
            clusters[kind, default: (0, 0)].busy += delta.busy
            clusters[kind, default: (0, 0)].all += delta.all
        }

        return CPULoad(
            user: fraction(user, of: all),
            system: fraction(system, of: all),
            perCore: perCore,
            performance: clusters[.performance].map { fraction($0.busy, of: $0.all) },
            efficiency: clusters[.efficiency].map { fraction($0.busy, of: $0.all) }
        )
    }

    private static func fraction(_ part: UInt64, of whole: UInt64) -> Double {
        whole == 0 ? 0 : Double(part) / Double(whole)
    }
}

/// Tick differences for one core. Counters are 32-bit and wrap, so subtraction wraps too.
private struct TickDelta {
    let user: UInt64
    let system: UInt64
    let idle: UInt64

    init(from before: CoreTicks, to after: CoreTicks) {
        user = UInt64(after.user &- before.user) + UInt64(after.nice &- before.nice)
        system = UInt64(after.system &- before.system)
        idle = UInt64(after.idle &- before.idle)
    }

    var busy: UInt64 { user + system }
    var all: UInt64 { busy + idle }
}
