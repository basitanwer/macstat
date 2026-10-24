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
/// The child process runs only between `start()` and `stop()`, i.e. while the popover is open.
public final class PowermetricsMonitor: PrivilegedPowerSource {
    /// Must match the sudoers rule exactly; sudo rejects any other arguments.
    static let command = [
        "/usr/bin/powermetrics", "-f", "plist", "-s", "cpu_power,gpu_power",
        "-i", "1000", "-n", "-1", "-b", "1", "--handle-invalid-values",
    ]
    /// A record is shown only if it is this recent and covers a normal interval (wake produces odd ones).
    static let maxAge: TimeInterval = 3
    static let validElapsed: ClosedRange<TimeInterval> = 0.5...2

    private struct State {
        var process: Process?
        var buffer = Data()
        var latest: (sample: PowermetricsSample, receivedAt: Date)?
        var wanted = false
    }

    private let state = OSAllocatedUnfairLock(uncheckedState: State())

    public init() {}

    public func start() {
        let alreadyWanted = state.withLockUnchecked { state in
            defer { state.wanted = true }
            return state.wanted
        }
        guard !alreadyWanted else { return }
        Task.detached(priority: .utility) { [self] in
            guard Self.isAuthorized() else {
                state.withLockUnchecked { $0.wanted = false }
                return
            }
            launch()
        }
    }

    public func stop() {
        let process = state.withLockUnchecked { state in
            state.wanted = false
            state.latest = nil
            state.buffer = Data()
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
    static func isAuthorized() -> Bool {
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
                if state.process === ended { state.process = nil }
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
