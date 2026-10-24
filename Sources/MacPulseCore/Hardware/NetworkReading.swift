/// Cumulative byte counters of one interface since it was attached.
public struct InterfaceCounters: Sendable, Equatable {
    public var name: String
    /// Kernel interface index. A detached and re-attached interface can get a new index, which resets its counters.
    public var index: UInt32
    public var bytesIn: UInt64
    public var bytesOut: UInt64

    public init(name: String, index: UInt32, bytesIn: UInt64, bytesOut: UInt64) {
        self.name = name
        self.index = index
        self.bytesIn = bytesIn
        self.bytesOut = bytesOut
    }
}

/// Raw access to interface counters. Faked in tests.
public protocol NetworkReading: Sendable {
    func counters(for interface: String) throws -> InterfaceCounters
}
