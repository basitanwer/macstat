import Darwin
import Foundation
import Testing
@testable import MacPulseCore

struct ProcessTrackerTests {
    private let start = Date(timeIntervalSinceReferenceDate: 0)

    private func process(
        _ pid: Int32, startTime: UInt64 = 1, app: Int32? = nil, cpu: UInt64, memory: UInt64 = 0, energy: UInt64 = 0
    ) -> ProcessCounters {
        ProcessCounters(pid: pid, startTime: startTime, responsiblePid: app, cpuNanoseconds: cpu, footprintBytes: memory, energyNanojoules: energy)
    }

    @Test func firstScanHasNoRankings() {
        var tracker = ProcessTracker()
        #expect(tracker.update(ProcessScan(processes: [process(1, cpu: 0)], hiddenCount: 0), at: start) == nil)
    }

    @Test func ranksByCPUOverTheActualInterval() throws {
        var tracker = ProcessTracker(limit: 2)
        _ = tracker.update(ProcessScan(processes: [process(1, cpu: 0), process(2, cpu: 0), process(3, cpu: 0)], hiddenCount: 4), at: start)
        // 2.5 s actual interval: 5 s of CPU is 200 % (two cores), 1 s is 40 %.
        let result = tracker.update(ProcessScan(processes: [
            process(1, cpu: 1_000_000_000), process(2, cpu: 5_000_000_000), process(3, cpu: 0),
        ], hiddenCount: 4), at: start.addingTimeInterval(2.5))
        let rankings = try #require(result)
        #expect(rankings.byCPU.map(\.pid) == [2, 1])
        #expect(rankings.byCPU.map(\.cpu) == [2.0, 0.4])
        #expect(rankings.hiddenCount == 4)
    }

    @Test func idleProcessesAreNotListedForCPUOrPower() throws {
        var tracker = ProcessTracker()
        _ = tracker.update(ProcessScan(processes: [process(1, cpu: 5, memory: 100)], hiddenCount: 0), at: start)
        let result = tracker.update(ProcessScan(processes: [process(1, cpu: 5, memory: 100)], hiddenCount: 0), at: start.addingTimeInterval(2))
        let rankings = try #require(result)
        #expect(rankings.byCPU.isEmpty)
        #expect(rankings.byPower.isEmpty)
        #expect(rankings.byMemory.map(\.pid) == [1])
    }

    @Test func newAndReusedPidsWaitForABaseline() throws {
        var tracker = ProcessTracker()
        _ = tracker.update(ProcessScan(processes: [process(1, startTime: 1, cpu: 0)], hiddenCount: 0), at: start)
        // pid 1 was reused by a new process (new start time) and pid 2 is new: neither has a baseline yet.
        let result = tracker.update(ProcessScan(processes: [
            process(1, startTime: 99, cpu: 9_000_000_000), process(2, cpu: 9_000_000_000, memory: 500),
        ], hiddenCount: 0), at: start.addingTimeInterval(2))
        let rankings = try #require(result)
        #expect(rankings.byCPU.isEmpty)
        #expect(rankings.byMemory.isEmpty)
    }

    @Test func convertsEnergyToWatts() throws {
        var tracker = ProcessTracker()
        _ = tracker.update(ProcessScan(processes: [process(1, cpu: 0, energy: 0)], hiddenCount: 0), at: start)
        let result = tracker.update(ProcessScan(processes: [process(1, cpu: 1, energy: 9_400_000_000)], hiddenCount: 0),
                                    at: start.addingTimeInterval(2))
        let rankings = try #require(result)
        #expect(rankings.byPower.first?.watts == 4.7)
    }

    @Test func addsUpHelpersUnderTheirApp() throws {
        var tracker = ProcessTracker()
        // pid 10 is the app; 11 and 12 are its helpers; 20 is an unrelated service.
        let before = ProcessScan(processes: [
            process(10, startTime: 7, cpu: 0, memory: 100, energy: 0), process(11, app: 10, cpu: 0, memory: 200, energy: 0),
            process(12, app: 10, cpu: 0, memory: 300, energy: 0), process(20, cpu: 0, memory: 50),
        ], hiddenCount: 0)
        _ = tracker.update(before, at: start)
        let after = ProcessScan(processes: [
            process(10, startTime: 7, cpu: 1_000_000_000, memory: 100, energy: 1_000_000_000),
            process(11, app: 10, cpu: 2_000_000_000, memory: 200, energy: 2_000_000_000),
            process(12, app: 10, cpu: 1_000_000_000, memory: 300, energy: 1_000_000_000),
            process(20, cpu: 3_000_000_000, memory: 50),
        ], hiddenCount: 0)
        let result = tracker.update(after, at: start.addingTimeInterval(2))
        let rankings = try #require(result)
        let app = try #require(rankings.byCPU.first)
        #expect(app.pid == 10)
        #expect(app.startTime == 7)
        #expect(app.processCount == 3)
        #expect(app.cpu == 2)
        #expect(app.watts == 2)
        #expect(app.memoryBytes == 600)
        #expect(rankings.byCPU.map(\.pid) == [10, 20])
    }

    @Test func helperWhoseAppIsHiddenStillCountsTowardIt() throws {
        var tracker = ProcessTracker()
        // The responsible process (pid 1) is root-owned and unreadable, so only its helper appears.
        _ = tracker.update(ProcessScan(processes: [process(5, app: 1, cpu: 0)], hiddenCount: 1), at: start)
        let result = tracker.update(ProcessScan(processes: [process(5, app: 1, cpu: 2_000_000_000)], hiddenCount: 1), at: start.addingTimeInterval(2))
        let rankings = try #require(result)
        let group = try #require(rankings.byCPU.first)
        #expect(group.pid == 1)
        #expect(group.startTime == 0)
        #expect(group.processCount == 1)
    }

    @Test func tiesKeepAStableOrder() throws {
        var tracker = ProcessTracker()
        let scan = ProcessScan(processes: [process(3, cpu: 0, memory: 5), process(1, cpu: 0, memory: 5), process(2, cpu: 0, memory: 5)], hiddenCount: 0)
        _ = tracker.update(scan, at: start)
        let result = tracker.update(scan, at: start.addingTimeInterval(2))
        #expect(try #require(result).byMemory.map(\.pid) == [1, 2, 3])
    }

    @Test func ranksMemoryByFootprint() throws {
        var tracker = ProcessTracker(limit: 2)
        let scan = ProcessScan(processes: [process(1, cpu: 0, memory: 10), process(2, cpu: 0, memory: 30), process(3, cpu: 0, memory: 20)], hiddenCount: 0)
        _ = tracker.update(scan, at: start)
        let result = tracker.update(scan, at: start.addingTimeInterval(2))
        #expect(try #require(result).byMemory.map(\.pid) == [2, 3])
    }
}

struct DarwinProcessReaderTests {
    private func ownCPUSeconds() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
    }

    /// Catches a wrong Mach-tick conversion, which would make every percentage ~40× off.
    @Test func cpuTimeMatchesGetrusage() throws {
        let reader = DarwinProcessReader()
        let me = getpid()
        let before = try #require(reader.scan().processes.first { $0.pid == me })
        let ownBefore = ownCPUSeconds()
        let end = Date().addingTimeInterval(0.3)
        var x = 0.0
        while Date() < end { x += sin(x) }
        let after = try #require(reader.scan().processes.first { $0.pid == me })
        let measured = Double(after.cpuNanoseconds - before.cpuNanoseconds) / 1e9
        let expected = ownCPUSeconds() - ownBefore
        #expect(abs(measured - expected) < max(0.05, expected * 0.15), "rusage \(measured) s vs getrusage \(expected) s (x=\(x))")
        #expect(after.footprintBytes > 0)
    }

    @Test func attributesProcessesToTheirResponsibleApp() throws {
        // The test runner is started by Xcode or a terminal, so macOS holds another process responsible for it.
        let me = try #require(DarwinProcessReader().scan().processes.first { $0.pid == getpid() })
        #expect(me.responsiblePid > 0)
    }

    @Test func scanIsCheapAndCountsHiddenProcesses() {
        let reader = DarwinProcessReader()
        let started = Date()
        let scan = reader.scan()
        #expect(Date().timeIntervalSince(started) < 0.05)
        #expect(scan.processes.count > 10)
        // launchd and WindowServer are root-owned, so a normal user always has hidden processes.
        #expect(scan.hiddenCount > 0)
        #expect(reader.name(of: getpid()) != nil)
    }
}

struct ProcessNameTests {
    @Test func prefersProcessNameOverVersionedExecutable() {
        #expect(DarwinProcessReader.displayName(processName: "claude", executablePath: "/Users/x/.local/share/claude/versions/2.1.310") == "claude")
    }

    @Test func usesExecutableNameToUndoTruncation() {
        #expect(DarwinProcessReader.displayName(processName: "com.apple.WebKi", executablePath: "/System/x/com.apple.WebKit.WebContent")
            == "com.apple.WebKit.WebContent")
        #expect(DarwinProcessReader.displayName(processName: "mediaanalysisd", executablePath: nil) == "mediaanalysisd")
        #expect(DarwinProcessReader.displayName(processName: "averylongname123", executablePath: "/bin/other") == "averylongname123")
    }
}

struct ProcessFormatTests {
    @Test func formatsProcessValues() {
        #expect(MetricFormat.processCPU(0.382) == "38.2%")
        #expect(MetricFormat.processCPU(2.0) == "200.0%")
        #expect(MetricFormat.bytes(29_360_128) == "28 MB")
        #expect(MetricFormat.bytes(5_153_960_755) == "4.8 GB")
    }
}

struct SamplerProcessTests {
    private final class Reader: SystemReading, @unchecked Sendable {
        func cpuTicks() throws -> [CoreTicks] { [CoreTicks(user: 0, system: 0, idle: 0, nice: 0)] }
        func memoryCounters() throws -> MemoryCounters { throw HardwareError.sysctl("unused") }
        func thermalLevel() -> ThermalLevel { .nominal }
        func loadAverage() -> LoadAverage? { nil }
        func uptime(now: Date) -> TimeInterval? { nil }
    }

    private final class Processes: ProcessReading, @unchecked Sendable {
        // Accessed only from the Sampler actor, one call at a time.
        var scans: [ProcessScan]
        var nameLookups = 0
        init(_ scans: [ProcessScan]) { self.scans = scans }
        func scan() -> ProcessScan { scans.count > 1 ? scans.removeFirst() : scans[0] }
        func name(of pid: Int32) -> String? {
            nameLookups += 1
            return pid == 2 ? nil : "proc\(pid)"
        }
        func responsiblePid(of pid: Int32) -> Int32 { pid }
    }

    @Test func namesTopProcessesAndSkipsOnesThatExited() async throws {
        let counters = { (cpu: UInt64) in
            [ProcessCounters(pid: 1, startTime: 1, cpuNanoseconds: cpu, footprintBytes: 5, energyNanojoules: 0),
             ProcessCounters(pid: 2, startTime: 1, cpuNanoseconds: cpu * 2, footprintBytes: 9, energyNanojoules: 0)]
        }
        let reader = Processes([ProcessScan(processes: counters(0), hiddenCount: 7), ProcessScan(processes: counters(2_000_000_000), hiddenCount: 7),
                                ProcessScan(processes: counters(4_000_000_000), hiddenCount: 7)])
        let sampler = Sampler(reader: Reader(), energyReader: nil, processReader: reader, coreKinds: [])
        let start = Date(timeIntervalSinceReferenceDate: 0)
        #expect(await sampler.sample(at: start).processes == .unavailable(reason: "Collecting first sample"))
        let list = try #require(await sampler.sample(at: start.addingTimeInterval(2)).processes.value)
        // pid 2 exited before its name could be read, so it's dropped rather than shown unnamed.
        #expect(list.byCPU.map(\.name) == ["proc1"])
        #expect(list.byCPU.first?.cpu == 1)
        #expect(list.hiddenCount == 7)
        let lookups = reader.nameLookups
        _ = await sampler.sample(at: start.addingTimeInterval(4))
        // proc1's name is cached; only the unnamed pid 2 is looked up again.
        #expect(reader.nameLookups == lookups + 1)
    }
}
