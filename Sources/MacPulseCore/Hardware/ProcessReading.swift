/// Raw access to per-process counters. Faked in tests.
public protocol ProcessReading: Sendable {
    func scan() -> ProcessScan
    /// Short display name for a process (executable name), or `nil` if it has exited.
    func name(of pid: Int32) -> String?
    /// The pid of the app macOS holds responsible for `pid` (its own pid for apps and services).
    func responsiblePid(of pid: Int32) -> Int32
}
