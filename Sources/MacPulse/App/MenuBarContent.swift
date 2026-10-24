import MacPulseCore

/// What the menu bar item shows, reduced from a snapshot.
struct MenuBarContent: Equatable {
    /// Per-core load grouped for drawing.
    var coreGroups: [CoreGroup]?
    var memoryFraction: Double?
    private var cpuTotal: Double?

    init(snapshot: SystemSnapshot?, coreKinds: [CoreKind]) {
        coreGroups = snapshot?.cpu.value.map { CoreGroup.grouping($0.perCore, kinds: coreKinds) }
        memoryFraction = snapshot?.memory.value?.usedFraction
        cpuTotal = snapshot?.cpu.value?.total
    }

    var accessibilityLabel: String {
        let cpu = cpuTotal.map(MetricFormat.percent) ?? "unavailable"
        let memory = memoryFraction.map(MetricFormat.percent) ?? "unavailable"
        return "CPU \(cpu), memory \(memory)"
    }
}
