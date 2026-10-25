import Foundation
import Testing
@testable import MacPulseCore

private func snapshot(date: Date, gpuWatts: Reading<Double>, fans: Reading<[Fan]>) -> SystemSnapshot {
    let load = CPULoad(user: 0.25, system: 0, perCore: [], performance: nil, efficiency: nil)
    return SystemSnapshot(
        date: date, cpu: .value(load), memory: .unavailable(reason: "x"), thermal: .fair,
        power: ChipPower(watts: [.gpu: gpuWatts, .cpu: .value(2.1)], sources: [.cpu: .powermetrics]),
        sensors: SensorReadings(chip: .value(TemperatureSummary(maximum: 50, average: 47, sensorCount: 20)),
                                cpu: .unavailable(reason: SensorReadings.performanceCoresIdleReason), gpu: .unavailable(reason: "x"),
                                groups: [], fans: fans),
        processes: .unavailable(reason: Sampler.notSampledReason),
        network: .value(NetworkThroughput(interface: "en0", uploadBytesPerSecond: 10_000, downloadBytesPerSecond: 11_000)),
        networkDetails: .unavailable(reason: Sampler.notSampledReason), networkApps: .unavailable(reason: Sampler.notSampledReason),
        loadAverage: nil, uptime: nil
    )
}

struct DashboardTracksTests {
    private let now = Date(timeIntervalSinceReferenceDate: 10_000)

    @Test func hourTracksConvertUnitsAndSplitFans() {
        var history = History()
        for second in stride(from: 3_600.0, through: 0, by: -2) {
            let fans: Reading<[Fan]> = .value([Fan(index: 0, rpm: 0, minimumRPM: nil, maximumRPM: nil),
                                               Fan(index: 1, rpm: 1_400, minimumRPM: nil, maximumRPM: nil)])
            history.record(HistoryPoint(snapshot(date: now.addingTimeInterval(-second), gpuWatts: .value(0.2), fans: fans)))
        }
        let tracks = DashboardTracks(history: history, range: .hour, now: now)
        #expect(tracks.cpu.latest?.value == 25)
        #expect(tracks.fans.count == 2)
        #expect(tracks.fans.last?.latest?.value == 1_400)
        #expect(tracks.power[.gpu]?.peak == 0.2)
        #expect(tracks.hottestPerformanceCore.points.isEmpty)
        #expect(tracks.hottestPerformanceCore.gaps.first?.reason == SensorReadings.performanceCoresIdleReason)
    }

    @Test func dayTracksIncludeTheCurrentMinute() {
        var history = History()
        history.record(HistoryPoint(snapshot(date: now.addingTimeInterval(-30), gpuWatts: .unavailable(reason: "first"), fans: .value([]))))
        let tracks = DashboardTracks(history: history, range: .day, now: now)
        #expect(tracks.cpu.points.count == 1)
        #expect(tracks.fans.isEmpty)
        #expect(tracks.power[.gpu]?.current(at: nil, windowEnd: now) == .unavailable(reason: "first"))
    }
}

struct DiagnosticsTests {
    private let machine = MachineInfo(chipName: "Apple M2 Pro", physicalMemory: 34_359_738_368,
                                      coreKinds: Array(repeating: .efficiency, count: 4) + Array(repeating: .performance, count: 8))

    @Test func rowsShowValuesSourcesAndReasons() {
        let rows = Diagnostics.rows(
            snapshot: snapshot(date: .now, gpuWatts: .value(0.23), fans: .value([Fan(index: 0, rpm: 0, minimumRPM: nil, maximumRPM: nil)])),
            machine: machine, publicAddresses: nil, units: DisplayUnits()
        )
        func row(_ name: String) -> DiagnosticRow? { rows.first { $0.name == name } }
        #expect(row("CPU load")?.value == .value("25%"))
        #expect(row("Core types")?.value == .value("8 P · 4 E"))
        #expect(row("Thermal state")?.value == .value("Fair"))
        #expect(row("CPU power")?.provenance.source == "powermetrics cpu_power")
        #expect(row("GPU power")?.provenance == Provenance(source: "IOReport GPU energy", kind: .undocumented, detail: "dlopen, nanojoule counter"))
        #expect(row("GPU power")?.status == "Live")
        #expect(row("Neural Engine power")?.status == "Not measured")
        #expect(row("Chip temperature")?.provenance.kind == .derived)
        #expect(row("Chip temperature")?.provenance.detail == "20 sensors")
        #expect(row("P-core temperature")?.status == SensorReadings.performanceCoresIdleReason)
        #expect(row("Fans")?.value == .value("Off"))
        #expect(row("Public IP")?.provenance.kind == .thirdParty)
        #expect(row("Wi-Fi link")?.status == "Read only while the popover's Network page is open")
        #expect(row("Per-process CPU, memory, power")?.status == "Read only while the popover's System page is open")
    }

    @Test func copiesAsTabSeparatedText() {
        let rows = [
            DiagnosticRow(name: "CPU load", value: .value("23%"), provenance: Provenance(source: "host_processor_info", kind: .official, detail: "Mach")),
            DiagnosticRow(name: "P-core temperature", value: .unavailable(reason: "idle"), provenance: Provenance(source: "SMC Tp*", kind: .undocumented, detail: "busy only")),
        ]
        let lines = Diagnostics.text(rows, at: Date(timeIntervalSince1970: 0)).split(separator: "\n")
        #expect(lines.first == "MacPulse diagnostics, 1970-01-01T00:00:00Z")
        #expect(lines.dropFirst(2).first == "CPU load\t23%\thost_processor_info\tOfficial\tMach\tLive")
        #expect(lines.last == "P-core temperature\t—\tSMC Tp*\tUndocumented\tbusy only\tidle")
    }
}
