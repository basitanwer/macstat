import Foundation

/// Owns the state needed between samples (previous CPU ticks) and turns raw counters into snapshots.
public actor Sampler {
    private let reader: any SystemReading
    private let coreKinds: [CoreKind]
    private var previousTicks: [CoreTicks]?

    public init(reader: any SystemReading, coreKinds: [CoreKind]) {
        self.reader = reader
        self.coreKinds = coreKinds
    }

    /// Records a baseline so the next `sample()` can report CPU load.
    public func prime() {
        previousTicks = try? reader.cpuTicks()
    }

    public func sample(at date: Date = .now) -> SystemSnapshot {
        SystemSnapshot(
            date: date,
            cpu: sampleCPU(),
            memory: sampleMemory(),
            thermal: reader.thermalLevel(),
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

    private func sampleMemory() -> Reading<MemoryUsage> {
        do {
            return .value(MemoryCalculator.usage(from: try reader.memoryCounters()))
        } catch {
            return .unavailable(reason: String(describing: error))
        }
    }
}
