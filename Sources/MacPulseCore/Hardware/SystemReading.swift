import Foundation

/// Raw, stateless access to system counters. Faked in tests.
public protocol SystemReading: Sendable {
    func cpuTicks() throws -> [CoreTicks]
    func memoryCounters() throws -> MemoryCounters
    func thermalLevel() -> ThermalLevel
    func loadAverage() -> LoadAverage?
    func uptime(now: Date) -> TimeInterval?
}
