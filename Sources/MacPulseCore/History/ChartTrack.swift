import Foundation

public struct ChartPoint: Sendable, Equatable {
    public var date: Date
    public var value: Double

    public init(date: Date, value: Double) {
        self.date = date
        self.value = value
    }
}

/// A span with no data, drawn hatched, with the reason shown on hover.
public struct ChartGap: Sendable, Equatable {
    public var start: Date
    public var end: Date
    public var reason: String

    public init(start: Date, end: Date, reason: String) {
        self.start = start
        self.end = end
        self.reason = reason
    }
}

/// One chart line over a time window: averaged into a fixed number of buckets (so a chart draws ~360 points
/// whatever the sampling rate), split into segments wherever data is missing, with each gap's reason.
///
/// A sample that simply wasn't taken (`Sampler.notSampledReason`, e.g. temperatures between the once-a-minute
/// history reads) doesn't break the line on its own; a longer stretch without values does.
public struct ChartTrack: Sendable, Equatable {
    public static let noSamplesReason = "No samples: MacPulse wasn't running or the Mac was asleep"
    public static let defaultBuckets = 360

    public var segments: [[ChartPoint]]
    public var gaps: [ChartGap]
    public var bucketWidth: TimeInterval

    public init(segments: [[ChartPoint]], gaps: [ChartGap], bucketWidth: TimeInterval) {
        self.segments = segments
        self.gaps = gaps
        self.bucketWidth = bucketWidth
    }

    public var points: [ChartPoint] { segments.flatMap { $0 } }
    public var latest: ChartPoint? { segments.last?.last }
    public var peak: Double? { points.map(\.value).max() }

    public var average: Double? {
        let values = points.map(\.value)
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    /// The same track in another unit (bytes to GB, °C to °F).
    public func mapValues(_ transform: (Double) -> Double) -> ChartTrack {
        ChartTrack(
            segments: segments.map { $0.map { ChartPoint(date: $0.date, value: transform($0.value)) } },
            gaps: gaps, bucketWidth: bucketWidth
        )
    }

    /// What to show for `date`, or for the latest sample when `date` is `nil`: a value, or the reason it's missing.
    public func current(at date: Date?, windowEnd: Date) -> Reading<Double> {
        if let reading = reading(at: date ?? windowEnd) { return reading }
        if date == nil, let latest { return .value(latest.value) }
        return .unavailable(reason: "No sample at this time")
    }

    /// The value drawn at `date` (the nearest point within a bucket), the reason if `date` is in a gap, or `nil`.
    /// A point within half a bucket wins over a gap edge that touches it.
    public func reading(at date: Date) -> Reading<Double>? {
        let nearest = points.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
        let distance = nearest.map { abs($0.date.timeIntervalSince(date)) } ?? .infinity
        if let nearest, distance <= bucketWidth / 2 {
            return .value(nearest.value)
        }
        if let gap = gaps.first(where: { $0.start <= date && date <= $0.end }) {
            return .unavailable(reason: gap.reason)
        }
        guard let nearest, distance <= bucketWidth else { return nil }
        return .value(nearest.value)
    }

    public static func build(
        _ readings: [(date: Date, reading: Reading<Double>)], window: DateInterval, buckets: Int = defaultBuckets
    ) -> ChartTrack {
        let width = window.duration / Double(max(buckets, 1))
        // Values further apart than this aren't joined: wide enough for the once-a-minute reads.
        let maxSpacing = max(150, width * 2.5)

        struct Bucket {
            var sum = 0.0
            var count = 0
            var reason: String?
            var skipped = false
        }
        var filled: [Int: Bucket] = [:]
        for (date, reading) in readings where window.contains(date) {
            let index = min(Int(date.timeIntervalSince(window.start) / width), buckets - 1)
            var bucket = filled[index] ?? Bucket()
            switch reading {
            case .value(let value):
                bucket.sum += value
                bucket.count += 1
            case .unavailable(let reason) where reason == Sampler.notSampledReason:
                bucket.skipped = true
            case .unavailable(let reason):
                bucket.reason = reason
            }
            filled[index] = bucket
        }

        var segments: [[ChartPoint]] = []
        var gaps: [ChartGap] = []
        var current: [ChartPoint] = []
        var lastValue: Date?
        /// Start and latest reason of explicit missing readings since the last value.
        var missing: (start: Date, end: Date, reason: String)?
        var skippedSinceValue = false

        func closeSegment() {
            if !current.isEmpty { segments.append(current) }
            current = []
        }

        for index in filled.keys.sorted() {
            guard let bucket = filled[index] else { continue }
            let start = window.start.addingTimeInterval(Double(index) * width)
            let point = bucket.count > 0
                ? ChartPoint(date: start.addingTimeInterval(width / 2), value: bucket.sum / Double(bucket.count)) : nil
            // Before the first value or explicit gap: a span without samples, or with skipped ones only.
            if lastValue == nil, missing == nil, point != nil || bucket.reason != nil {
                let firstDate = point?.date ?? start
                if firstDate.timeIntervalSince(window.start) > maxSpacing {
                    gaps.append(ChartGap(start: window.start, end: firstDate,
                                         reason: skippedSinceValue ? Sampler.notSampledReason : noSamplesReason))
                }
            }
            if let point {
                if let gap = missing {
                    closeSegment()
                    gaps.append(ChartGap(start: gap.start, end: point.date, reason: gap.reason))
                } else if let lastValue, point.date.timeIntervalSince(lastValue) > maxSpacing {
                    closeSegment()
                    gaps.append(ChartGap(start: lastValue, end: point.date,
                                         reason: skippedSinceValue ? Sampler.notSampledReason : noSamplesReason))
                }
                current.append(point)
                lastValue = point.date
                missing = nil
                skippedSinceValue = false
            } else if let reason = bucket.reason {
                let gapStart = missing?.start ?? lastValue ?? start
                missing = (gapStart, start.addingTimeInterval(width), reason)
            } else if bucket.skipped {
                skippedSinceValue = true
            }
        }
        closeSegment()
        if let gap = missing {
            gaps.append(ChartGap(start: gap.start, end: gap.end, reason: gap.reason))
        } else if window.end.timeIntervalSince(lastValue ?? window.start) > maxSpacing {
            gaps.append(ChartGap(start: lastValue ?? window.start, end: window.end,
                                 reason: skippedSinceValue ? Sampler.notSampledReason : noSamplesReason))
        }
        return ChartTrack(segments: segments, gaps: gaps, bucketWidth: width)
    }
}
