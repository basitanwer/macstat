/// Raw access to per-process counters. Faked in tests.
public protocol ProcessReading: Sendable {
    func scan() -> ProcessScan
    /// Short display name for a process (executable name), or `nil` if it has exited.
    func name(of pid: Int32) -> String?
}
