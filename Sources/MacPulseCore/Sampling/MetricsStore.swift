import Foundation
import Observation

/// Main-actor state the UI observes. Runs a single sampling loop.
@MainActor
@Observable
public final class MetricsStore {
    public private(set) var snapshot: SystemSnapshot?
    public private(set) var cpuHistory: RingBuffer<Double>
    /// Bytes per second, oldest first. `nil` marks a sample without a reading (offline, first sample), drawn as a gap.
    public private(set) var uploadHistory: RingBuffer<Double?>
    public private(set) var downloadHistory: RingBuffer<Double?>
    /// Looked up only while network details are on screen; `nil` until the first lookup finishes.
    public private(set) var publicAddresses: PublicAddresses?
    public let machine: MachineInfo
    public var interval: Duration

    /// The costlier readings currently on screen (the popover page's); empty while the popover is closed.
    @ObservationIgnored public var visibleDetail: SampleDetail = [] {
        didSet {
            guard !visibleDetail.subtracting(oldValue).isEmpty else { return }
            // Start the new readings' baselines now rather than at the next tick.
            Task { [sampler, visibleDetail] in
                let snapshot = await sampler.sample(detail: visibleDetail)
                self.apply(snapshot)
            }
        }
    }

    @ObservationIgnored private let sampler: Sampler
    @ObservationIgnored private let publicAddressFetcher: PublicAddressFetcher?
    @ObservationIgnored private var loop: Task<Void, Never>?

    public init(
        machine: MachineInfo, sampler: Sampler, publicAddressFetcher: PublicAddressFetcher? = nil,
        interval: Duration = .seconds(2), historyLength: Int = 30
    ) {
        self.machine = machine
        self.sampler = sampler
        self.publicAddressFetcher = publicAddressFetcher
        self.interval = interval
        cpuHistory = RingBuffer(capacity: historyLength)
        uploadHistory = RingBuffer(capacity: historyLength)
        downloadHistory = RingBuffer(capacity: historyLength)
    }

    public func start() {
        guard loop == nil else { return }
        loop = Task { [weak self, sampler] in
            await sampler.prime()
            // A short first interval so the menu bar fills in quickly after launch.
            try? await Task.sleep(for: .milliseconds(500))
            while !Task.isCancelled {
                guard let detail = self?.visibleDetail else { return }
                let snapshot = await sampler.sample(detail: detail)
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
        uploadHistory.append(snapshot.network.value?.uploadBytesPerSecond)
        downloadHistory.append(snapshot.network.value?.downloadBytesPerSecond)
        if let details = snapshot.networkDetails.value {
            refreshPublicAddresses(primaryInterface: details.interfaces.first(where: \.isPrimary)?.name)
        }
    }

    /// Runs beside the sampling loop so a slow lookup never delays a sample. The fetcher caches and coalesces.
    private func refreshPublicAddresses(primaryInterface: String?) {
        guard let publicAddressFetcher else { return }
        Task { [weak self] in
            let addresses = await publicAddressFetcher.addresses(primaryInterface: primaryInterface)
            if self?.publicAddresses != addresses {
                self?.publicAddresses = addresses
            }
        }
    }
}
