import Foundation
import os

/// Latest chip power from a privileged source, or `nil` when none is fresh.
public protocol PrivilegedPowerSource: Sendable {
    /// Begins collecting if the user has authorised it. Safe to call repeatedly.
    func start()
    func stop()
    func latestSample(at date: Date) -> PowermetricsSample?
}

/// Runs Apple's `powermetrics` through a password-free sudo rule the user installs (see docs/admin-power.md).
///
/// On macOS 27, live CPU energy is only exposed to `powermetrics`, which holds a private Apple entitlement.
/// The child process runs only between `start()` and `stop()`, i.e. while something on screen shows chip power.
public final class PowermetricsMonitor: PrivilegedPowerSource {
    /// Must match the sudoers rule exactly; sudo rejects any other arguments.
    static let command = [
        "/usr/bin/powermetrics", "-f", "plist", "-s", "cpu_power,gpu_power",
        "-i", "1000", "-n", "-1", "-b", "1", "--handle-invalid-values",
    ]
    /// A record is shown only if it is this recent and covers a normal interval (wake produces odd ones).
    static let maxAge: TimeInterval = 3
    static let validElapsed: ClosedRange<TimeInterval> = 0.5...2

    /// Minimum time between launches, so a child that keeps exiting isn't respawned in a tight loop.
    static let relaunchDelay: TimeInterval = 10

    private struct State {
        var process: Process?
        var buffer = Data()
        var latest: (sample: PowermetricsSample, receivedAt: Date)?
        var wanted = false
        var launching = false
        var lastLaunch: Date?
        /// The sudo rule was missing when last checked; not rechecked until `stop()` (popover closed).
        var unauthorized = false
    }

    private let state = OSAllocatedUnfairLock(uncheckedState: State())

    public init() {}

    /// Called on every sample while power is shown; also restarts `powermetrics` if it exited (e.g. after sleep).
    public func start() {
        let now = Date()
        let shouldLaunch = state.withLockUnchecked { state in
            state.wanted = true
            guard state.process == nil, !state.launching, !state.unauthorized else { return false }
            if let last = state.lastLaunch, now.timeIntervalSince(last) < Self.relaunchDelay { return false }
            state.launching = true
            state.lastLaunch = now
            return true
        }
        guard shouldLaunch else { return }
        Task.detached(priority: .utility) { [self] in
            let authorized = Self.isAuthorized()
            if authorized {
                launch()
            }
            state.withLockUnchecked { state in
                state.launching = false
                state.unauthorized = !authorized
            }
        }
    }

    public func stop() {
        let process = state.withLockUnchecked { state in
            state.wanted = false
            state.latest = nil
            state.buffer = Data()
            state.lastLaunch = nil
            state.unauthorized = false
            defer { state.process = nil }
            return state.process
        }
        // sudo relays SIGTERM to powermetrics.
        process?.terminate()
    }

    public func latestSample(at date: Date) -> PowermetricsSample? {
        state.withLockUnchecked { state in
            guard let latest = state.latest,
                  date.timeIntervalSince(latest.receivedAt) <= Self.maxAge,
                  Self.validElapsed.contains(latest.sample.elapsed) else { return nil }
            return latest.sample
        }
    }

    /// True when sudo would run the exact command without a password. Never prompts.
    public static func isAuthorized() -> Bool {
        let check = Process()
        check.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
        check.arguments = ["-n", "-l"] + command
        check.standardOutput = FileHandle.nullDevice
        check.standardError = FileHandle.nullDevice
        do {
            try check.run()
        } catch {
            return false
        }
        check.waitUntilExit()
        return check.terminationStatus == 0
    }

    private func launch() {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
        process.arguments = ["-n"] + Self.command
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice

        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
            } else {
                self?.receive(chunk)
            }
        }
        process.terminationHandler = { [weak self] ended in
            self?.state.withLockUnchecked { state in
                if state.process === ended {
                    state.process = nil
                    state.buffer = Data()
                }
            }
        }

        let shouldRun = state.withLockUnchecked { state in
            guard state.wanted, state.process == nil else { return false }
            state.process = process
            return true
        }
        guard shouldRun else { return }
        do {
            try process.run()
        } catch {
            state.withLockUnchecked { $0.process = nil }
        }
    }

    private func receive(_ chunk: Data) {
        let now = Date()
        state.withLockUnchecked { state in
            state.buffer.append(chunk)
            for record in PowermetricsParser.takeRecords(from: &state.buffer) {
                if let sample = PowermetricsParser.sample(from: record) {
                    state.latest = (sample, now)
                }
            }
        }
    }
}
