import Foundation
import Observation

/// Main-actor state the UI observes. Runs a single sampling loop.
@MainActor
@Observable
public final class MetricsStore {
    public private(set) var snapshot: SystemSnapshot?
    public private(set) var cpuHistory: RingBuffer<Double>
    public let machine: MachineInfo
    public var interval: Duration

    /// True while the popover (or another detail view) is on screen. Power and sensors are sampled only then.
    @ObservationIgnored public var detailVisible = false {
        didSet {
            guard detailVisible, !oldValue else { return }
            // Start the power baseline now rather than at the next tick.
            Task { [sampler] in
                let snapshot = await sampler.sample(includePower: true, includeSensors: true)
                self.apply(snapshot)
            }
        }
    }

    @ObservationIgnored private let sampler: Sampler
    @ObservationIgnored private var loop: Task<Void, Never>?

    public init(machine: MachineInfo, sampler: Sampler, interval: Duration = .seconds(2), historyLength: Int = 30) {
        self.machine = machine
        self.sampler = sampler
        self.interval = interval
        cpuHistory = RingBuffer(capacity: historyLength)
    }

    public func start() {
        guard loop == nil else { return }
        loop = Task { [weak self, sampler] in
            await sampler.prime()
            // A short first interval so the menu bar fills in quickly after launch.
            try? await Task.sleep(for: .milliseconds(500))
            while !Task.isCancelled {
                guard let detail = self?.detailVisible else { return }
                let snapshot = await sampler.sample(includePower: detail, includeSensors: detail)
                guard let self else { return }
                self.apply(snapshot)
                let interval = self.interval
                try? await Task.sleep(for: interval, tolerance: interval / 10)
            }
        }
    }

    public func stop() {
        loop?.cancel()
        loop = nil
    }

    func apply(_ snapshot: SystemSnapshot) {
        self.snapshot = snapshot
        if let load = snapshot.cpu.value {
            cpuHistory.append(load.total)
        }
    }
}
