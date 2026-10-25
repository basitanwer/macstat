import Foundation
import Testing
@testable import MacPulseCore

/// 2001-01-01 00:10:00 UTC, the start of a minute.
private let minuteStart = Date(timeIntervalSinceReferenceDate: 600)

private func point(
    at seconds: TimeInterval, cpu: Reading<Double> = .value(0.5), chip: Reading<Double> = .value(50),
    fans: Reading<[Double]> = .value([])
) -> HistoryPoint {
    HistoryPoint(
        date: minuteStart.addingTimeInterval(seconds), cpu: cpu, memoryUsed: .value(8e9),
        power: [.gpu: .value(1)], chipTemperature: chip, hottestPerformanceCore: .unavailable(reason: "idle"),
        upload: .value(100), download: .value(200), fans: fans
    )
}

struct HistoryTests {
    @Test func pointKeepsSnapshotReadingsAndReasons() {
        let load = CPULoad(user: 0.2, system: 0.1, perCore: [], performance: nil, efficiency: nil)
        let memory = MemoryUsage(total: 100, app: 30, wired: 10, compressed: 5, cached: 20, swapUsed: 0, pressure: .normal)
        let sensors = SensorReadings(
            chip: .value(TemperatureSummary(maximum: 60, average: 52, sensorCount: 4)),
            cpu: .unavailable(reason: SensorReadings.performanceCoresIdleReason), gpu: .unavailable(reason: "x"),
            groups: [], fans: .value([Fan(index: 0, rpm: 1_400, minimumRPM: nil, maximumRPM: nil)])
        )
        let snapshot = SystemSnapshot(
            date: minuteStart, cpu: .value(load), memory: .value(memory), thermal: .nominal,
            power: ChipPower(watts: [.gpu: .value(1.5), .cpu: .unavailable(reason: "needs powermetrics")]),
            sensors: sensors, processes: .unavailable(reason: "x"),
            network: .value(NetworkThroughput(interface: "en0", uploadBytesPerSecond: 10, downloadBytesPerSecond: 20)),
            networkDetails: .unavailable(reason: "x"), networkApps: .unavailable(reason: "x"), loadAverage: nil, uptime: nil
        )
        let point = HistoryPoint(snapshot)
        #expect(point.date == minuteStart)
        #expect(abs((point.cpu.value ?? 0) - 0.3) < 1e-9)
        #expect(point.memoryUsed == .value(45))
        #expect(point[.gpu] == .value(1.5))
        #expect(point[.cpu] == .unavailable(reason: "needs powermetrics"))
        #expect(point[.memory] == .unavailable(reason: "Not measured"))
        #expect(point.chipTemperature == .value(52))
        #expect(point.hottestPerformanceCore == .unavailable(reason: SensorReadings.performanceCoresIdleReason))
        #expect(point.upload == .value(10))
        #expect(point.download == .value(20))
        #expect(point.fans == .value([1_400]))
    }

    @Test func unevenSamplesInOneMinuteMakeOneAverage() throws {
        var history = History()
        history.record(point(at: 0, cpu: .value(0.2)))
        history.record(point(at: 1.7, cpu: .value(0.4)))
        history.record(point(at: 59.9, cpu: .value(0.9)))
        #expect(history.minutePoints(now: minuteStart).isEmpty)
        history.record(point(at: 60, cpu: .value(0.1)))

        let minutes = history.minutePoints(now: minuteStart.addingTimeInterval(60))
        #expect(minutes.count == 1)
        let first = try #require(minutes.first)
        #expect(first.date == minuteStart)
        #expect(abs((first.cpu.value ?? 0) - 0.5) < 1e-9)
        #expect(history.currentMinute?.cpu == .value(0.1))
        #expect(history.currentMinute?.date == minuteStart.addingTimeInterval(60))
    }

    @Test func averageSkipsMissingSamples() {
        let reading = MinuteAverage.mean([.value(40), .unavailable(reason: "SMC busy"), .value(60)])
        #expect(reading == .value(50))
    }

    @Test func minuteWithoutValuesStaysUnavailableWithLatestReason() {
        var history = History()
        history.record(point(at: 0, chip: .unavailable(reason: "Not sampled while the popover is closed")))
        history.record(point(at: 2, chip: .unavailable(reason: "Couldn't read the SMC")))
        #expect(history.currentMinute?.chipTemperature == .unavailable(reason: "Couldn't read the SMC"))
    }

    @Test func fansAverageByIndexAndKeepTheirReason() {
        var history = History()
        history.record(point(at: 0, fans: .unavailable(reason: "Couldn't read the SMC")))
        #expect(history.currentMinute?.fans == .unavailable(reason: "Couldn't read the SMC"))
        history.record(point(at: 1, fans: .value([1_200, 1_300])))
        history.record(point(at: 2, fans: .value([1_400])))
        #expect(history.currentMinute?.fans == .value([1_300, 1_300]))
    }

    @Test func fanlessMacHasNoFans() {
        var history = History()
        history.record(point(at: 0, fans: .value([])))
        #expect(history.currentMinute?.fans == .value([]))
    }

    @Test func clockSteppingBackStartsANewMinute() {
        var history = History()
        history.record(point(at: 70, cpu: .value(0.8)))
        history.record(point(at: 10, cpu: .value(0.2)))
        let minutes = history.minutePoints(now: minuteStart.addingTimeInterval(120))
        #expect(minutes.map(\.date) == [minuteStart.addingTimeInterval(60)])
        #expect(history.currentMinute?.date == minuteStart)
        #expect(history.currentMinute?.cpu == .value(0.2))
    }

    @Test func minutesWithoutSamplesLeaveNoPoint() {
        var history = History()
        history.record(point(at: 0))
        // The Mac slept for five minutes.
        history.record(point(at: 300))
        history.record(point(at: 360))
        let minutes = history.minutePoints(now: minuteStart.addingTimeInterval(360))
        #expect(minutes.map(\.date) == [minuteStart, minuteStart.addingTimeInterval(300)])
    }

    @Test func readsFilterByDate() {
        var history = History()
        history.record(point(at: 0))
        history.record(point(at: 60))
        history.record(point(at: 3_600))
        history.record(point(at: 3_660))

        let now = minuteStart.addingTimeInterval(3_660)
        #expect(history.recentPoints(now: now).map(\.date) == [60, 3_600, 3_660].map { minuteStart.addingTimeInterval($0) })
        #expect(history.minutePoints(now: now).count == 3)
        #expect(history.minutePoints(now: now.addingTimeInterval(History.minuteWindow - 60)).map(\.date)
            == [3_600].map { minuteStart.addingTimeInterval($0) })
    }

    @Test func recentPointsKeepTheLatestWhenFull() {
        var history = History()
        for second in 0..<4_000 {
            history.record(point(at: TimeInterval(second) * 0.5))
        }
        let recent = history.recentPoints(now: minuteStart.addingTimeInterval(2_000))
        #expect(recent.count == 3_960)
        #expect(recent.last?.date == minuteStart.addingTimeInterval(1_999.5))
    }

    @Test func dayKeepsAtMostOneDayOfMinutes() {
        var history = History()
        for minute in 0...1_500 {
            history.record(point(at: TimeInterval(minute) * 60))
        }
        let minutes = history.minutePoints(now: minuteStart.addingTimeInterval(1_500 * 60))
        #expect(minutes.count == 1_440)
        #expect(minutes.first?.date == minuteStart.addingTimeInterval(60 * 60))
        #expect(minutes.last?.date == minuteStart.addingTimeInterval(1_499 * 60))
    }
}
