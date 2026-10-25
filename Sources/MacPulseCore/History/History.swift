import Foundation

/// The Dashboard's history, in memory only: every sample of the last hour, and 1-minute averages of the last day.
/// Points are read by date, not position: sampling is irregular, and sleep leaves stale points in the buffers.
public struct History: Sendable {
    public static let recentWindow: TimeInterval = 60 * 60
    public static let minuteWindow: TimeInterval = 24 * 60 * 60

    // Sized for the fastest refresh (1 s) with headroom for the extra samples a popover open adds.
    private var recent = RingBuffer<HistoryPoint>(capacity: 3_960)
    private var minutes = RingBuffer<HistoryPoint>(capacity: 1_440)
    private var openMinute: (index: Int, points: [HistoryPoint])?

    public init() {}

    public mutating func record(_ point: HistoryPoint) {
        recent.append(point)
        let index = Self.minuteIndex(of: point.date)
        // Any other minute, even an earlier one after the clock steps back, closes the open one.
        if openMinute?.index == index {
            openMinute?.points.append(point)
        } else {
            closeMinute()
            openMinute = (index, [point])
        }
    }

    /// Every sample within the last hour, oldest first.
    public func recentPoints(now: Date) -> [HistoryPoint] {
        recent.elements.filter { now.timeIntervalSince($0.date) <= Self.recentWindow }
    }

    /// Finished 1-minute averages within the last day, oldest first, each dated at the start of its minute.
    /// A minute without samples has no point.
    public func minutePoints(now: Date) -> [HistoryPoint] {
        minutes.elements.filter { now.timeIntervalSince($0.date) <= Self.minuteWindow }
    }

    /// The average of the minute still being collected.
    public var currentMinute: HistoryPoint? {
        guard let openMinute else { return nil }
        return MinuteAverage.of(openMinute.points, at: Self.start(ofMinute: openMinute.index))
    }

    private mutating func closeMinute() {
        if let average = currentMinute {
            minutes.append(average)
        }
        openMinute = nil
    }

    private static func minuteIndex(of date: Date) -> Int {
        Int((date.timeIntervalSinceReferenceDate / 60).rounded(.down))
    }

    private static func start(ofMinute index: Int) -> Date {
        Date(timeIntervalSinceReferenceDate: TimeInterval(index) * 60)
    }
}
