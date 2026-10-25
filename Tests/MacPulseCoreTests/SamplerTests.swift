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

private final class FakeEnergyReader: EnergyReading, @unchecked Sendable {
    // Accessed only from the Sampler actor, one call at a time.
    var samples: [[PowerComponent: Int64]]

    init(samples: [[PowerComponent: Int64]]) {
        self.samples = samples
    }

    func energyCounters() throws -> EnergyCounters {
        guard !samples.isEmpty else { throw HardwareError.ioReport("no samples") }
        return EnergyCounters(nanojoules: samples.removeFirst())
    }
}

private final class FakePrivilegedPower: PrivilegedPowerSource, @unchecked Sendable {
    // Accessed only from the Sampler actor, one call at a time.
    var running = false
    var sample: PowermetricsSample?

    func start() { running = true }
    func stop() { running = false }
    func latestSample(at date: Date) -> PowermetricsSample? { running ? sample : nil }
}

struct SamplerTests {
    private let idle = [CoreTicks(user: 0, system: 0, idle: 0, nice: 0)]
    private let half = [CoreTicks(user: 50, system: 0, idle: 50, nice: 0)]

    @Test func firstSampleWithoutBaselineIsUnavailable() async {
        let sampler = Sampler(reader: FakeReader(tickSamples: [idle, half]), energyReader: nil, coreKinds: [.performance])
        let first = await sampler.sample()
        #expect(first.cpu == .unavailable(reason: "Collecting first sample"))
        let second = await sampler.sample()
        #expect(second.cpu.value?.total == 0.5)
    }

    @Test func primedSamplerReportsLoadImmediately() async {
        let sampler = Sampler(reader: FakeReader(tickSamples: [idle, half]), energyReader: nil, coreKinds: [.performance])
        await sampler.prime()
        let snapshot = await sampler.sample()
        #expect(snapshot.cpu.value?.performance == 0.5)
        #expect(snapshot.memory.value?.usedFraction == 0.5)
        #expect(snapshot.thermal == .fair)
        #expect(snapshot.uptime == 60)
    }

    @Test func readerErrorsBecomeUnavailableReadings() async {
        let reader = FakeReader(tickSamples: [], memoryError: .sysctl("hw.memsize"))
        let snapshot = await Sampler(reader: reader, energyReader: nil, coreKinds: []).sample()
        #expect(snapshot.cpu == .unavailable(reason: "host_processor_info failed (5)"))
        #expect(snapshot.memory == .unavailable(reason: "sysctl hw.memsize unavailable"))
        #expect(snapshot.power[.cpu].unavailableReason?.contains("IOReport") == true)
    }

    @Test func primedSamplerReportsPowerFromEnergyReader() async {
        let energy = FakeEnergyReader(samples: [[.cpu: 0, .gpu: 0], [.cpu: 1, .gpu: 1], [.cpu: 4_000_000_001, .gpu: 200_000_001]])
        let sampler = Sampler(reader: FakeReader(tickSamples: [idle, half, half]), energyReader: energy, coreKinds: [])
        let start = Date(timeIntervalSinceReferenceDate: 0)
        await sampler.prime(at: start)
        // The first change only shows the counters are live.
        #expect(await sampler.sample(at: start.addingTimeInterval(2)).power[.cpu] == .unavailable(reason: "Collecting first sample"))
        let snapshot = await sampler.sample(at: start.addingTimeInterval(4))
        #expect(snapshot.power[.cpu] == .value(2))
        #expect(snapshot.power[.gpu] == .value(0.1))
    }

    @Test func skippingPowerDropsTheBaseline() async {
        let energy = FakeEnergyReader(samples: [[.cpu: 0, .gpu: 0], [.cpu: 4_000_000_000, .gpu: 0], [.cpu: 8_000_000_000, .gpu: 0], [.cpu: 12_000_000_000, .gpu: 0]])
        let sampler = Sampler(reader: FakeReader(tickSamples: [idle, half, half, half, half]), energyReader: energy, coreKinds: [])
        let start = Date(timeIntervalSinceReferenceDate: 0)
        await sampler.prime(at: start)
        let hidden = await sampler.sample(at: start.addingTimeInterval(2), detail: [])
        #expect(hidden.power[.cpu] == .unavailable(reason: Sampler.notSampledReason))
        let resumed = await sampler.sample(at: start.addingTimeInterval(4))
        #expect(resumed.power[.cpu] == .unavailable(reason: "Collecting first sample"))
        #expect(await sampler.sample(at: start.addingTimeInterval(6)).power[.cpu] == .unavailable(reason: "Collecting first sample"))
        let live = await sampler.sample(at: start.addingTimeInterval(8))
        #expect(live.power[.cpu] == .value(2))
    }

    @Test func privilegedPowerRunsOnlyWhilePowerIsShown() async {
        let privileged = FakePrivilegedPower()
        privileged.sample = PowermetricsSample(elapsed: 1, watts: [.cpu: 3])
        let sampler = Sampler(reader: FakeReader(tickSamples: [idle, half, half, half]), energyReader: nil,
                              privilegedPower: privileged, coreKinds: [])
        await sampler.prime()
        #expect(!privileged.running)
        let shown = await sampler.sample()
        #expect(shown.power[.cpu] == .value(3))
        #expect(shown.power.sources[.cpu] == .powermetrics)
        #expect(shown.power[.gpu].unavailableReason?.contains("IOReport") == true)
        _ = await sampler.sample(detail: [])
        #expect(!privileged.running)
    }

    @Test func historyReadKeepsItsOwnPowerBaseline() async {
        // Reads: prime, then three history reads a minute apart. Only the GPU counter advances.
        let energy = FakeEnergyReader(samples: [
            [.cpu: 1, .gpu: 0], [.cpu: 1, .gpu: 0], [.cpu: 1, .gpu: 60_000_000_000], [.cpu: 1, .gpu: 120_000_000_000],
        ])
        let sampler = Sampler(reader: FakeReader(tickSamples: Array(repeating: half, count: 6)), energyReader: energy, coreKinds: [])
        let start = Date(timeIntervalSinceReferenceDate: 0)
        await sampler.prime(at: start)
        #expect(await sampler.sample(at: start.addingTimeInterval(60), detail: .history).power[.gpu]
            == .unavailable(reason: "Collecting first sample"))
        // Ordinary samples in between read no counters and don't reset the history baseline.
        #expect(await sampler.sample(at: start.addingTimeInterval(62), detail: []).power[.gpu]
            == .unavailable(reason: Sampler.notSampledReason))
        // The first change after a baseline is discarded.
        #expect(await sampler.sample(at: start.addingTimeInterval(120), detail: .history).power[.gpu]
            == .unavailable(reason: "Collecting first sample"))
        let live = await sampler.sample(at: start.addingTimeInterval(180), detail: .history)
        #expect(live.power[.gpu] == .value(1))
        #expect(live.processes == .unavailable(reason: Sampler.notSampledReason))
    }

    @Test @MainActor func storeReadsHistoryOnceAMinute() {
        let store = MetricsStore(machine: MachineInfo(chipName: nil, physicalMemory: nil, coreKinds: []),
                                 sampler: Sampler(reader: FakeReader(tickSamples: []), energyReader: nil, coreKinds: []))
        let start = Date(timeIntervalSinceReferenceDate: 0)
        #expect(store.loopDetail(at: start) == .history)
        #expect(store.loopDetail(at: start.addingTimeInterval(2)) == [])
        store.visibleDetail = .network
        #expect(store.loopDetail(at: start.addingTimeInterval(58)) == .network)
        #expect(store.loopDetail(at: start.addingTimeInterval(60)) == [.network, .history])
        // A clock stepping back reads again rather than waiting out the difference.
        #expect(store.loopDetail(at: start.addingTimeInterval(30)) == [.network, .history])
        store.keepsHistoryWhileClosed = false
        #expect(store.loopDetail(at: start.addingTimeInterval(200)) == .network)
    }

    @Test @MainActor func storeAddsExtrasAndAlertReadings() {
        let store = MetricsStore(machine: MachineInfo(chipName: nil, physicalMemory: nil, coreKinds: []),
                                 sampler: Sampler(reader: FakeReader(tickSamples: []), energyReader: nil, coreKinds: []))
        store.keepsHistoryWhileClosed = false
        store.backgroundDetail = .power
        var alerts = AlertSettings()
        alerts.temperatureEnabled = true
        store.alertSettings = alerts
        #expect(store.loopDetail(at: .now) == [.power, .sensors])
    }

    @Test @MainActor func storeDeliversAlertsAndResizesMinuteHistories() {
        let store = MetricsStore(machine: MachineInfo(chipName: nil, physicalMemory: nil, coreKinds: []),
                                 sampler: Sampler(reader: FakeReader(tickSamples: []), energyReader: nil, coreKinds: []))
        var alerts = AlertSettings()
        alerts.cpuEnabled = true
        alerts.cpuSeconds = 0
        store.alertSettings = alerts
        var delivered: [AlertKind] = []
        store.onAlert = { delivered.append($0.kind) }
        let load = CPULoad(user: 0.95, system: 0, perCore: [], performance: nil, efficiency: nil)
        store.apply(SystemSnapshot(date: .now, cpu: .value(load), memory: .unavailable(reason: "x"), thermal: .nominal, power: .unavailable("x"), sensors: .unavailable("x"), processes: .unavailable(reason: "x"), network: .unavailable(reason: "x"), networkDetails: .unavailable(reason: "x"), networkApps: .unavailable(reason: "x"), loadAverage: nil, uptime: nil))
        #expect(delivered == [.cpu])

        #expect(store.cpuHistory.capacity == 30)
        store.interval = .seconds(1)
        #expect(store.cpuHistory.capacity == 60)
        #expect(store.cpuHistory.elements == [0.95])
        store.interval = .seconds(5)
        #expect(store.downloadHistory.capacity == 12)
    }

    @Test @MainActor func loopWaitsAfterARecentSample() {
        let store = MetricsStore(machine: MachineInfo(chipName: nil, physicalMemory: nil, coreKinds: []),
                                 sampler: Sampler(reader: FakeReader(tickSamples: []), energyReader: nil, coreKinds: []))
        let start = Date(timeIntervalSinceReferenceDate: 0)
        #expect(store.waitBeforeSampling(at: start) == nil)
        store.apply(SystemSnapshot(date: start, cpu: .unavailable(reason: "x"), memory: .unavailable(reason: "x"), thermal: .nominal, power: .unavailable("x"), sensors: .unavailable("x"), processes: .unavailable(reason: "x"), network: .unavailable(reason: "x"), networkDetails: .unavailable(reason: "x"), networkApps: .unavailable(reason: "x"), loadAverage: nil, uptime: nil))
        #expect(store.waitBeforeSampling(at: start.addingTimeInterval(0.2)) == .milliseconds(1_800))
        #expect(store.waitBeforeSampling(at: start.addingTimeInterval(1.6)) == nil)
        #expect(store.waitBeforeSampling(at: start.addingTimeInterval(-5)) == nil)
    }

    @Test func coreCountChangeIsReported() async {
        let two = idle + idle
        let sampler = Sampler(reader: FakeReader(tickSamples: [idle, two]), energyReader: nil, coreKinds: [])
        await sampler.prime()
        #expect(await sampler.sample().cpu == .unavailable(reason: "CPU count changed between samples"))
    }

    @Test @MainActor func storeRecordsHistoryOnlyForValidReadings() {
        let store = MetricsStore(machine: MachineInfo(chipName: nil, physicalMemory: nil, coreKinds: []),
                                 sampler: Sampler(reader: FakeReader(tickSamples: []), energyReader: nil, coreKinds: []))
        let load = CPULoad(user: 0.2, system: 0.1, perCore: [], performance: nil, efficiency: nil)
        store.apply(SystemSnapshot(date: .now, cpu: .value(load), memory: .unavailable(reason: "x"), thermal: .nominal, power: .unavailable("x"), sensors: .unavailable("x"), processes: .unavailable(reason: "x"), network: .unavailable(reason: "x"), networkDetails: .unavailable(reason: "x"), networkApps: .unavailable(reason: "x"), loadAverage: nil, uptime: nil))
        store.apply(SystemSnapshot(date: .now, cpu: .unavailable(reason: "x"), memory: .unavailable(reason: "x"), thermal: .nominal, power: .unavailable("x"), sensors: .unavailable("x"), processes: .unavailable(reason: "x"), network: .unavailable(reason: "x"), networkDetails: .unavailable(reason: "x"), networkApps: .unavailable(reason: "x"), loadAverage: nil, uptime: nil))
        #expect(store.cpuHistory.elements.count == 1)
        #expect(abs((store.cpuHistory.last ?? 0) - 0.3) < 1e-9)
        // The Dashboard history keeps every sample, gaps included.
        let recent = store.history.recentPoints(now: .now)
        #expect(recent.count == 2)
        #expect(recent.last?.cpu == .unavailable(reason: "x"))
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
