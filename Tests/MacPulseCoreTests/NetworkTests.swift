import Foundation
import Testing
@testable import MacPulseCore

private let start = Date(timeIntervalSinceReferenceDate: 0)

private func counters(_ name: String = "en0", index: UInt32 = 14, in bytesIn: UInt64, out bytesOut: UInt64) -> InterfaceCounters {
    InterfaceCounters(name: name, index: index, bytesIn: bytesIn, bytesOut: bytesOut)
}

struct ThroughputTrackerTests {
    @Test func firstSampleIsUnavailable() {
        var tracker = ThroughputTracker()
        #expect(tracker.update(counters(in: 1_000, out: 500), at: start) == .unavailable(reason: ThroughputTracker.collectingReason))
    }

    @Test func steadyRate() {
        var tracker = ThroughputTracker()
        _ = tracker.update(counters(in: 1_000, out: 500), at: start)
        let rate = tracker.update(counters(in: 9_000, out: 2_500), at: start.addingTimeInterval(2))
        #expect(rate == .value(NetworkThroughput(interface: "en0", uploadBytesPerSecond: 1_000, downloadBytesPerSecond: 4_000)))
    }

    @Test func countersBeyond32BitsDontWrap() {
        var tracker = ThroughputTracker()
        _ = tracker.update(counters(in: 4_294_967_000, out: 0), at: start)
        let rate = tracker.update(counters(in: 4_294_967_000 + 2_000_000, out: 0), at: start.addingTimeInterval(2))
        #expect(rate.value?.downloadBytesPerSecond == 1_000_000)
    }

    @Test func counterResetDropsTheIntervalAndRebaselines() {
        var tracker = ThroughputTracker()
        _ = tracker.update(counters(in: 50_000, out: 50_000), at: start)
        #expect(tracker.update(counters(in: 100, out: 60_000), at: start.addingTimeInterval(2)) == .unavailable(reason: ThroughputTracker.resetReason))
        #expect(tracker.update(counters(in: 2_100, out: 60_000), at: start.addingTimeInterval(4)).value?.downloadBytesPerSecond == 1_000)
    }

    @Test func switchingInterfaceNeverDiffsAcrossInterfaces() {
        var tracker = ThroughputTracker()
        _ = tracker.update(counters("en0", in: 10_000_000, out: 0), at: start)
        #expect(tracker.update(counters("en5", index: 8, in: 20_000_000, out: 0), at: start.addingTimeInterval(2)).value == nil)
        #expect(tracker.update(counters("en5", index: 8, in: 20_004_000, out: 0), at: start.addingTimeInterval(4)).value?.interface == "en5")
    }

    @Test func reattachedInterfaceWithNewIndexStartsOver() {
        var tracker = ThroughputTracker()
        _ = tracker.update(counters("en5", index: 8, in: 5_000, out: 0), at: start)
        #expect(tracker.update(counters("en5", index: 30, in: 9_000, out: 0), at: start.addingTimeInterval(2)).value == nil)
    }

    @Test func sleepGapStartsANewBaseline() {
        var tracker = ThroughputTracker()
        _ = tracker.update(counters(in: 0, out: 0), at: start)
        #expect(tracker.update(counters(in: 600_000, out: 0), at: start.addingTimeInterval(3_600)).value == nil)
        #expect(tracker.update(counters(in: 602_000, out: 0), at: start.addingTimeInterval(3_602)).value?.downloadBytesPerSecond == 1_000)
    }

    @Test func nonAdvancingClockIsUnavailable() {
        var tracker = ThroughputTracker()
        _ = tracker.update(counters(in: 0, out: 0), at: start)
        #expect(tracker.update(counters(in: 1_000, out: 0), at: start).value == nil)
    }

    @Test func resetForgetsTheBaseline() {
        var tracker = ThroughputTracker()
        _ = tracker.update(counters(in: 0, out: 0), at: start)
        tracker.reset()
        #expect(tracker.update(counters(in: 1_000, out: 0), at: start.addingTimeInterval(2)).value == nil)
    }
}

struct ThroughputScaleTests {
    @Test func scalesToThePeak() {
        #expect(ThroughputScale.fractions([100_000, 50_000, 0]) == [1, 0.5, 0])
    }

    @Test func quietTrafficStaysNearTheFloor() {
        #expect(ThroughputScale.fractions([1_600, 800]) == [0.1, 0.05])
    }

    @Test func missingSamplesStayMissing() {
        #expect(ThroughputScale.fractions([nil, 32_000, nil]) == [nil, 1, nil])
        #expect(ThroughputScale.fractions([nil, nil]) == [nil, nil])
        #expect(ThroughputScale.fractions([]) == [])
    }
}

struct ThroughputFormatTests {
    @Test func decimalUnits() {
        #expect(MetricFormat.throughput(0) == "0 KB/s")
        #expect(MetricFormat.throughput(-5) == "0 KB/s")
        #expect(MetricFormat.throughput(12) == "<1 KB/s")
        #expect(MetricFormat.throughput(500) == "1 KB/s")
        #expect(MetricFormat.throughput(118_400) == "118 KB/s")
        #expect(MetricFormat.throughput(999_499) == "999 KB/s")
        #expect(MetricFormat.throughput(999_500) == "1.0 MB/s")
        #expect(MetricFormat.throughput(3_480_000) == "3.5 MB/s")
        #expect(MetricFormat.throughput(9_949_999) == "9.9 MB/s")
        #expect(MetricFormat.throughput(9_950_000) == "10 MB/s")
        #expect(MetricFormat.throughput(1_260_000_000) == "1.3 GB/s")
    }
}

private final class FakeNetworkReader: NetworkReading, @unchecked Sendable {
    // Accessed only from the Sampler actor, one call at a time.
    var samples: [InterfaceCounters]

    init(samples: [InterfaceCounters]) {
        self.samples = samples
    }

    func counters(for interface: String) throws -> InterfaceCounters {
        guard let next = samples.first, next.name == interface else { throw HardwareError.sysctl("interface \(interface) not found") }
        samples.removeFirst()
        return next
    }
}

private final class FakePrimaryInterface: PrimaryInterfaceSource, @unchecked Sendable {
    // Changed by the test between samples, never concurrently.
    var primaryInterface: String?

    init(_ name: String?) {
        primaryInterface = name
    }
}

private struct IdleReader: SystemReading {
    func cpuTicks() throws -> [CoreTicks] { [CoreTicks(user: 0, system: 0, idle: 0, nice: 0)] }
    func memoryCounters() throws -> MemoryCounters { throw HardwareError.sysctl("hw.memsize") }
    func thermalLevel() -> ThermalLevel { .nominal }
    func loadAverage() -> LoadAverage? { nil }
    func uptime(now: Date) -> TimeInterval? { nil }
}

struct SamplerNetworkTests {
    @Test func primedSamplerReportsThroughputWithoutDetail() async {
        let network = FakeNetworkReader(samples: [counters(in: 0, out: 0), counters(in: 4_000, out: 2_000)])
        let sampler = Sampler(reader: IdleReader(), energyReader: nil, networkReader: network,
                              primaryInterface: FakePrimaryInterface("en0"), coreKinds: [])
        await sampler.prime(at: start)
        let snapshot = await sampler.sample(at: start.addingTimeInterval(2), detail: [])
        #expect(snapshot.network == .value(NetworkThroughput(interface: "en0", uploadBytesPerSecond: 1_000, downloadBytesPerSecond: 2_000)))
    }

    @Test func offlineIsUnavailableAndRebaselinesOnReconnect() async {
        let primary = FakePrimaryInterface("en0")
        let network = FakeNetworkReader(samples: [counters(in: 0, out: 0), counters(in: 50_000, out: 0), counters(in: 52_000, out: 0)])
        let sampler = Sampler(reader: IdleReader(), energyReader: nil, networkReader: network, primaryInterface: primary, coreKinds: [])
        await sampler.prime(at: start)
        primary.primaryInterface = nil
        #expect(await sampler.sample(at: start.addingTimeInterval(2)).network == .unavailable(reason: "No active network interface"))
        primary.primaryInterface = "en0"
        #expect(await sampler.sample(at: start.addingTimeInterval(4)).network.value == nil)
        #expect(await sampler.sample(at: start.addingTimeInterval(6)).network.value?.downloadBytesPerSecond == 1_000)
    }

    @Test func readErrorIsShownAsTheReason() async {
        let sampler = Sampler(reader: IdleReader(), energyReader: nil, networkReader: FakeNetworkReader(samples: []),
                              primaryInterface: FakePrimaryInterface("en7"), coreKinds: [])
        #expect(await sampler.sample().network == .unavailable(reason: "sysctl interface en7 not found unavailable"))
    }

    @Test func missingReaderIsUnavailable() async {
        let sampler = Sampler(reader: IdleReader(), energyReader: nil, coreKinds: [])
        #expect(await sampler.sample().network.unavailableReason != nil)
    }

    @Test @MainActor func storeRecordsGapsForMissingThroughput() {
        let store = MetricsStore(machine: MachineInfo(chipName: nil, physicalMemory: nil, coreKinds: []),
                                 sampler: Sampler(reader: IdleReader(), energyReader: nil, coreKinds: []))
        func snapshot(_ network: Reading<NetworkThroughput>) -> SystemSnapshot {
            SystemSnapshot(date: .now, cpu: .unavailable(reason: "x"), memory: .unavailable(reason: "x"), thermal: .nominal,
                           power: .unavailable("x"), sensors: .unavailable("x"), processes: .unavailable(reason: "x"),
                           network: network, networkDetails: .unavailable(reason: "x"), networkApps: .unavailable(reason: "x"), loadAverage: nil, uptime: nil)
        }
        store.apply(snapshot(.value(NetworkThroughput(interface: "en0", uploadBytesPerSecond: 10, downloadBytesPerSecond: 20))))
        store.apply(snapshot(.unavailable(reason: "No active network interface")))
        #expect(store.uploadHistory.elements == [10, nil])
        #expect(store.downloadHistory.elements == [20, nil])
    }
}

/// Live checks on this Mac: catch struct-layout, unit or truncation mistakes that fakes can't.
struct DarwinNetworkReaderTests {
    @Test func primaryInterfaceCountersMatchNetstat() throws {
        // Without a network there is nothing to compare; the fake-based tests cover that case.
        guard let interface = PrimaryInterfaceMonitor().primaryInterface else { return }
        let reader = DarwinNetworkReader()
        let first = try reader.counters(for: interface)
        let parsed = try Self.netstatBytes(interface)
        let netstat = try #require(parsed)
        let second = try reader.counters(for: interface)

        #expect(first.index == if_nametoindex(interface))
        #expect(second.bytesIn >= first.bytesIn && second.bytesOut >= first.bytesOut)
        // netstat ran between the two reads, so its value lies between them (traffic in the meantime aside).
        #expect(first.bytesIn <= netstat.bytesIn && netstat.bytesIn <= second.bytesIn + 1_000_000)
        #expect(first.bytesOut <= netstat.bytesOut && netstat.bytesOut <= second.bytesOut + 1_000_000)
        // The truncated APIs round to 1 KiB; exact counters almost never are multiples of 1,024 in both directions.
        #expect(first.bytesIn % 1_024 != 0 || first.bytesOut % 1_024 != 0)
    }

    @Test func unknownInterfaceThrows() {
        #expect(throws: HardwareError.self) { try DarwinNetworkReader().counters(for: "nosuch9") }
    }

    /// Ibytes and Obytes from the `<Link#>` row of `netstat -ib -I <interface>`.
    private static func netstatBytes(_ interface: String) throws -> (bytesIn: UInt64, bytesOut: UInt64)? {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/netstat")
        process.arguments = ["-ib", "-I", interface]
        process.standardOutput = pipe
        try process.run()
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()

        let lines = output.split(separator: "\n")
        guard let header = lines.first?.split(separator: " ", omittingEmptySubsequences: true),
              let inColumn = header.firstIndex(of: "Ibytes"), let outColumn = header.firstIndex(of: "Obytes"),
              let row = lines.first(where: { $0.contains("<Link#") }) else { return nil }
        // The Address column is empty for some interfaces, so count columns from the right.
        let fields = row.split(separator: " ", omittingEmptySubsequences: true)
        let fromEnd = { (column: Int) in fields.count - (header.count - column) }
        guard fromEnd(inColumn) >= 0, let bytesIn = UInt64(fields[fromEnd(inColumn)]),
              let bytesOut = UInt64(fields[fromEnd(outColumn)]) else { return nil }
        return (bytesIn, bytesOut)
    }
}
