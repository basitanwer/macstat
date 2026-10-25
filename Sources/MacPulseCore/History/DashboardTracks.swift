import Foundation

public enum HistoryRange: String, Sendable, CaseIterable {
    case hour
    case day

    public var duration: TimeInterval {
        switch self {
        case .hour: History.recentWindow
        case .day: History.minuteWindow
        }
    }
}

/// Every Dashboard chart line for one range: every sample of the last hour, or 1-minute averages of the last day.
public struct DashboardTracks: Sendable, Equatable {
    public var window: DateInterval
    /// Percent, 0–100.
    public var cpu: ChartTrack
    /// Bytes.
    public var memoryUsed: ChartTrack
    /// Watts.
    public var power: [PowerComponent: ChartTrack]
    /// °C.
    public var chipTemperature: ChartTrack
    public var hottestPerformanceCore: ChartTrack
    /// Bytes per second.
    public var upload: ChartTrack
    public var download: ChartTrack
    /// RPM, by fan index.
    public var fans: [ChartTrack]

    public init(history: History, range: HistoryRange, now: Date) {
        let window = DateInterval(start: now.addingTimeInterval(-range.duration), end: now)
        let points: [HistoryPoint] = switch range {
        case .hour: history.recentPoints(now: now)
        case .day: history.minutePoints(now: now) + (history.currentMinute.map { [$0] } ?? [])
        }
        func track(_ reading: (HistoryPoint) -> Reading<Double>) -> ChartTrack {
            ChartTrack.build(points.map { ($0.date, reading($0)) }, window: window)
        }
        self.window = window
        cpu = track { $0.cpu.map { $0 * 100 } }
        memoryUsed = track(\.memoryUsed)
        power = Dictionary(uniqueKeysWithValues: PowerComponent.allCases.map { component in (component, track { $0[component] }) })
        chipTemperature = track(\.chipTemperature)
        hottestPerformanceCore = track(\.hottestPerformanceCore)
        upload = track(\.upload)
        download = track(\.download)
        let fanCount = points.compactMap { $0.fans.value?.count }.max() ?? 0
        fans = (0..<fanCount).map { index in
            track { point in
                point.fans.flatMap { $0.indices.contains(index) ? .value($0[index]) : .unavailable(reason: "This fan wasn't reported") }
            }
        }
    }
}
