import Charts
import MacPulseCore
import SwiftUI

/// The menu bar's mirrored look over time: upload above the line, download below in red, each half on its own scale.
struct NetworkHistoryChart: View {
    let upload: ChartTrack
    let download: ChartTrack
    let window: DateInterval
    @Binding var hover: Date?
    @Environment(\.units) private var units
    @Environment(\.colorScheme) private var colorScheme

    /// The same floor as the menu bar graph, so a quiet network doesn't fill the chart.
    private static let floor = 16_000.0

    private var uploadPeak: Double { max(Self.floor, upload.peak ?? 0) }
    private var downloadPeak: Double { max(Self.floor, download.peak ?? 0) }

    var body: some View {
        Chart {
            ForEach(Array(download.gaps.enumerated()), id: \.offset) { _, gap in
                RectangleMark(xStart: .value("Start", gap.start), xEnd: .value("End", gap.end), yStart: .value("Bottom", -1), yEnd: .value("Top", 1))
                    .foregroundStyle(Hatch.paint(dark: colorScheme == .dark))
            }
            ForEach(upload.points, id: \.date) { point in
                RectangleMark(xStart: .value("Start", point.date.addingTimeInterval(-upload.bucketWidth / 2)),
                              xEnd: .value("End", point.date.addingTimeInterval(upload.bucketWidth / 2)),
                              yStart: .value("Base", 0), yEnd: .value("Upload", max(0.01, point.value / uploadPeak)))
                    .foregroundStyle(Color(nsColor: .labelColor))
            }
            ForEach(download.points, id: \.date) { point in
                RectangleMark(xStart: .value("Start", point.date.addingTimeInterval(-download.bucketWidth / 2)),
                              xEnd: .value("End", point.date.addingTimeInterval(download.bucketWidth / 2)),
                              yStart: .value("Base", 0), yEnd: .value("Download", -max(0.01, point.value / downloadPeak)))
                    .foregroundStyle(.red)
            }
            RuleMark(y: .value("Centre", 0)).foregroundStyle(.secondary.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 0.5))
            if let hover {
                RuleMark(x: .value("Hover", hover)).foregroundStyle(.secondary.opacity(0.6)).lineStyle(StrokeStyle(lineWidth: 1))
            }
        }
        .chartXScale(domain: window.start...window.end)
        .chartYScale(domain: -1...1)
        .chartXAxis { timeAxis(window) }
        .chartYAxis(.hidden)
        .chartOverlay { proxy in HoverTracker(proxy: proxy, hover: $hover) }
        .overlay(alignment: .top) { GapReason(track: download, hover: hover) }
        .overlay(alignment: .topLeading) { scaleLabel("↑ \(units.throughput(uploadPeak))") }
        .overlay(alignment: .bottomLeading) { scaleLabel("↓ \(units.throughput(downloadPeak))").padding(.bottom, 18) }
        .frame(height: 130)
    }

    private func scaleLabel(_ text: String) -> some View {
        Text(text).font(.system(size: 9.5)).foregroundStyle(.secondary).monospacedDigit().padding(.leading, 3)
    }
}
