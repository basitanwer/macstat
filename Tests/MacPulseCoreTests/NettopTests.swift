import Foundation
import Testing
@testable import MacPulseCore

/// Shape of real `nettop -L 1 -n -x -J bytes_in,bytes_out` output from this Mac (macOS 27.0.1), with the
/// addresses replaced by documentation ranges.
private let capture = """
,bytes_in,bytes_out,
kernel_task.0,65243,52822,
tcp4 192.0.2.7:54480<->198.51.100.70:445,65243,52822,
launchd.1,0,0,
tcp4 127.0.0.1:8021<->*:*,,,
tcp6 ::1.8021<->*.*,,,
syslogd.584,0,308,
udp4 *:63358<->*:*,0,308,
mDNSResponder.678,18532849,1355912,
udp6 *.5353<->*.*,8893290,360381,
udp4 *:*<->*:*,9000000,900000,
udp4 *:*<->*:*,639559,95531,
2.1.310.88567,2974421,154524,
quic6 2001:db8::100.62000<->2001:db8:1::9.443,2974421,154524,
Spotify Helper.3004,10606,11933,
tcp4 192.0.2.100:57136<->198.51.100.135:443,10606,11933,

"""

struct NettopParserTests {
    @Test func parsesProcessesAndConnections() throws {
        let processes = try #require(NettopParser.parse(capture))
        #expect(processes.map(\.name) == ["kernel_task", "launchd", "syslogd", "mDNSResponder", "2.1.310", "Spotify Helper"])
        #expect(processes.map(\.pid) == [0, 1, 584, 678, 88567, 3004])
        #expect(processes[0].connections == [.init(endpoints: "tcp4 192.0.2.7:54480<->198.51.100.70:445", bytesIn: 65243, bytesOut: 52822)])
        #expect(processes[4].connections.first?.endpoints.hasPrefix("quic6 ") == true)
    }

    @Test func listeningSocketsCountAsZero() throws {
        let launchd = try #require(NettopParser.parse(capture)?[1])
        #expect(launchd.connections.map(\.bytesIn) == [0, 0])
    }

    @Test func duplicateEndpointsAreAddedTogether() throws {
        let mdns = try #require(NettopParser.parse(capture)?[3])
        #expect(mdns.connections.count == 2)
        #expect(mdns.connections[1] == .init(endpoints: "udp4 *:*<->*:*", bytesIn: 9_639_559, bytesOut: 995_531))
    }

    @Test func headerOnlyMeansNoTraffic() {
        #expect(NettopParser.parse(",bytes_in,bytes_out,\n") == [])
    }

    @Test(arguments: [
        "",
        "kernel_task.0,1,2,\n",                                         // no header
        ",bytes_in,bytes_out,time,\nkernel_task.0,1,2,3,\n",           // different columns
        ",bytes_in,bytes_out,\nkernel_task.0,1,2\n",                    // no trailing comma
        ",bytes_in,bytes_out,\nkernel_task.0,1.5 KiB,2,\n",             // not raw numbers
        ",bytes_in,bytes_out,\nkernel_task,1,2,\n",                     // no pid
        ",bytes_in,bytes_out,\ntcp4 192.0.2.1:1<->198.51.100.1:2,1,2,\n", // connection before any process
    ])
    func rejectsUnexpectedOutput(_ output: String) {
        #expect(NettopParser.parse(output) == nil)
    }
}

private func process(_ name: String, _ pid: Int32, _ connections: [(String, UInt64, UInt64)]) -> NettopParser.Process {
    NettopParser.Process(name: name, pid: pid, connections: connections.map { .init(endpoints: $0.0, bytesIn: $0.1, bytesOut: $0.2) })
}

struct ConnectionTrafficTrackerTests {
    private let start = Date(timeIntervalSinceReferenceDate: 0)

    @Test func firstSampleIsABaseline() {
        var tracker = ConnectionTrafficTracker()
        #expect(tracker.update([process("curl", 9, [("tcp4 a<->b", 100, 10)])], at: start) == nil)
    }

    @Test func growthOfOpenConnections() {
        var tracker = ConnectionTrafficTracker()
        _ = tracker.update([process("Safari", 9, [("tcp4 a<->b", 1_000, 100), ("tcp4 a<->c", 0, 0)])], at: start)
        let rates = tracker.update([process("Safari", 9, [("tcp4 a<->b", 5_000, 300), ("tcp4 a<->c", 2_000, 100)])], at: start.addingTimeInterval(2))
        #expect(rates == [.init(pid: 9, name: "Safari", downloadBytesPerSecond: 3_000, uploadBytesPerSecond: 150)])
    }

    /// The case that rules out per-process totals: a process's total fell from 36.7 MB to 0 when its download closed.
    @Test func closedConnectionDoesNotMakeTheRateNegative() {
        var tracker = ConnectionTrafficTracker()
        _ = tracker.update([process("Python", 9, [("tcp4 a<->b", 36_679_737, 1_784), ("tcp4 a<->idle", 0, 0)])], at: start)
        let rates = tracker.update([process("Python", 9, [("tcp4 a<->idle", 0, 0)])], at: start.addingTimeInterval(2))
        #expect(rates == [.init(pid: 9, name: "Python", downloadBytesPerSecond: 0, uploadBytesPerSecond: 0)])
    }

    @Test func newConnectionCountsInFull() {
        var tracker = ConnectionTrafficTracker()
        _ = tracker.update([process("Python", 9, [("tcp4 a<->idle", 0, 0)])], at: start)
        let rates = tracker.update([process("Python", 9, [("tcp4 a<->idle", 0, 0), ("tcp4 a<->new", 4_000, 200)])], at: start.addingTimeInterval(2))
        #expect(rates?.first?.downloadBytesPerSecond == 2_000)
    }

    @Test func processRowDisappearingAndReturning() {
        var tracker = ConnectionTrafficTracker()
        _ = tracker.update([process("ssh", 9, [("tcp4 a<->b", 500, 500)])], at: start)
        #expect(tracker.update([], at: start.addingTimeInterval(2)) == [])
        // Back with the same endpoints: it's a new connection as far as the last sample knows.
        #expect(tracker.update([process("ssh", 9, [("tcp4 a<->b", 900, 500)])], at: start.addingTimeInterval(4))?.first?.downloadBytesPerSecond == 450)
    }

    @Test func reusedPidWithAnotherNameIsAnotherProcess() {
        var tracker = ConnectionTrafficTracker()
        _ = tracker.update([process("old", 9, [("tcp4 a<->b", 10_000, 0)])], at: start)
        let rates = tracker.update([process("new", 9, [("tcp4 a<->b", 2_000, 0)])], at: start.addingTimeInterval(2))
        #expect(rates == [.init(pid: 9, name: "new", downloadBytesPerSecond: 1_000, uploadBytesPerSecond: 0)])
    }

    @Test func shrinkingDuplicateEndpointCountsOnlyGrowth() {
        var tracker = ConnectionTrafficTracker()
        _ = tracker.update([process("mDNSResponder", 678, [("udp4 *:*<->*:*", 9_000, 900)])], at: start)
        let rates = tracker.update([process("mDNSResponder", 678, [("udp4 *:*<->*:*", 600, 950)])], at: start.addingTimeInterval(2))
        #expect(rates == [.init(pid: 678, name: "mDNSResponder", downloadBytesPerSecond: 0, uploadBytesPerSecond: 25)])
    }

    @Test func gapStartsANewBaseline() {
        var tracker = ConnectionTrafficTracker()
        _ = tracker.update([process("curl", 9, [("tcp4 a<->b", 0, 0)])], at: start)
        #expect(tracker.update([process("curl", 9, [("tcp4 a<->b", 1_000, 0)])], at: start.addingTimeInterval(60)) == nil)
        #expect(tracker.update([process("curl", 9, [("tcp4 a<->b", 3_000, 0)])], at: start.addingTimeInterval(62))?.first?.downloadBytesPerSecond == 1_000)
    }
}

struct NetworkAppListTests {
    private func rate(_ pid: Int32, _ name: String, down: Double, up: Double) -> ConnectionTrafficTracker.Rate {
        .init(pid: pid, name: name, downloadBytesPerSecond: down, uploadBytesPerSecond: up)
    }

    @Test func groupsHelpersUnderTheirApp() {
        let rates = [rate(10, "Spotify", down: 300, up: 2), rate(11, "Spotify Helper", down: 20, up: 0), rate(20, "mDNSResponder", down: 3, up: 1)]
        let list = NetworkAppList.ranking(rates, responsible: { $0 == 11 ? 10 : $0 }, name: { $0 == 10 ? "Spotify" : nil })
        #expect(list.byDownload == [
            AppTraffic(pid: 10, name: "Spotify", processCount: 2, downloadBytesPerSecond: 320, uploadBytesPerSecond: 2),
            AppTraffic(pid: 20, name: "mDNSResponder", processCount: 1, downloadBytesPerSecond: 3, uploadBytesPerSecond: 1),
        ])
        #expect(list.byUpload.map(\.pid) == [10, 20])
    }

    @Test func idleAppsAreLeftOutAndTheListIsCapped() {
        let rates = (1...8).map { rate(Int32($0), "p\($0)", down: Double($0), up: 0) }
        let list = NetworkAppList.ranking(rates, limit: 5, responsible: { $0 }, name: { _ in nil })
        #expect(list.byDownload.map(\.pid) == [8, 7, 6, 5, 4])
        #expect(list.byUpload.isEmpty)
    }

    @Test func responsibleAppWithoutTrafficOfItsOwnStillGetsAName() {
        // A terminal (pid 5) with no sockets, responsible for curl (pid 9).
        let list = NetworkAppList.ranking([rate(9, "curl", down: 100, up: 0)], responsible: { _ in 5 }, name: { $0 == 5 ? "Ghostty" : nil })
        #expect(list.byDownload.first?.name == "Ghostty")
        let unnamed = NetworkAppList.ranking([rate(9, "curl", down: 100, up: 0)], responsible: { _ in 5 }, name: { _ in nil })
        #expect(unnamed.byDownload.first?.name == "pid 5")
    }
}

private final class FakeTraffic: NetworkTrafficReading, @unchecked Sendable {
    // Accessed only from the Sampler actor, one call at a time.
    var outputs: [String]

    init(_ outputs: [String]) {
        self.outputs = outputs
    }

    func sample() throws -> String {
        guard !outputs.isEmpty else { throw HardwareError.command("nettop didn't finish (status 1)") }
        return outputs.removeFirst()
    }
}

private struct BareReader: SystemReading {
    func cpuTicks() throws -> [CoreTicks] { [] }
    func memoryCounters() throws -> MemoryCounters { throw HardwareError.sysctl("hw.memsize") }
    func thermalLevel() -> ThermalLevel { .nominal }
    func loadAverage() -> LoadAverage? { nil }
    func uptime(now: Date) -> TimeInterval? { nil }
}

struct SamplerNetworkAppsTests {
    private let start = Date(timeIntervalSinceReferenceDate: 0)
    private let first = ",bytes_in,bytes_out,\nSafari.9,0,0,\ntcp4 a<->b,0,0,\n"
    private let second = ",bytes_in,bytes_out,\nSafari.9,4000,0,\ntcp4 a<->b,4000,0,\n"

    @Test func ranksAppsOnlyOnTheNetworkPage() async {
        let traffic = FakeTraffic([first, second])
        let sampler = Sampler(reader: BareReader(), energyReader: nil, networkTraffic: traffic, coreKinds: [])
        #expect(await sampler.sample(at: start, detail: []).networkApps.value == nil)
        #expect(traffic.outputs.count == 2)
        _ = await sampler.sample(at: start, detail: .network)
        let list = await sampler.sample(at: start.addingTimeInterval(2), detail: .network).networkApps.value
        #expect(list?.byDownload.map(\.downloadBytesPerSecond) == [2_000])
        #expect(list?.byDownload.first?.name == "Safari")
    }

    @Test func unrecognisedOutputIsUnavailableNotGuessed() async {
        let sampler = Sampler(reader: BareReader(), energyReader: nil, networkTraffic: FakeTraffic(["Safari 4000 0\n"]), coreKinds: [])
        #expect(await sampler.sample(detail: .network).networkApps == .unavailable(reason: Sampler.unrecognisedNettopReason))
    }

    @Test func failedRunIsUnavailableWithTheReason() async {
        let sampler = Sampler(reader: BareReader(), energyReader: nil, networkTraffic: FakeTraffic([]), coreKinds: [])
        #expect(await sampler.sample(detail: .network).networkApps == .unavailable(reason: "nettop didn't finish (status 1)"))
    }
}

/// Live check: the real nettop on this macOS still produces output the parser accepts.
struct NettopReaderTests {
    @Test func liveOutputParses() throws {
        let output = try NettopReader().sample()
        let processes = try #require(NettopParser.parse(output))
        // Something always has a socket open (launchd listens), so empty output means the format changed.
        #expect(!processes.isEmpty)
    }
}
