import MacPulseCore

/// What the menu bar item shows, reduced from a snapshot.
struct MenuBarContent: Equatable {
    var options: MenuBarOptions
    var units: DisplayUnits
    /// Per-core load grouped for drawing.
    var coreGroups: [CoreGroup]?
    var cpuTotal: Double?
    /// Total CPU per sample, oldest first, for the Graph style.
    var cpuColumns: [Double]
    var memoryFraction: Double?
    /// Latest rates in bytes per second; `nil` when there is no reading.
    var upload: Double?
    var download: Double?
    /// Graph columns, oldest first, each as a fraction of its own half's peak; `nil` is an empty column.
    var uploadColumns: [Double?]
    var downloadColumns: [Double?]
    /// How many columns a full graph has (one per sample over a minute).
    var columnCapacity: Int
    var chipTemperature: Double?
    /// Fan 1, in rpm.
    var fanRPM: Double?
    /// Only when every component has a reading.
    var chipPower: Double?

    @MainActor
    init(store: MetricsStore, options: MenuBarOptions, units: DisplayUnits) {
        let snapshot = store.snapshot
        self.options = options
        self.units = units
        coreGroups = snapshot?.cpu.value.map { CoreGroup.grouping($0.perCore, kinds: store.machine.coreKinds) }
        cpuTotal = snapshot?.cpu.value?.total
        cpuColumns = store.cpuHistory.elements
        memoryFraction = snapshot?.memory.value?.usedFraction
        upload = snapshot?.network.value?.uploadBytesPerSecond
        download = snapshot?.network.value?.downloadBytesPerSecond
        uploadColumns = ThroughputScale.fractions(store.uploadHistory.elements)
        downloadColumns = ThroughputScale.fractions(store.downloadHistory.elements)
        columnCapacity = store.cpuHistory.capacity
        chipTemperature = options.extras.contains(.chipTemperature) ? snapshot?.sensors.chip.value?.average : nil
        fanRPM = options.extras.contains(.fanSpeed) ? snapshot?.sensors.fans.value?.first?.rpm : nil
        chipPower = options.extras.contains(.chipPower) ? snapshot?.power.total : nil
    }

    /// Fixed sample values for the Settings preview.
    init(previewWith options: MenuBarOptions, units: DisplayUnits, coreKinds: [CoreKind]) {
        let loads = [0.41, 0.35, 0.30, 0.28, 0.22, 0.19, 0.12, 0.09, 0.18, 0.14, 0.11, 0.16]
        let kinds = coreKinds.isEmpty ? Array(repeating: CoreKind.performance, count: 8) + Array(repeating: .efficiency, count: 4) : coreKinds
        self.options = options
        self.units = units
        coreGroups = CoreGroup.grouping(kinds.indices.map { loads[$0 % loads.count] }, kinds: kinds)
        cpuTotal = 0.23
        cpuColumns = [0.12, 0.15, 0.12, 0.25, 0.2, 0.38, 0.3, 0.33, 0.28, 0.23]
        memoryFraction = 0.58
        upload = 118_000
        download = 3_500_000
        uploadColumns = [0.2, 0.3, 0.6, 0.8, 0.4, 0.3, 0.2, 0.2, 0.4, 0.7, 0.5, 0.3, 0.2, 0.6, 0.8]
        downloadColumns = [0.1, 0.1, 0.3, 0.1, 0.1, 0.1, 0.5, 0.3, 0.1, 0.1, 0.1, 0.1, 0.7, 0.3, 0.1]
        columnCapacity = 15
        chipTemperature = 47
        fanRPM = 0
        chipPower = 2.8
    }

    var accessibilityLabel: String {
        var parts: [String] = []
        if options.cpu != .hidden {
            parts.append("CPU \(cpuTotal.map(MetricFormat.percent) ?? "unavailable")")
        }
        if options.memory != .hidden {
            parts.append("memory \(memoryFraction.map(MetricFormat.percent) ?? "unavailable")")
        }
        if options.network != .hidden {
            if let upload, let download {
                parts.append("upload \(units.throughput(upload)), download \(units.throughput(download))")
            } else {
                parts.append("network unavailable")
            }
        }
        if options.extras.contains(.chipTemperature) {
            parts.append("chip \(chipTemperature.map(units.temperature) ?? "unavailable")")
        }
        if options.extras.contains(.fanSpeed) {
            parts.append("fan \(fanRPM.map { $0 < 1 ? "off" : MetricFormat.rpm($0) } ?? "unavailable")")
        }
        if options.extras.contains(.chipPower) {
            parts.append("chip power \(chipPower.map(MetricFormat.watts) ?? "unavailable")")
        }
        return parts.joined(separator: ", ")
    }
}
