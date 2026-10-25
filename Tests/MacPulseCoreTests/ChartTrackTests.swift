import Foundation
import Testing
@testable import MacPulseCore

struct ChartTrackTests {
    private let start = Date(timeIntervalSinceReferenceDate: 0)
    /// One hour in 360 buckets of 10 s.
    private var window: DateInterval { DateInterval(start: start, duration: 3_600) }

    private func readings(_ entries: [(TimeInterval, Reading<Double>)]) -> [(date: Date, reading: Reading<Double>)] {
        entries.map { (start.addingTimeInterval($0.0), $0.1) }
    }

    @Test func averagesEachBucket() {
        let track = ChartTrack.build(readings([(0, .value(10)), (2, .value(20)), (10, .value(40))]), window: window)
        #expect(track.points == [ChartPoint(date: start.addingTimeInterval(5), value: 15),
                                 ChartPoint(date: start.addingTimeInterval(15), value: 40)])
        #expect(track.peak == 40)
        #expect(track.average == 27.5)
    }

    @Test func missingReadingsBreakTheLineWithTheirReason() {
        let track = ChartTrack.build(readings([
            (0, .value(1)), (10, .unavailable(reason: "needs powermetrics")), (20, .unavailable(reason: "needs powermetrics")),
            (30, .value(2)),
        ]), window: window)
        #expect(track.segments.count == 2)
        #expect(track.gaps.first == ChartGap(start: start.addingTimeInterval(5), end: start.addingTimeInterval(35), reason: "needs powermetrics"))
        #expect(track.reading(at: start.addingTimeInterval(20)) == .unavailable(reason: "needs powermetrics"))
        #expect(track.reading(at: start.addingTimeInterval(36)) == .value(2))
        #expect(track.reading(at: start.addingTimeInterval(60))?.unavailableReason == ChartTrack.noSamplesReason)
    }

    @Test func onceAMinuteReadsStayJoined() {
        var entries: [(TimeInterval, Reading<Double>)] = []
        for second in stride(from: 0.0, through: 3_598, by: 2) {
            entries.append((second, second.truncatingRemainder(dividingBy: 60) == 0 ? .value(50) : .unavailable(reason: Sampler.notSampledReason)))
        }
        let track = ChartTrack.build(readings(entries), window: window)
        #expect(track.segments.count == 1)
        #expect(track.points.count == 60)
        #expect(track.gaps.isEmpty)
    }

    @Test func longStretchWithoutValuesIsAGap() {
        var entries: [(TimeInterval, Reading<Double>)] = [(0, .value(1))]
        for second in stride(from: 2.0, to: 600, by: 2) {
            entries.append((second, .unavailable(reason: Sampler.notSampledReason)))
        }
        entries.append((600, .value(2)))
        entries.append((3_595, .value(2)))
        let track = ChartTrack.build(readings(entries), window: window)
        #expect(track.gaps.first?.reason == Sampler.notSampledReason)
        #expect(track.gaps.first?.start == start.addingTimeInterval(5))
        // Nothing at all between 600 s and the end: MacPulse wasn't sampling.
        #expect(track.gaps.last?.reason == ChartTrack.noSamplesReason)
    }

    @Test func leadingAndTrailingSpansWithoutSamples() {
        let track = ChartTrack.build(readings([(1_800, .value(3)), (1_802, .value(3))]), window: window)
        #expect(track.gaps.map(\.reason) == [ChartTrack.noSamplesReason, ChartTrack.noSamplesReason])
        #expect(track.gaps.first?.start == start)
        #expect(track.gaps.last?.end == window.end)
    }

    /// Power right after launch: "Collecting first sample", then values, an hour into an empty window.
    @Test func explicitGapAfterAnEmptyStartKeepsTheLeadingGap() {
        let track = ChartTrack.build(readings([
            (3_000, .unavailable(reason: "Collecting first sample")), (3_010, .value(2)), (3_595, .value(2)),
        ]), window: window)
        #expect(track.gaps.first == ChartGap(start: start, end: start.addingTimeInterval(3_000), reason: ChartTrack.noSamplesReason))
        #expect(track.gaps.dropFirst().first?.reason == "Collecting first sample")
    }

    @Test func emptyWindowIsOneGap() {
        let track = ChartTrack.build([], window: window)
        #expect(track.points.isEmpty)
        #expect(track.gaps == [ChartGap(start: start, end: window.end, reason: ChartTrack.noSamplesReason)])
        #expect(track.average == nil)
    }

    @Test func readingsOutsideTheWindowAreIgnored() {
        let track = ChartTrack.build(readings([(-5, .value(9)), (3_590, .value(1))]), window: window)
        #expect(track.points.map(\.value) == [1])
    }
}
