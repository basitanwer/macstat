import Foundation
import Testing
@testable import MacPulseCore

private final class FakeReader: SystemReading, @unchecked Sendable {
    // Accessed only from the Sampler actor, one call at a time.
    var tickSamples: [[CoreTicks]]
    var memoryError: HardwareError?

    init(tickSamples: [[CoreTicks]], memoryError: HardwareError? = nil) {
        self.tickSamples = tickSamples
        self.memoryError = memoryError
    }

    func cpuTicks() throws -> [CoreTicks] {
        guard !tickSamples.isEmpty else { throw HardwareError.kernelCall("host_processor_info", 5) }
        return tickSamples.removeFirst()
    }

    func memoryCounters() throws -> MemoryCounters {
        if let memoryError { throw memoryError }
        return MemoryCounters(pageSize: 1, internalPages: 50, purgeablePages: 0, externalPages: 0, wiredPages: 0,
                              compressedPages: 0, totalBytes: 100, swapUsedBytes: 0, pressure: .normal)
    }

    func thermalLevel() -> ThermalLevel { .fair }
    func loadAverage() -> LoadAverage? { nil }
    func uptime(now: Date) -> TimeInterval? { 60 }
}

struct SamplerTests {
    private let idle = [CoreTicks(user: 0, system: 0, idle: 0, nice: 0)]
    private let half = [CoreTicks(user: 50, system: 0, idle: 50, nice: 0)]

    @Test func firstSampleWithoutBaselineIsUnavailable() async {
        let sampler = Sampler(reader: FakeReader(tickSamples: [idle, half]), coreKinds: [.performance])
        let first = await sampler.sample()
        #expect(first.cpu == .unavailable(reason: "Collecting first sample"))
        let second = await sampler.sample()
        #expect(second.cpu.value?.total == 0.5)
    }

    @Test func primedSamplerReportsLoadImmediately() async {
        let sampler = Sampler(reader: FakeReader(tickSamples: [idle, half]), coreKinds: [.performance])
        await sampler.prime()
        let snapshot = await sampler.sample()
        #expect(snapshot.cpu.value?.performance == 0.5)
        #expect(snapshot.memory.value?.usedFraction == 0.5)
        #expect(snapshot.thermal == .fair)
        #expect(snapshot.uptime == 60)
    }

    @Test func readerErrorsBecomeUnavailableReadings() async {
        let reader = FakeReader(tickSamples: [], memoryError: .sysctl("hw.memsize"))
        let snapshot = await Sampler(reader: reader, coreKinds: []).sample()
        #expect(snapshot.cpu == .unavailable(reason: "host_processor_info failed (5)"))
        #expect(snapshot.memory == .unavailable(reason: "sysctl hw.memsize unavailable"))
    }

    @Test func coreCountChangeIsReported() async {
        let two = idle + idle
        let sampler = Sampler(reader: FakeReader(tickSamples: [idle, two]), coreKinds: [])
        await sampler.prime()
        #expect(await sampler.sample().cpu == .unavailable(reason: "CPU count changed between samples"))
    }

    @Test @MainActor func storeRecordsHistoryOnlyForValidReadings() {
        let store = MetricsStore(machine: MachineInfo(chipName: nil, physicalMemory: nil, coreKinds: []),
                                 sampler: Sampler(reader: FakeReader(tickSamples: []), coreKinds: []))
        let load = CPULoad(user: 0.2, system: 0.1, perCore: [], performance: nil, efficiency: nil)
        store.apply(SystemSnapshot(date: .now, cpu: .value(load), memory: .unavailable(reason: "x"), thermal: .nominal, loadAverage: nil, uptime: nil))
        store.apply(SystemSnapshot(date: .now, cpu: .unavailable(reason: "x"), memory: .unavailable(reason: "x"), thermal: .nominal, loadAverage: nil, uptime: nil))
        #expect(store.cpuHistory.elements.count == 1)
        #expect(abs((store.cpuHistory.last ?? 0) - 0.3) < 1e-9)
    }
}

struct DarwinSystemReaderTests {
    @Test func readsLiveCounters() throws {
        let reader = DarwinSystemReader()
        let ticks = try reader.cpuTicks()
        #expect(ticks.count == MachineInfo.current().coreKinds.count)
        let memory = MemoryCalculator.usage(from: try reader.memoryCounters())
        #expect(memory.total > 0)
        #expect(memory.used > 0 && memory.used <= memory.total)
        #expect(reader.loadAverage() != nil)
        #expect((reader.uptime(now: .now) ?? 0) > 0)
    }
}
