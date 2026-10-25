import Foundation
import Testing
@testable import MacPulseCore

struct EnergyTrackerTests {
    private let start = Date(timeIntervalSinceReferenceDate: 0)

    private func counters(cpu: Int64?, gpu: Int64? = nil, ane: Int64? = 0, dram: Int64? = 0) -> EnergyCounters {
        var values: [PowerComponent: Int64] = [:]
        values[.cpu] = cpu
        values[.gpu] = gpu
        values[.neuralEngine] = ane
        values[.memory] = dram
        return EnergyCounters(nanojoules: values)
    }

    @Test func firstUpdateIsCollecting() {
        var tracker = EnergyTracker()
        let power = tracker.update(counters(cpu: 0, gpu: 0), at: start)
        #expect(power[.cpu] == .unavailable(reason: "Collecting first sample"))
        #expect(power[.gpu] == .unavailable(reason: "Collecting first sample"))
    }

    /// The first change after a baseline only confirms the counter is live; the second gives watts.
    @Test func convertsEnergyDeltaToWattsOverTheInterval() {
        var tracker = EnergyTracker()
        _ = tracker.update(counters(cpu: -1, gpu: -1, ane: 0, dram: 0), at: start.addingTimeInterval(-4))
        _ = tracker.update(counters(cpu: 0, gpu: 0, ane: 0, dram: 0), at: start)
        let power = tracker.update(counters(cpu: 20_000_000_000, gpu: 700_000_000, ane: 0, dram: 3_200_000_000),
                                   at: start.addingTimeInterval(2))
        #expect(power[.cpu] == .value(10))
        #expect(power[.gpu] == .value(0.35))
        #expect(power[.neuralEngine] == .value(0))
        #expect(power[.memory] == .value(1.6))
        #expect(power.total == 11.95)
    }

    /// Two samples moments apart (an on-screen sample right before a loop tick) must not turn one counter step into a spike.
    @Test func veryShortWindowKeepsTheBaseline() {
        var tracker = EnergyTracker()
        _ = tracker.update(counters(cpu: 0, gpu: 0), at: start)
        _ = tracker.update(counters(cpu: 1, gpu: 1), at: start.addingTimeInterval(2))
        let live = tracker.update(counters(cpu: 2_000_000_001, gpu: 400_000_001), at: start.addingTimeInterval(4))
        #expect(live[.gpu] == .value(0.2))
        let quick = tracker.update(counters(cpu: 2_200_000_001, gpu: 620_000_001), at: start.addingTimeInterval(4.01))
        #expect(quick[.gpu] == .value(0.2))
        // The baseline stayed at 4 s, so the next reading covers the whole 2 s.
        let next = tracker.update(counters(cpu: 4_000_000_001, gpu: 820_000_001), at: start.addingTimeInterval(6))
        #expect(next[.gpu] == .value(0.21))
    }

    @Test func flatCPUCounterNeverReportsZeroWatts() {
        var tracker = EnergyTracker(staleAfter: 10)
        _ = tracker.update(counters(cpu: 5, dram: 5), at: start)
        let early = tracker.update(counters(cpu: 5, dram: 5), at: start.addingTimeInterval(2))
        #expect(early[.cpu] == .unavailable(reason: "Collecting first sample"))
        #expect(early[.memory] == .unavailable(reason: "Collecting first sample"))
        let late = tracker.update(counters(cpu: 5, dram: 5), at: start.addingTimeInterval(12))
        #expect(late[.cpu] == .unavailable(reason: tracker.frozenReason))
        #expect(late[.memory] == .unavailable(reason: tracker.frozenReason))
    }

    @Test func jumpAfterLongFreezeIsDiscardedNotShownAsSpike() {
        var tracker = EnergyTracker(staleAfter: 10)
        _ = tracker.update(counters(cpu: 0), at: start)
        let jump = tracker.update(counters(cpu: 665_000_000_000), at: start.addingTimeInterval(100))
        #expect(jump[.cpu] == .unavailable(reason: tracker.frozenReason))
        // A live counter afterwards is measured from the jump, not from before it.
        let live = tracker.update(counters(cpu: 665_000_000_000 + 8_000_000_000), at: start.addingTimeInterval(102))
        #expect(live[.cpu] == .value(4))
    }

    @Test func flatCounterAfterJumpDoesNotRevivePreLiveReading() {
        var tracker = EnergyTracker(staleAfter: 10)
        _ = tracker.update(counters(cpu: -1), at: start.addingTimeInterval(-2))
        _ = tracker.update(counters(cpu: 0), at: start)
        let live = tracker.update(counters(cpu: 10_000_000_000), at: start.addingTimeInterval(2))
        #expect(live[.cpu] == .value(5))
        _ = tracker.update(counters(cpu: 10_000_000_000), at: start.addingTimeInterval(20))
        _ = tracker.update(counters(cpu: 900_000_000_000), at: start.addingTimeInterval(100))
        let flatAfterJump = tracker.update(counters(cpu: 900_000_000_000), at: start.addingTimeInterval(102))
        #expect(flatAfterJump[.cpu] == .unavailable(reason: tracker.frozenReason))
    }

    @Test func flatCounterAfterResetStaysUnavailable() {
        var tracker = EnergyTracker(staleAfter: 10)
        _ = tracker.update(counters(cpu: 0), at: start)
        _ = tracker.update(counters(cpu: 4_000_000_000), at: start.addingTimeInterval(2))
        _ = tracker.update(counters(cpu: 10), at: start.addingTimeInterval(4))
        let flat = tracker.update(counters(cpu: 10), at: start.addingTimeInterval(6))
        #expect(flat[.cpu] == .unavailable(reason: "Energy counter reset"))
    }

    @Test func keepsLastReadingWhileCounterIsSlowerThanSampling() {
        var tracker = EnergyTracker(staleAfter: 10)
        _ = tracker.update(counters(cpu: -1), at: start.addingTimeInterval(-2))
        _ = tracker.update(counters(cpu: 0), at: start)
        _ = tracker.update(counters(cpu: 6_000_000_000), at: start.addingTimeInterval(2))
        let unchanged = tracker.update(counters(cpu: 6_000_000_000), at: start.addingTimeInterval(4))
        #expect(unchanged[.cpu] == .value(3))
    }

    @Test func gpuIsTrackedIndependentlyOfFrozenCPU() {
        var tracker = EnergyTracker(staleAfter: 10)
        _ = tracker.update(counters(cpu: 1, gpu: 0), at: start)
        let power = tracker.update(counters(cpu: 1, gpu: 400_000_000), at: start.addingTimeInterval(12))
        #expect(power[.cpu] == .unavailable(reason: tracker.frozenReason))
        #expect(power[.gpu] == .unavailable(reason: tracker.frozenReason))
        let next = tracker.update(counters(cpu: 1, gpu: 1_200_000_000), at: start.addingTimeInterval(14))
        #expect(next[.gpu] == .value(0.4))
        #expect(next[.cpu] == .unavailable(reason: tracker.frozenReason))
    }

    @Test func missingComponentIsNotReported() {
        var tracker = EnergyTracker()
        let power = tracker.update(counters(cpu: 0, gpu: nil), at: start)
        #expect(power[.gpu] == .unavailable(reason: "Not reported by this Mac"))
        #expect(power.total == nil)
    }

    /// Seen on macOS 27: the System page opened while IOReport was frozen, then powermetrics woke the counters,
    /// which caught up in one jump. 2 s after the baseline that read 482 W of CPU and 59 W of memory.
    @Test func firstChangeAfterBaselineIsNotTrusted() {
        var tracker = EnergyTracker(staleAfter: 10)
        _ = tracker.update(counters(cpu: 1_000, dram: 1_000), at: start)
        let jump = tracker.update(counters(cpu: 1_000 + 965_400_000_000, dram: 1_000 + 117_800_000_000), at: start.addingTimeInterval(2))
        #expect(jump[.cpu] == .unavailable(reason: "Collecting first sample"))
        #expect(jump[.memory] == .unavailable(reason: "Collecting first sample"))
        #expect(jump.total == nil)
        let live = tracker.update(counters(cpu: 1_000 + 965_400_000_000 + 4_000_000_000, dram: 1_000 + 117_800_000_000 + 600_000_000),
                                  at: start.addingTimeInterval(4))
        #expect(live[.cpu] == .value(2))
        #expect(live[.memory] == .value(0.3))
    }

    @Test func counterResetIsReportedAndRebased() {
        var tracker = EnergyTracker()
        _ = tracker.update(counters(cpu: 100), at: start)
        let reset = tracker.update(counters(cpu: 10), at: start.addingTimeInterval(2))
        #expect(reset[.cpu] == .unavailable(reason: "Energy counter reset"))
        let after = tracker.update(counters(cpu: 2_000_000_010), at: start.addingTimeInterval(4))
        #expect(after[.cpu] == .value(1))
    }
}

struct EnergyChannelTests {
    @Test(arguments: [
        ("CPU Energy", PowerComponent.cpu), ("GPU Energy", .gpu), ("ANE0", .neuralEngine), ("ANE1", .neuralEngine),
        ("DRAM0", .memory),
    ])
    func mapsKnownChannels(name: String, component: PowerComponent) {
        #expect(EnergyChannel.component(forChannel: name) == component)
    }

    @Test(arguments: ["GPU0", "EACC_CPU", "ANE", "DRAM0_SRAM", "ANE0 SRAM", "PACC0_CPU"])
    func ignoresOtherChannels(name: String) {
        #expect(EnergyChannel.component(forChannel: name) == nil)
    }

    @Test func normalisesUnits() {
        #expect(EnergyChannel.nanojoulesPerUnit("mJ") == 1_000_000)
        #expect(EnergyChannel.nanojoulesPerUnit("uJ") == 1_000)
        #expect(EnergyChannel.nanojoulesPerUnit("nJ") == 1)
        #expect(EnergyChannel.nanojoulesPerUnit("W") == nil)
    }
}

struct IOReportEnergyReaderTests {
    @Test func readsLiveCountersOnThisMac() throws {
        let reader = try #require(IOReportEnergyReader())
        let counters = try reader.energyCounters()
        #expect(counters.nanojoules[.cpu] != nil)
        #expect(counters.nanojoules[.gpu] != nil)
    }
}
