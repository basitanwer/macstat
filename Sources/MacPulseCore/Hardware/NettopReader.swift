import Foundation
import os

/// Raw per-connection traffic output. Faked in tests.
public protocol NetworkTrafficReading: Sendable {
    func sample() throws -> String
}

/// Runs Apple's `nettop` once per sample. No admin rights needed; it reports every process, root ones included.
///
/// One-shot runs cost ~10 ms of CPU each. nettop's own streaming mode (`-L 0`) costs ~140 % of a core on macOS 27,
/// so it's not used (see docs/feasibility.md).
public struct NettopReader: NetworkTrafficReading {
    static let arguments = ["-L", "1", "-n", "-x", "-J", "bytes_in,bytes_out"]
    /// A run normally takes ~10 ms; a stuck one is stopped so it can't hold up sampling.
    static let timeout: TimeInterval = 2

    public init() {}

    public func sample() throws -> String {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
        process.arguments = Self.arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            throw HardwareError.command("Couldn't run nettop: \(error.localizedDescription)")
        }
        // Stopping a stuck run closes the pipe, which ends the read below. The child isn't reaped until after
        // `finished` is set, so its pid can't have been reused when the timer fires.
        let pid = process.processIdentifier
        let finished = OSAllocatedUnfairLock(initialState: false)
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + Self.timeout) {
            finished.withLock { done in
                if !done { kill(pid, SIGTERM) }
            }
        }
        // Read on this thread until EOF, so output larger than the pipe buffer can't stall nettop.
        let data = output.fileHandleForReading.readDataToEndOfFile()
        finished.withLock { $0 = true }
        process.waitUntilExit()
        guard process.terminationReason == .exit, process.terminationStatus == 0 else {
            throw HardwareError.command("nettop didn't finish (status \(process.terminationStatus))")
        }
        return String(decoding: data, as: UTF8.self)
    }
}
