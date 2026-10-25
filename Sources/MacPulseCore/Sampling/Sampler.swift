import Foundation

/// Owns the state needed between samples (previous CPU ticks) and turns raw counters into snapshots.
public actor Sampler {
    private let reader: any SystemReading
    private let energyReader: (any EnergyReading)?
    private let privilegedPower: (any PrivilegedPowerSource)?
    private let openSMC: (@Sendable () throws -> any SMCReading)?
    private var smc: (connection: any SMCReading, catalog: SensorCatalog)?
    /// Set after the SMC fails; cleared when sensors stop being needed, so the next popover open retries.
    private var smcFailure: String?
    private let coreKinds: [CoreKind]
    private var previousTicks: [CoreTicks]?
    private var energy = EnergyTracker()
    /// Fed only by the once-a-minute history read, so its baseline survives the popover closing. The GPU counter
    /// advances on its own, so after two reads this gives GPU power with nothing on screen.
    private var historyEnergy = EnergyTracker(staleAfter: 150)
    private let processReader: (any ProcessReading)?
    private var processes = ProcessTracker()
    /// Names of ranked processes, keyed by pid and start time so a reused pid gets a fresh lookup.
    private var processNames: [ProcessTracker.Key: String] = [:]
    private let networkReader: (any NetworkReading)?
    private let primaryInterface: (any PrimaryInterfaceSource)?
    private var throughput = ThroughputTracker()
    private let networkConfiguration: (any NetworkConfigurationReading)?
    /// Re-read only when an interface name appears that wasn't there at the last read (it costs ~4 ms).
    private var interfaceDescriptions: (names: Set<String>, descriptions: [String: InterfaceList.Description])?
    /// Trackers for the non-primary interfaces listed on the Network page.
    private var interfaceThroughput: [String: ThroughputTracker] = [:]
    private let networkTraffic: (any NetworkTrafficReading)?
    private var connectionTraffic = ConnectionTrafficTracker()

    /// `energyReader` is `nil` when IOReport could not be loaded; power is then reported as unavailable.
    /// `privilegedPower` supplies live values where macOS hides them from unprivileged apps (CPU on macOS 27).
    public init(
        reader: any SystemReading, energyReader: (any EnergyReading)?,
        privilegedPower: (any PrivilegedPowerSource)? = nil,
        openSMC: (@Sendable () throws -> any SMCReading)? = nil,
        processReader: (any ProcessReading)? = nil,
        networkReader: (any NetworkReading)? = nil, primaryInterface: (any PrimaryInterfaceSource)? = nil,
        networkConfiguration: (any NetworkConfigurationReading)? = nil,
        networkTraffic: (any NetworkTrafficReading)? = nil,
        coreKinds: [CoreKind]
    ) {
        self.networkTraffic = networkTraffic
        self.networkConfiguration = networkConfiguration
        self.networkReader = networkReader
        self.primaryInterface = primaryInterface
        self.openSMC = openSMC
        self.processReader = processReader
        self.reader = reader
        self.energyReader = energyReader
        self.privilegedPower = privilegedPower
        self.coreKinds = coreKinds
    }

    /// Records baselines so the next `sample()` can report CPU load and power.
    public func prime(at date: Date = .now) {
        previousTicks = try? reader.cpuTicks()
        _ = sampleEnergyCounters(at: date, tracker: &energy)
        _ = sampleNetwork(at: date)
    }

    /// `detail` lists the costlier readings something on screen needs; the rest are skipped.
    /// Skipping a delta-based reading drops its baseline, so a resumed reading starts fresh instead of spanning the gap.
    public func sample(at date: Date = .now, detail: SampleDetail = .all) -> SystemSnapshot {
        if !detail.contains(.power) {
            energy = EnergyTracker()
            privilegedPower?.stop()
        }
        if detail.isDisjoint(with: [.sensors, .history]) {
            smcFailure = nil
        }
        if !detail.contains(.processes) {
            processes = ProcessTracker()
            processNames = [:]
        }
        if !detail.contains(.network) {
            interfaceThroughput = [:]
            connectionTraffic.reset()
        }
        let network = sampleNetwork(at: date)
        let historyPower = detail.contains(.history) ? sampleEnergyCounters(at: date, tracker: &historyEnergy) : nil
        let notSampled = Self.notSampledReason
        return SystemSnapshot(
            date: date,
            cpu: sampleCPU(),
            memory: sampleMemory(),
            thermal: reader.thermalLevel(),
            power: detail.contains(.power) ? samplePower(at: date) : historyPower ?? .unavailable(notSampled),
            sensors: detail.isDisjoint(with: [.sensors, .history]) ? .unavailable(notSampled) : sampleSensors(),
            processes: detail.contains(.processes) ? sampleProcesses(at: date) : .unavailable(reason: notSampled),
            network: network,
            networkDetails: detail.contains(.network) ? sampleNetworkDetails(primary: network, at: date) : .unavailable(reason: notSampled),
            networkApps: detail.contains(.network) ? sampleNetworkApps(at: date) : .unavailable(reason: notSampled),
            loadAverage: reader.loadAverage(),
            uptime: reader.uptime(now: date)
        )
    }

    private func sampleCPU() -> Reading<CPULoad> {
        let current: [CoreTicks]
        do {
            current = try reader.cpuTicks()
        } catch {
            previousTicks = nil
            return .unavailable(reason: String(describing: error))
        }
        defer { previousTicks = current }

        guard let previousTicks else { return .unavailable(reason: "Collecting first sample") }
        guard let load = CPULoadCalculator.load(from: previousTicks, to: current, kinds: coreKinds) else {
            return .unavailable(reason: "CPU count changed between samples")
        }
        return .value(load)
    }

    /// Why a costlier reading is missing when nothing on screen asked for it. History stores it, so it must stay true there.
    public static let notSampledReason = "Not measured: MacPulse reads this only while it's on screen"

    private func samplePower(at date: Date) -> ChipPower {
        privilegedPower?.start()
        let counters = sampleEnergyCounters(at: date, tracker: &energy)
        guard let sample = privilegedPower?.latestSample(at: date) else { return counters }
        return counters.overriding(with: sample)
    }

    private func sampleSensors() -> SensorReadings {
        guard let openSMC else { return .unavailable("Temperature and fan sensors aren't available") }
        if let smcFailure { return .unavailable(smcFailure) }
        do {
            let current: (connection: any SMCReading, catalog: SensorCatalog)
            if let smc {
                current = smc
            } else {
                let connection = try openSMC()
                current = (connection, try SensorCatalog.discover(connection))
                smc = current
            }
            return current.catalog.read(current.connection)
        } catch {
            smc = nil
            let reason = "Couldn't read the SMC: \(error)"
            smcFailure = reason
            return .unavailable(reason)
        }
    }

    private func sampleProcesses(at date: Date) -> Reading<ProcessList> {
        guard let processReader else { return .unavailable(reason: "Process information isn't available") }
        guard let rankings = processes.update(processReader.scan(), at: date) else {
            return .unavailable(reason: "Collecting first sample")
        }
        // Look names up only for the handful of ranked processes, once each, and remember them.
        let ranked = rankings.byCPU + rankings.byMemory + rankings.byPower
        let shown = Set(ranked.map { ProcessTracker.Key(pid: $0.pid, startTime: $0.startTime) })
        for key in shown where processNames[key] == nil {
            processNames[key] = processReader.name(of: key.pid)
        }
        if processNames.count > 200 {
            processNames = processNames.filter { shown.contains($0.key) }
        }

        func usage(_ ranked: [ProcessTracker.Ranked]) -> [ProcessUsage] {
            ranked.compactMap { process in
                // A process that exited before its name could be read is dropped rather than shown unnamed.
                guard let name = processNames[ProcessTracker.Key(pid: process.pid, startTime: process.startTime)] else { return nil }
                return ProcessUsage(
                    pid: process.pid, name: name, processCount: process.processCount,
                    cpu: process.cpu, memoryBytes: process.memoryBytes, watts: process.watts
                )
            }
        }
        return .value(ProcessList(
            byCPU: usage(rankings.byCPU), byMemory: usage(rankings.byMemory), byPower: usage(rankings.byPower),
            hiddenCount: rankings.hiddenCount
        ))
    }

    private func sampleEnergyCounters(at date: Date, tracker: inout EnergyTracker) -> ChipPower {
        guard let energyReader else {
            return .unavailable("Power counters (IOReport) aren't available on this macOS version")
        }
        do {
            return tracker.update(try energyReader.energyCounters(), at: date)
        } catch {
            return .unavailable(String(describing: error))
        }
    }

    private func sampleNetwork(at date: Date) -> Reading<NetworkThroughput> {
        guard let networkReader, let primaryInterface else {
            return .unavailable(reason: "Network counters aren't available")
        }
        guard let interface = primaryInterface.primaryInterface else {
            throughput.reset()
            return .unavailable(reason: "No active network interface")
        }
        do {
            return throughput.update(try networkReader.counters(for: interface), at: date)
        } catch {
            throughput.reset()
            return .unavailable(reason: String(describing: error))
        }
    }

    private func sampleNetworkDetails(primary: Reading<NetworkThroughput>, at date: Date) -> Reading<NetworkDetails> {
        guard let networkConfiguration else { return .unavailable(reason: "Network configuration isn't available") }
        let addresses = networkConfiguration.addresses()
        let names = Set(addresses.map(\.interface))
        let descriptions: [String: InterfaceList.Description]
        if let cached = interfaceDescriptions, names.isSubset(of: cached.names) {
            descriptions = cached.descriptions
        } else {
            descriptions = networkConfiguration.descriptions()
            interfaceDescriptions = (names, descriptions)
        }
        let primaryName = primaryInterface?.primaryInterface
        var interfaces = InterfaceList.build(addresses: addresses, descriptions: descriptions, primary: primaryName)

        var trackers: [String: ThroughputTracker] = [:]
        for index in interfaces.indices {
            let name = interfaces[index].name
            if interfaces[index].isPrimary {
                interfaces[index].throughput = primary
                continue
            }
            var tracker = interfaceThroughput[name] ?? ThroughputTracker()
            do {
                if let networkReader {
                    interfaces[index].throughput = tracker.update(try networkReader.counters(for: name), at: date)
                }
            } catch {
                tracker.reset()
                interfaces[index].throughput = .unavailable(reason: String(describing: error))
            }
            trackers[name] = tracker
        }
        // Interfaces that went away lose their baseline, so a returning one starts fresh.
        interfaceThroughput = trackers

        let global = networkConfiguration.routerAndDNS()
        return .value(NetworkDetails(
            interfaces: interfaces, router: global.router, dnsServers: global.dnsServers, wifi: networkConfiguration.wifi()
        ))
    }

    private func sampleNetworkApps(at date: Date) -> Reading<NetworkAppList> {
        guard let networkTraffic else { return .unavailable(reason: "Per-app network traffic isn't available") }
        let processes: [NettopParser.Process]
        do {
            guard let parsed = NettopParser.parse(try networkTraffic.sample()) else {
                connectionTraffic.reset()
                return .unavailable(reason: Self.unrecognisedNettopReason)
            }
            processes = parsed
        } catch {
            connectionTraffic.reset()
            return .unavailable(reason: String(describing: error))
        }
        guard let rates = connectionTraffic.update(processes, at: date) else { return .unavailable(reason: "Collecting first sample") }
        let processReader = processReader
        return .value(NetworkAppList.ranking(
            rates,
            responsible: { processReader?.responsiblePid(of: $0) ?? $0 },
            name: { processReader?.name(of: $0) }
        ))
    }

    static let unrecognisedNettopReason = "nettop's output wasn't in the expected format (it may have changed in this macOS version), so per-app traffic isn't shown"

    private func sampleMemory() -> Reading<MemoryUsage> {
        do {
            return .value(MemoryCalculator.usage(from: try reader.memoryCounters()))
        } catch {
            return .unavailable(reason: String(describing: error))
        }
    }
}
