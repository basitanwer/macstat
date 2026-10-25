import Foundation

/// One row of the Dashboard's Diagnostics table.
public struct DiagnosticRow: Sendable, Equatable, Identifiable {
    public var name: String
    public var value: Reading<String>
    public var provenance: Provenance

    public init(name: String, value: Reading<String>, provenance: Provenance) {
        self.name = name
        self.value = value
        self.provenance = provenance
    }

    public var id: String { name }

    /// "Live", or why the reading is missing.
    public var status: String { value.unavailableReason ?? "Live" }
}

/// Lists every reading with its current value and where it comes from.
public enum Diagnostics {
    public static func rows(
        snapshot: SystemSnapshot, machine: MachineInfo, publicAddresses: PublicAddresses?, units: DisplayUnits
    ) -> [DiagnosticRow] {
        let sensors = snapshot.sensors
        let details = snapshot.networkDetails
        let primary = details.flatMap { details in
            details.interfaces.first(where: \.isPrimary).map { Reading.value($0) } ?? .unavailable(reason: "No active network interface")
        }
        var rows = [
            DiagnosticRow(name: "CPU load", value: snapshot.cpu.map { MetricFormat.percent($0.total) },
                          provenance: Provenance(source: "host_processor_info", kind: .official, detail: "Mach")),
            DiagnosticRow(name: "Core types", value: coreTypes(machine.coreKinds),
                          provenance: Provenance(source: "IODeviceTree cpus/cluster-type", kind: .official, detail: "IOKit registry, read at launch")),
            DiagnosticRow(name: "Memory", value: snapshot.memory.map { "\(MetricFormat.gigabytes($0.used)) / \(MetricFormat.gigabytes($0.total, decimals: 0))" },
                          provenance: Provenance(source: "host_statistics64, vm.swapusage", kind: .official, detail: "Mach, sysctl")),
            DiagnosticRow(name: "Memory pressure", value: snapshot.memory.map { $0.pressure.rawValue.capitalized },
                          provenance: Provenance(source: "kern.memorystatus_vm_pressure_level", kind: .official, detail: "sysctl")),
            DiagnosticRow(name: "Thermal state", value: .value(snapshot.thermal.rawValue.capitalized),
                          provenance: Provenance(source: "ProcessInfo.thermalState", kind: .official, detail: "Foundation")),
        ]
        let powerNames: [(PowerComponent, String, String)] = [
            (.cpu, "CPU power", "CPU"), (.gpu, "GPU power", "GPU"), (.memory, "Memory power", "DRAM"), (.neuralEngine, "Neural Engine power", "ANE"),
        ]
        for (component, name, channel) in powerNames {
            let provenance = snapshot.power.sources[component] == .powermetrics
                ? Provenance(source: "powermetrics \(channel.lowercased())_power", kind: .undocumented, detail: "sudo rule, exact arguments")
                : Provenance(source: "IOReport \(channel) energy", kind: .undocumented, detail: "dlopen, nanojoule counter")
            rows.append(DiagnosticRow(name: name, value: snapshot.power[component].map(MetricFormat.watts), provenance: provenance))
        }
        let processPage = "Read only while the popover's System page is open"
        let networkPage = "Read only while the popover's Network page is open"
        rows += [
            DiagnosticRow(name: "Chip temperature", value: sensors.chip.map { units.temperature($0.average) },
                          provenance: Provenance(source: "average of SMC Te* + Tg*", kind: .derived, detail: sensorCount(sensors.chip))),
            DiagnosticRow(name: "P-core temperature", value: sensors.cpu.map { units.temperature($0.maximum) },
                          provenance: Provenance(source: "SMC Tp*", kind: .undocumented, detail: "hottest; report only while P-cores are busy")),
            DiagnosticRow(name: "GPU temperature", value: sensors.gpu.map { units.temperature($0.average) },
                          provenance: Provenance(source: "SMC Tg*", kind: .undocumented, detail: sensorCount(sensors.gpu))),
            DiagnosticRow(name: "Fans", value: sensors.fans.map(fans),
                          provenance: Provenance(source: "SMC F0Ac, F1Ac (min F0Mn, max F0Mx)", kind: .undocumented, detail: "no F0ID, so \"Fan 1/2\"")),
            DiagnosticRow(name: "Network throughput", value: snapshot.network.map { "↑ \(units.throughput($0.uploadBytesPerSecond)) · ↓ \(units.throughput($0.downloadBytesPerSecond))" },
                          provenance: Provenance(source: "net.link.generic.ifdata (IFMIB_IFDATA)", kind: .official, detail: "64-bit, exact")),
            DiagnosticRow(name: "Primary interface", value: explained(primary, networkPage).map { "\($0.name) (\($0.displayName))" },
                          provenance: Provenance(source: "SCDynamicStore State:/Network/Global", kind: .official, detail: "change notifications")),
            DiagnosticRow(name: "Wi-Fi link", value: explained(wifi(details), networkPage),
                          provenance: Provenance(source: "CoreWLAN", kind: .official, detail: "no network name (no Location permission)")),
            DiagnosticRow(name: "Apps using the network", value: explained(snapshot.networkApps, networkPage).map { "\($0.byDownload.count) apps" },
                          provenance: Provenance(source: "nettop -L 1 CSV", kind: .undocumented, detail: "per-connection tracking")),
            DiagnosticRow(name: "Public IP", value: publicIP(publicAddresses),
                          provenance: Provenance(source: "ipv4/ipv6.icanhazip.com", kind: .thirdParty, detail: "HTTPS, cached 10 min")),
            DiagnosticRow(name: "Per-process CPU, memory, power", value: explained(snapshot.processes, processPage).map { "\($0.byCPU.count) apps ranked" },
                          provenance: Provenance(source: "proc_pid_rusage", kind: .official,
                                                 detail: snapshot.processes.value.map { "\($0.hiddenCount) root processes hidden" } ?? "root processes hidden")),
        ]
        return rows
    }

    /// Tab-separated, one row per line, for pasting into a bug report.
    public static func text(_ rows: [DiagnosticRow], at date: Date) -> String {
        let header = "MacPulse diagnostics, \(ISO8601DateFormatter().string(from: date))"
        let columns = "Reading\tValue\tSource\tKind\tDetail\tStatus"
        let lines = rows.map { row in
            [row.name, row.value.value ?? "—", row.provenance.source, row.provenance.kind.rawValue, row.provenance.detail, row.status]
                .joined(separator: "\t")
        }
        return ([header, columns] + lines).joined(separator: "\n")
    }

    /// "Not measured … while it's on screen" is confusing in a table that is on screen, so name the view that reads it.
    private static func explained<Value>(_ reading: Reading<Value>, _ reason: String) -> Reading<Value> {
        reading.unavailableReason == Sampler.notSampledReason ? .unavailable(reason: reason) : reading
    }

    private static func coreTypes(_ kinds: [CoreKind]) -> Reading<String> {
        let performance = kinds.filter { $0 == .performance }.count
        let efficiency = kinds.filter { $0 == .efficiency }.count
        guard performance + efficiency > 0 else { return .unavailable(reason: "Core types weren't found in the device tree") }
        return .value("\(performance) P · \(efficiency) E")
    }

    private static func sensorCount(_ reading: Reading<TemperatureSummary>) -> String {
        reading.value.map { "\($0.sensorCount) sensors" } ?? "sensors not reporting"
    }

    private static func fans(_ fans: [Fan]) -> String {
        fans.isEmpty ? "No fans" : fans.map { $0.isOff ? "Off" : MetricFormat.rpm($0.rpm) }.joined(separator: " · ")
    }

    private static func wifi(_ details: Reading<NetworkDetails>) -> Reading<String> {
        details.flatMap { details in
            guard let wifi = details.wifi else { return .unavailable(reason: "Not connected over Wi-Fi") }
            return wifi.map { "\($0.signal) dBm · \(Int($0.transmitRateMbps.rounded())) Mbps" }
        }
    }

    private static func publicIP(_ addresses: PublicAddresses?) -> Reading<String> {
        guard let addresses else { return .unavailable(reason: "Looked up only while the Network page is open") }
        if let ipv4 = addresses.ipv4.value { return .value(ipv4) }
        return addresses.ipv6
    }
}
