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
    /// The Dashboard's 1-hour and 24-hour history.
    public private(set) var history = History()
    /// Looked up only while network details are on screen; `nil` until the first lookup finishes.
    public private(set) var publicAddresses: PublicAddresses?
    public let machine: MachineInfo
    /// The 60-second histories hold one entry per sample, so they're resized to keep covering a minute.
    public var interval: Duration {
        didSet {
            let length = Self.historyLength(for: interval)
            cpuHistory = cpuHistory.resized(to: length)
            uploadHistory = uploadHistory.resized(to: length)
            downloadHistory = downloadHistory.resized(to: length)
        }
    }
    /// Reads temperatures, fans and power once a minute even with nothing on screen, so the 24-hour charts have them.
    @ObservationIgnored public var keepsHistoryWhileClosed = true
    /// Readings needed on every sample whatever is on screen, such as menu bar extras.
    @ObservationIgnored public var backgroundDetail: SampleDetail = []
    @ObservationIgnored public var alertSettings = AlertSettings()
    /// Used to word notifications.
    @ObservationIgnored public var units = DisplayUnits()
    @ObservationIgnored public var onAlert: (@MainActor (AlertNotification) -> Void)?

    /// The costlier readings the popover page shows; empty while the popover is closed.
    @ObservationIgnored public var visibleDetail: SampleDetail = [] {
        didSet { sampleNowIfAdded(visibleDetail.subtracting(oldValue)) }
    }
    /// The costlier readings the Dashboard window shows; empty while it's closed.
    @ObservationIgnored public var dashboardDetail: SampleDetail = [] {
        didSet { sampleNowIfAdded(dashboardDetail.subtracting(oldValue)) }
    }

    @ObservationIgnored private let sampler: Sampler
    @ObservationIgnored private let publicAddressFetcher: PublicAddressFetcher?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var lastHistoryRead: Date?
    @ObservationIgnored private var alerts = AlertMonitor()

    public init(
        machine: MachineInfo, sampler: Sampler, publicAddressFetcher: PublicAddressFetcher? = nil,
        interval: Duration = .seconds(2)
    ) {
        self.machine = machine
        self.sampler = sampler
        self.publicAddressFetcher = publicAddressFetcher
        self.interval = interval
        let historyLength = Self.historyLength(for: interval)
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
                // An on-screen sample may have just run; a second one moments later would rate a tiny interval.
                if let wait = self?.waitBeforeSampling(at: .now) {
                    try? await Task.sleep(for: wait)
                    continue
                }
                guard let detail = self?.loopDetail(at: .now) else { return }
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

    /// How long the loop should hold off because the last sample was recent (less than ¾ of an interval ago).
    func waitBeforeSampling(at date: Date) -> Duration? {
        guard let last = snapshot?.date else { return nil }
        let elapsed = date.timeIntervalSince(last)
        let seconds = Self.seconds(interval)
        guard elapsed >= 0, elapsed < seconds * 0.75 else { return nil }
        return .milliseconds(Int(((seconds - elapsed) * 1_000).rounded(.up)))
    }

    /// What the next loop sample reads: what's on screen, the menu bar extras, the enabled alerts' readings
    /// (processes only while a sustained alert is building), plus the history read once a minute.
    func loopDetail(at date: Date) -> SampleDetail {
        let detail = steadyDetail
        guard keepsHistoryWhileClosed else { return detail }
        if let lastHistoryRead, date.timeIntervalSince(lastHistoryRead) < Self.historyReadInterval, date >= lastHistoryRead {
            return detail
        }
        lastHistoryRead = date
        return detail.union(.history)
    }

    /// Starts newly shown readings' baselines now rather than at the next tick.
    private func sampleNowIfAdded(_ added: SampleDetail) {
        guard !added.isEmpty else { return }
        Task { [sampler, steadyDetail] in
            let snapshot = await sampler.sample(detail: steadyDetail)
            self.apply(snapshot)
        }
    }

    /// Every sample's readings. Leaving one out drops its baseline, so the on-screen sample includes them all too.
    private var steadyDetail: SampleDetail {
        var detail = visibleDetail.union(dashboardDetail).union(backgroundDetail).union(alertSettings.sampleDetail)
        if alerts.needsProcesses {
            detail.insert(.processes)
        }
        return detail
    }

    static func seconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    }

    static func historyLength(for interval: Duration) -> Int {
        let seconds = seconds(interval)
        return seconds > 0 ? max(1, Int((60 / seconds).rounded())) : 30
    }

    /// A little under a minute, so a loop tick that lands a moment early doesn't skip a whole minute.
    static let historyReadInterval: TimeInterval = 59

    func apply(_ snapshot: SystemSnapshot) {
        self.snapshot = snapshot
        history.record(HistoryPoint(snapshot))
        for notification in alerts.update(snapshot, settings: alertSettings, units: units) {
            onAlert?(notification)
        }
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
