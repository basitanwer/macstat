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

    /// `energyReader` is `nil` when IOReport could not be loaded; power is then reported as unavailable.
    /// `privilegedPower` supplies live values where macOS hides them from unprivileged apps (CPU on macOS 27).
    public init(
        reader: any SystemReading, energyReader: (any EnergyReading)?,
        privilegedPower: (any PrivilegedPowerSource)? = nil,
        openSMC: (@Sendable () throws -> any SMCReading)? = nil, coreKinds: [CoreKind]
    ) {
        self.openSMC = openSMC
        self.reader = reader
        self.energyReader = energyReader
        self.privilegedPower = privilegedPower
        self.coreKinds = coreKinds
    }

    /// Records baselines so the next `sample()` can report CPU load and power.
    public func prime(at date: Date = .now) {
        previousTicks = try? reader.cpuTicks()
        _ = sampleEnergyCounters(at: date)
    }

    /// `includePower` and `includeSensors` are false while nothing needs those readings, which saves the work.
    /// Skipping power also drops the energy baseline, so a resumed reading starts fresh instead of spanning the gap.
    public func sample(at date: Date = .now, includePower: Bool = true, includeSensors: Bool = true) -> SystemSnapshot {
        if !includePower {
            energy = EnergyTracker()
            privilegedPower?.stop()
        }
        if !includeSensors {
            smcFailure = nil
        }
        return SystemSnapshot(
            date: date,
            cpu: sampleCPU(),
            memory: sampleMemory(),
            thermal: reader.thermalLevel(),
            power: includePower ? samplePower(at: date) : .unavailable("Collecting first sample"),
            sensors: includeSensors ? sampleSensors() : .unavailable("Collecting first sample"),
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

    private func samplePower(at date: Date) -> ChipPower {
        privilegedPower?.start()
        let counters = sampleEnergyCounters(at: date)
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

    private func sampleEnergyCounters(at date: Date) -> ChipPower {
        guard let energyReader else {
            return .unavailable("Power counters (IOReport) aren't available on this macOS version")
        }
        do {
            return energy.update(try energyReader.energyCounters(), at: date)
        } catch {
            return .unavailable(String(describing: error))
        }
    }

    private func sampleMemory() -> Reading<MemoryUsage> {
        do {
            return .value(MemoryCalculator.usage(from: try reader.memoryCounters()))
        } catch {
            return .unavailable(reason: String(describing: error))
        }
    }
}
