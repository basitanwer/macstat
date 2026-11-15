import Foundation
import Testing
@testable import MacPulseCore

// Every source failing at once: each reading must come out unavailable with a reason, and nothing downstream
// (history, charts, diagnostics, alerts, the menu bar's minute histories) may turn that into a number.

private struct FailingSystemReader: SystemReading {
    func cpuTicks() throws -> [CoreTicks] { throw HardwareError.kernelCall("host_processor_info", 5) }
    func memoryCounters() throws -> MemoryCounters { throw HardwareError.sysctl("hw.memsize") }
    func thermalLevel() -> ThermalLevel { .nominal }
    func loadAverage() -> LoadAverage? { nil }
    func uptime(now: Date) -> TimeInterval? { nil }
}

private struct FailingEnergyReader: EnergyReading {
    func energyCounters() throws -> EnergyCounters { throw HardwareError.ioReport("no channels") }
}

private struct FailingNetworkReader: NetworkReading {
    func counters(for interface: String) throws -> InterfaceCounters { throw HardwareError.sysctl("net.link.generic") }
}

private struct FixedPrimaryInterface: PrimaryInterfaceSource {
    var primaryInterface: String? { "en0" }
}

private struct FailingTraffic: NetworkTrafficReading {
    func sample() throws -> String { throw HardwareError.command("nettop exited with status 1") }
}

struct UnavailableProvidersTests {
    private let start = Date(timeIntervalSinceReferenceDate: 50_000)
    private let machine = MachineInfo(chipName: nil, physicalMemory: nil, coreKinds: [])

    private func failingSampler() -> Sampler {
        Sampler(
            reader: FailingSystemReader(), energyReader: FailingEnergyReader(),
            openSMC: { throw HardwareError.smc("AppleSMC service not found") },
            // A process scan can't fail: an empty one is a real (empty) list, so a missing reader stands for failure.
            processReader: nil,
            networkReader: FailingNetworkReader(), primaryInterface: FixedPrimaryInterface(),
            networkTraffic: FailingTraffic(),
            coreKinds: []
        )
    }

    /// Each reading the UI shows as a value or "—", with its reason when missing.
    private func reasons(_ snapshot: SystemSnapshot) -> [String: String?] {
        var reasons: [String: String?] = [
            "cpu": snapshot.cpu.unavailableReason,
            "memory": snapshot.memory.unavailableReason,
            "chip temperature": snapshot.sensors.chip.unavailableReason,
            "P-core temperature": snapshot.sensors.cpu.unavailableReason,
            "GPU temperature": snapshot.sensors.gpu.unavailableReason,
            "fans": snapshot.sensors.fans.unavailableReason,
            "processes": snapshot.processes.unavailableReason,
            "network": snapshot.network.unavailableReason,
            "network details": snapshot.networkDetails.unavailableReason,
            "network apps": snapshot.networkApps.unavailableReason,
        ]
        for component in PowerComponent.allCases {
            reasons["\(component) power"] = snapshot.power[component].unavailableReason
        }
        return reasons
    }

    @Test func everyFailingSourceIsUnavailableWithAReason() async {
        let sampler = failingSampler()
        await sampler.prime(at: start)
        let snapshot = await sampler.sample(at: start.addingTimeInterval(2), detail: SampleDetail.all.union(.history))
        for (name, reason) in reasons(snapshot) {
            #expect(reason?.isEmpty == false, "\(name) should be unavailable with a reason")
        }
        #expect(snapshot.power.total == nil)
        #expect(snapshot.sensors.groups.isEmpty)
        #expect(snapshot.sensors.chip.unavailableReason?.contains("AppleSMC service not found") == true)
        #expect(snapshot.network.unavailableReason == "sysctl net.link.generic unavailable")
    }

    @Test func missingSourcesAreUnavailableWithAReason() async {
        let sampler = Sampler(reader: FailingSystemReader(), energyReader: nil, coreKinds: [])
        await sampler.prime(at: start)
        let snapshot = await sampler.sample(at: start.addingTimeInterval(2), detail: SampleDetail.all.union(.history))
        for (name, reason) in reasons(snapshot) {
            #expect(reason?.isEmpty == false, "\(name) should be unavailable with a reason")
        }
    }

    @Test @MainActor func storeChartsAndDiagnosticsKeepTheGaps() async {
        let sampler = failingSampler()
        let store = MetricsStore(machine: machine, sampler: sampler)
        var alerts = AlertSettings()
        alerts.temperatureEnabled = true
        alerts.temperatureSeconds = 0
        alerts.memoryEnabled = true
        alerts.cpuEnabled = true
        alerts.cpuSeconds = 0
        store.alertSettings = alerts
        var delivered: [AlertKind] = []
        store.onAlert = { delivered.append($0.kind) }

        await sampler.prime(at: start)
        for tick in 1...5 {
            store.apply(await sampler.sample(at: start.addingTimeInterval(Double(tick) * 2), detail: SampleDetail.all.union(.history)))
        }

        #expect(delivered.isEmpty)
        // Menu bar: no CPU columns at all, and network columns that are empty rather than zero.
        #expect(store.cpuHistory.elements.isEmpty)
        #expect(store.uploadHistory.elements == Array(repeating: nil, count: 5))
        #expect(ThroughputScale.fractions(store.downloadHistory.elements).allSatisfy { $0 == nil })

        let tracks = DashboardTracks(history: store.history, range: .hour, now: start.addingTimeInterval(10))
        let charts = [tracks.cpu, tracks.memoryUsed, tracks.chipTemperature, tracks.hottestPerformanceCore, tracks.upload, tracks.download]
            + Array(tracks.power.values)
        for track in charts {
            #expect(track.points.isEmpty)
            #expect(track.gaps.isEmpty == false)
        }
        #expect(tracks.fans.isEmpty)
        #expect(tracks.cpu.current(at: nil, windowEnd: start.addingTimeInterval(10)).unavailableReason == "host_processor_info failed (5)")

        guard let snapshot = store.snapshot else {
            Issue.record("No snapshot applied")
            return
        }
        let rows = Diagnostics.rows(snapshot: snapshot, machine: machine, publicAddresses: nil, units: DisplayUnits())
        // Thermal state comes from ProcessInfo and can't fail; every other row is missing here.
        for row in rows where row.name != "Thermal state" {
            #expect(row.value.value == nil, "\(row.name) should show —")
            #expect(row.status.isEmpty == false && row.status != "Live")
        }
        let text = Diagnostics.text(rows, at: start)
        #expect(text.split(separator: "\n").dropFirst(2).filter { $0.contains("\t—\t") }.count == rows.count - 1)
    }
}
