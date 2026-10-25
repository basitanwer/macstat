import MacPulseCore
import SwiftUI

/// The few current readings the charts show beside their history.
struct DashboardContext: Equatable, Sendable {
    var totalMemory: UInt64?
    var pressure: MemoryPressure?
    var interface: String?
    var fanLimit: Double?
    var interval: Duration

    init(snapshot: SystemSnapshot?, machine: MachineInfo, interval: Duration) {
        totalMemory = machine.physicalMemory ?? snapshot?.memory.value?.total
        pressure = snapshot?.memory.value?.pressure
        interface = snapshot?.network.value?.interface
        fanLimit = snapshot?.sensors.fans.value?.compactMap(\.maximumRPM).max()
        self.interval = interval
    }
}

/// Summary tiles and the six history charts, in the popover's order. Hovering any chart moves every crosshair.
/// Equatable, so the charts redraw only when their tracks, the hover or the units change, not on every sample.
struct DashboardChartsView: View, Equatable {
    let tracks: DashboardTracks
    let range: HistoryRange
    let context: DashboardContext
    let units: DisplayUnits
    /// The hover time when this view was made, for comparing; the binding moves it.
    let hoverDate: Date?
    @Binding var hover: Date?

    init(tracks: DashboardTracks, range: HistoryRange, context: DashboardContext, units: DisplayUnits, hover: Binding<Date?>) {
        self.tracks = tracks
        self.range = range
        self.context = context
        self.units = units
        hoverDate = hover.wrappedValue
        _hover = hover
    }

    nonisolated static func == (lhs: DashboardChartsView, rhs: DashboardChartsView) -> Bool {
        lhs.tracks == rhs.tracks && lhs.range == rhs.range && lhs.context == rhs.context && lhs.units == rhs.units
            && lhs.hoverDate == rhs.hoverDate
    }

    private static let powermetricsReason =
        "CPU, memory and Neural Engine power need powermetrics, which runs only while the popover's System page or this window is open"

    private var end: Date { tracks.window.end }
    private var totalGB: Double { Double(context.totalMemory ?? 0) / 1_073_741_824 }
    private var memoryGB: ChartTrack { tracks.memoryUsed.mapValues { $0 / 1_073_741_824 } }
    private var chipDegrees: ChartTrack { tracks.chipTemperature.mapValues(units.degrees) }
    private var performanceDegrees: ChartTrack { tracks.hottestPerformanceCore.mapValues(units.degrees) }
    private var rangeName: String { range == .hour ? "hour" : "24 h" }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SummaryTiles(tiles: tiles)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                cpuCard
                memoryCard
                powerCard
                temperatureCard
                networkCard
                fansCard
            }
            Text(hint).font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }

    // MARK: Tiles

    private var tiles: [SummaryTile] {
        let cpu = tracks.cpu.current(at: hover, windowEnd: end)
        let memory = memoryGB.current(at: hover, windowEnd: end)
        let chip = chipDegrees.current(at: hover, windowEnd: end)
        let download = tracks.download.current(at: hover, windowEnd: end)
        let upload = tracks.upload.current(at: hover, windowEnd: end)
        let fan = tracks.fans.first?.current(at: hover, windowEnd: end)
        let downloadText = download.value.map(units.throughput)?.split(separator: " ", maxSplits: 1).map(String.init)
        return [
            SummaryTile(title: "CPU", value: cpu.map { "\(Int($0.rounded()))" }, unit: "%",
                        detail: "avg \(percent(tracks.cpu.average)) · peak \(percent(tracks.cpu.peak))"),
            SummaryTile(title: "Memory", value: memory.map { String(format: "%.1f", $0) }, unit: " / \(Int(totalGB.rounded())) GB",
                        detail: "peak \(memoryGB.peak.map { String(format: "%.1f GB", $0) } ?? "—")"),
            SummaryTile(title: "Chip power", value: chipPower.map { String(format: "%.1f", $0) }, unit: " W",
                        detail: "CPU peak \(tracks.power[.cpu]?.peak.map(MetricFormat.watts) ?? "—")"),
            SummaryTile(title: "Chip temp", value: chip.map { "\(Int($0.rounded()))" }, unit: "°",
                        detail: "peak \(degrees(chipDegrees.peak)) · P-cores \(degrees(performanceDegrees.peak))"),
            SummaryTile(title: "Network", value: download.map { _ in downloadText?.first ?? "" }, unit: " \(downloadText?.last ?? "") ↓",
                        detail: "↑ \(upload.value.map(units.throughput) ?? "—")"),
            SummaryTile(title: "Fans", value: fan?.map { $0 < 1 ? "Off" : MetricFormat.rpmDigits($0) }
                            ?? .unavailable(reason: "No fans reported"),
                        unit: fan?.value.map { $0 < 1 ? "" : " rpm" } ?? "",
                        detail: tracks.fans.first?.peak.map { $0 < 1 ? "stayed off" : "peak \(MetricFormat.rpm($0))" } ?? "peak —"),
        ]
    }

    /// All four components, or the reason one is missing; never a partial sum.
    private var chipPower: Reading<Double> {
        PowerComponent.allCases.reduce(Reading.value(0)) { sum, component in
            let watts = tracks.power[component]?.current(at: hover, windowEnd: end) ?? .unavailable(reason: "Not measured")
            return sum.flatMap { total in watts.map { total + $0 } }
        }
    }

    // MARK: Cards

    private var cpuCard: some View {
        ChartCard(title: "CPU") {
            ReadingText(tracks.cpu.current(at: hover, windowEnd: end)) { "\(Int($0.rounded()))%" }
            Text(" · \(rangeName) avg \(percent(tracks.cpu.average))")
        } chart: {
            HistoryChart(lines: [ChartLine(name: "CPU", color: SeriesColor.cpu, track: tracks.cpu)], fillsArea: true,
                         yDomain: 0...100, yTicks: [(0, "0%"), (50, "50%"), (100, "100%")], window: tracks.window, hover: $hover)
        } legend: {
            EmptyView()
        }
    }

    private var memoryCard: some View {
        let top = max(totalGB, memoryGB.peak ?? 0, 1)
        return ChartCard(title: "Memory used") {
            ReadingText(memoryGB.current(at: hover, windowEnd: end)) { String(format: "%.1f GB", $0) }
            Text(" of \(Int(totalGB.rounded())) GB")
            if let pressure = context.pressure {
                Text(" · pressure ")
                Text(pressure.rawValue).fontWeight(.semibold).foregroundStyle(pressure == .normal ? .statusGreen : pressure == .warning ? .statusOrange : .red)
            }
        } chart: {
            HistoryChart(lines: [ChartLine(name: "Memory", color: SeriesColor.cpu, track: memoryGB)], fillsArea: true,
                         yDomain: 0...top, yTicks: [(0, "0"), (top / 2, "\(Int((top / 2).rounded())) GB"), (top, "\(Int(top.rounded())) GB")],
                         window: tracks.window, hover: $hover)
        } legend: {
            EmptyView()
        }
    }

    private var powerCard: some View {
        let components: [(PowerComponent, String)] = [(.cpu, "CPU"), (.gpu, "GPU"), (.memory, "Memory"), (.neuralEngine, "Neural Engine")]
        let peak = components.compactMap { tracks.power[$0.0]?.peak }.max() ?? 0
        let top = max(5, (peak / 5).rounded(.up) * 5)
        return ChartCard(title: "Chip power") {
            Text("CPU ")
            ReadingText(tracks.power[.cpu]?.current(at: hover, windowEnd: end) ?? .unavailable(reason: Self.powermetricsReason), format: MetricFormat.watts)
            Text(" · GPU ")
            ReadingText(tracks.power[.gpu]?.current(at: hover, windowEnd: end) ?? .unavailable(reason: "Not measured"), format: MetricFormat.watts)
        } chart: {
            HistoryChart(
                lines: components.compactMap { component, name in
                    tracks.power[component].map { ChartLine(name: name, color: SeriesColor.power(component), track: $0) }
                },
                yDomain: 0...top, yTicks: [0, top / 2, top].map { ($0, Self.wattsTick($0)) },
                window: tracks.window, hover: $hover
            )
        } legend: {
            ForEach(components, id: \.1) { component, name in ChartLegendItem(color: SeriesColor.power(component), label: name) }
            ChartLegendItem(color: nil, label: "not measured")
        }
    }

    private var temperatureCard: some View {
        let low = units.degrees(30)
        let high = max(units.degrees(90), (performanceDegrees.peak ?? 0) + 2, (chipDegrees.peak ?? 0) + 2)
        let warm = units.degrees(TemperatureLevel.warmFrom)
        let hot = units.degrees(TemperatureLevel.hotFrom)
        return ChartCard(title: "Temperature") {
            Text("Chip ")
            ReadingText(chipDegrees.current(at: hover, windowEnd: end)) { "\(Int($0.rounded()))°" }
            Text(" · P-cores ")
            ReadingText(performanceDegrees.current(at: hover, windowEnd: end)) { "\(Int($0.rounded()))°" }
        } chart: {
            HistoryChart(
                lines: [ChartLine(name: "Chip average", color: SeriesColor.cpu, track: chipDegrees),
                        ChartLine(name: "Hottest P-core", color: SeriesColor.neuralEngine, track: performanceDegrees)],
                yDomain: low...high,
                yTicks: [low, (low + high) / 2, high].map { ($0, "\(Int($0.rounded()))°") },
                rules: [ChartRule(value: warm, label: "\(Int(warm.rounded()))° warm", color: .statusOrange),
                        ChartRule(value: hot, label: "\(Int(hot.rounded()))° hot", color: .red)],
                window: tracks.window, hover: $hover
            )
        } legend: {
            ChartLegendItem(color: SeriesColor.cpu, label: "Chip average")
            ChartLegendItem(color: SeriesColor.neuralEngine, label: "Hottest P-core (only while busy)")
        }
    }

    private var networkCard: some View {
        let interface = context.interface
        return ChartCard(title: interface.map { "Network · \($0)" } ?? "Network") {
            Text("↑ ")
            ReadingText(tracks.upload.current(at: hover, windowEnd: end), format: units.throughput)
            Text(" · ")
            Text("↓ ").foregroundStyle(.red)
            ReadingText(tracks.download.current(at: hover, windowEnd: end), format: units.throughput)
        } chart: {
            NetworkHistoryChart(upload: tracks.upload, download: tracks.download, window: tracks.window, hover: $hover)
        } legend: {
            ChartLegendItem(color: .primary, label: "Upload (own scale)", square: true)
            ChartLegendItem(color: .red, label: "Download (own scale)", square: true)
        }
    }

    private var fansCard: some View {
        let colors = [SeriesColor.cpu, SeriesColor.memory]
        let limit = context.fanLimit ?? 6_000
        // Whole thousands, so the ticks read 3,000 and 6,000 rather than the fans' odd limits.
        let top = (max(limit, tracks.fans.compactMap(\.peak).max() ?? 0, 1_000) / 1_000).rounded(.up) * 1_000
        return ChartCard(title: "Fans") {
            if tracks.fans.isEmpty {
                Text("—").help("No fan readings in this range")
            }
            ForEach(Array(tracks.fans.enumerated()), id: \.offset) { index, track in
                Text(index == 0 ? "Fan \(index + 1) " : " · Fan \(index + 1) ")
                ReadingText(track.current(at: hover, windowEnd: end)) { $0 < 1 ? "Off" : MetricFormat.rpm($0) }
            }
        } chart: {
            HistoryChart(
                lines: tracks.fans.enumerated().map { index, track in
                    ChartLine(name: "Fan \(index + 1)", color: colors[index % colors.count], track: track)
                },
                yDomain: 0...top,
                yTicks: [(0, "Off"), (top / 2, MetricFormat.rpmDigits(top / 2)),
                         (top, MetricFormat.rpmDigits(top))],
                window: tracks.window, hover: $hover
            )
        } legend: {
            ForEach(Array(tracks.fans.indices), id: \.self) { index in
                ChartLegendItem(color: colors[index % colors.count], label: "Fan \(index + 1)")
            }
        }
    }

    private var hint: String {
        let seconds = Int(context.interval.components.seconds)
        let range = self.range == .hour
            ? "Every sample from the last hour (\(seconds) s); temperatures, fans and GPU power once a minute unless the popover or this window was open."
            : "1-minute averages. Temperatures, fans and GPU power come from the once-a-minute background sample."
        return range + " Hatched areas weren't measured; hover the chart for the reason."
    }

    private static func wattsTick(_ watts: Double) -> String {
        watts == watts.rounded() ? "\(Int(watts)) W" : String(format: "%.1f W", watts)
    }

    private func percent(_ value: Double?) -> String {
        value.map { "\(Int($0.rounded()))%" } ?? "—"
    }

    private func degrees(_ value: Double?) -> String {
        value.map { "\(Int($0.rounded()))°" } ?? "—"
    }
}
