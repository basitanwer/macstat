import Charts
import MacPulseCore
import SwiftUI

/// One line of a history chart.
struct ChartLine {
    var name: String
    var color: Color
    var track: ChartTrack
}

/// A dashed threshold line, e.g. "70° hot".
struct ChartRule {
    var value: Double
    var label: String
    var color: Color
}

/// Lines over the window on one axis, with hatched gaps for the main line and the shared hover crosshair.
struct HistoryChart: View {
    let lines: [ChartLine]
    /// Gaps of the first line are hatched; the others' gaps are expected (e.g. P-cores idle) and left blank.
    var fillsArea = false
    let yDomain: ClosedRange<Double>
    let yTicks: [(value: Double, label: String)]
    var rules: [ChartRule] = []
    let window: DateInterval
    @Binding var hover: Date?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Chart {
            if let main = lines.first {
                ForEach(Array(main.track.gaps.enumerated()), id: \.offset) { _, gap in
                    RectangleMark(xStart: .value("Start", gap.start), xEnd: .value("End", gap.end),
                                  yStart: .value("Bottom", yDomain.lowerBound), yEnd: .value("Top", yDomain.upperBound))
                        .foregroundStyle(Hatch.paint(dark: colorScheme == .dark))
                }
            }
            ForEach(rules, id: \.label) { rule in
                RuleMark(y: .value(rule.label, rule.value))
                    .foregroundStyle(rule.color)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
            ForEach(Array(lines.enumerated()), id: \.offset) { lineIndex, line in
                ForEach(Array(line.track.segments.enumerated()), id: \.offset) { segmentIndex, segment in
                    ForEach(segment, id: \.date) { point in
                        if fillsArea {
                            AreaMark(x: .value("Time", point.date), yStart: .value("Base", yDomain.lowerBound),
                                     yEnd: .value(line.name, clamped(point.value)), series: .value("Series", "\(lineIndex)-\(segmentIndex)"))
                                .foregroundStyle(line.color.opacity(0.14))
                        }
                        LineMark(x: .value("Time", point.date), y: .value(line.name, clamped(point.value)),
                                 series: .value("Series", "\(lineIndex)-\(segmentIndex)"))
                            .foregroundStyle(line.color)
                            .lineStyle(StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                    }
                }
            }
            // Labels go after the lines, on a backing, so a line passing the right edge can't hide them.
            ForEach(rules, id: \.label) { rule in
                RuleMark(y: .value(rule.label, rule.value))
                    .foregroundStyle(.clear)
                    .annotation(position: .top, alignment: .trailing, spacing: 1) {
                        Text(rule.label).font(.system(size: 9.5)).foregroundStyle(rule.color)
                            .padding(.horizontal, 2)
                            .background(.background.opacity(0.85), in: RoundedRectangle(cornerRadius: 2))
                    }
            }
            if let hover {
                RuleMark(x: .value("Hover", hover)).foregroundStyle(.secondary.opacity(0.6)).lineStyle(StrokeStyle(lineWidth: 1))
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    if let value = line.track.reading(at: hover)?.value {
                        PointMark(x: .value("Hover", hover), y: .value(line.name, clamped(value)))
                            .foregroundStyle(line.color)
                            .symbolSize(30)
                    }
                }
            }
        }
        .chartXScale(domain: window.start...window.end)
        .chartYScale(domain: yDomain)
        .chartXAxis { timeAxis(window) }
        .chartYAxis {
            AxisMarks(position: .leading, values: yTicks.map(\.value)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let number = value.as(Double.self), let tick = yTicks.first(where: { $0.value == number }) {
                        Text(tick.label).font(.system(size: 9.5))
                    }
                }
            }
        }
        .chartOverlay { proxy in HoverTracker(proxy: proxy, hover: $hover) }
        .overlay(alignment: .top) { GapReason(track: lines.first?.track, hover: hover) }
        .frame(height: 130)
    }

    private func clamped(_ value: Double) -> Double {
        min(max(value, yDomain.lowerBound), yDomain.upperBound)
    }
}

/// Four time labels across the window (20-minute or 8-hour steps). The ends are anchored inward so "now" isn't
/// dropped at the right edge; four leave room for 12-hour times like "10:42 PM".
func timeAxis(_ window: DateInterval) -> some AxisContent {
    AxisMarks(values: (0...3).map { window.start.addingTimeInterval(window.duration * Double($0) / 3) }) { value in
        let date = value.as(Date.self)
        let anchor: UnitPoint = date == window.start ? .topLeading : date == window.end ? .topTrailing : .top
        AxisValueLabel(anchor: anchor, collisionResolution: .disabled) {
            if let date {
                Text(date, format: .dateTime.hour().minute()).font(.system(size: 9.5))
            }
        }
    }
}

/// While the pointer is over a hatched span, says why it wasn't measured.
struct GapReason: View {
    let track: ChartTrack?
    let hover: Date?

    var body: some View {
        if let hover, let reason = track?.reading(at: hover)?.unavailableReason {
            Text(reason)
                .font(.system(size: 10.5))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                .padding(.horizontal, 24)
                .allowsHitTesting(false)
        }
    }
}

/// Turns the pointer position over a chart into the shared hover time.
struct HoverTracker: View {
    let proxy: ChartProxy
    @Binding var hover: Date?

    var body: some View {
        GeometryReader { geometry in
            Rectangle().fill(.clear).contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location):
                        guard let plotFrame = proxy.plotFrame else { return }
                        let x = location.x - geometry[plotFrame].origin.x
                        hover = x >= 0 && x <= geometry[plotFrame].width ? proxy.value(atX: x, as: Date.self) : nil
                    case .ended:
                        hover = nil
                    }
                }
        }
    }
}
