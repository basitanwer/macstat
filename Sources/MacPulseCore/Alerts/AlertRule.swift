import Foundation

/// When one alert fires: the condition must hold for `sustain` seconds, then the alert stays quiet until the
/// reading has cleared and `cooldown` has passed since it last fired.
struct AlertRule: Sendable {
    /// What a sample says about the condition. `nil` means no reading: the sustained run restarts, nothing clears.
    struct Observation {
        var isAbove: Bool
        var isCleared: Bool
    }

    static let cooldown: TimeInterval = 10 * 60
    /// A longer pause between samples (sleep, a stalled loop) can't count as the condition holding.
    static let maximumSampleGap: TimeInterval = 30

    var sustain: TimeInterval
    private var aboveSince: Date?
    private var lastSample: Date?
    private var lastFired: Date?
    private var armed = true

    init(sustain: TimeInterval) {
        self.sustain = sustain
    }

    /// The condition holds but hasn't lasted long enough to fire yet.
    var isPending: Bool { armed && aboveSince != nil }

    /// Returns `true` when the alert should fire now.
    mutating func update(_ observation: Observation?, at date: Date) -> Bool {
        defer { lastSample = date }
        if let lastSample, date.timeIntervalSince(lastSample) > Self.maximumSampleGap || date < lastSample {
            aboveSince = nil
        }
        guard let observation else {
            aboveSince = nil
            return false
        }
        if observation.isCleared {
            armed = true
        }
        guard observation.isAbove else {
            aboveSince = nil
            return false
        }
        let since = aboveSince ?? date
        aboveSince = since
        guard armed, date.timeIntervalSince(since) >= sustain else { return false }
        if let lastFired, date.timeIntervalSince(lastFired) < Self.cooldown, date >= lastFired { return false }
        armed = false
        lastFired = date
        return true
    }
}
