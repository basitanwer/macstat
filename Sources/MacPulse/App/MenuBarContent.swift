import MacPulseCore

/// What the menu bar item shows, reduced from a snapshot.
struct MenuBarContent: Equatable {
    /// Per-core load grouped for drawing.
    var coreGroups: [CoreGroup]?
    var memoryFraction: Double?
    /// Latest rates in bytes per second; `nil` when there is no reading.
    var upload: Double?
    var download: Double?
    /// Graph columns, oldest first, each as a fraction of its own half's peak; `nil` is an empty column.
    var uploadColumns: [Double?]
    var downloadColumns: [Double?]
    private var cpuTotal: Double?

    @MainActor
    init(store: MetricsStore) {
        let snapshot = store.snapshot
        coreGroups = snapshot?.cpu.value.map { CoreGroup.grouping($0.perCore, kinds: store.machine.coreKinds) }
        memoryFraction = snapshot?.memory.value?.usedFraction
        cpuTotal = snapshot?.cpu.value?.total
        upload = snapshot?.network.value?.uploadBytesPerSecond
        download = snapshot?.network.value?.downloadBytesPerSecond
        uploadColumns = ThroughputScale.fractions(store.uploadHistory.elements)
        downloadColumns = ThroughputScale.fractions(store.downloadHistory.elements)
    }

    var accessibilityLabel: String {
        let cpu = cpuTotal.map(MetricFormat.percent) ?? "unavailable"
        let memory = memoryFraction.map(MetricFormat.percent) ?? "unavailable"
        guard let upload, let download else { return "CPU \(cpu), memory \(memory), network unavailable" }
        return "CPU \(cpu), memory \(memory), upload \(MetricFormat.throughput(upload)), download \(MetricFormat.throughput(download))"
    }
}
