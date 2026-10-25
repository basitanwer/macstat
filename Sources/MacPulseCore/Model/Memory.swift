/// Raw VM counters plus the sysctl values needed to derive `MemoryUsage`.
public struct MemoryCounters: Sendable, Equatable {
    public var pageSize: UInt64
    public var internalPages: UInt64
    public var purgeablePages: UInt64
    public var externalPages: UInt64
    public var wiredPages: UInt64
    public var compressedPages: UInt64
    public var totalBytes: UInt64
    public var swapUsedBytes: UInt64
    public var pressure: MemoryPressure

    public init(
        pageSize: UInt64, internalPages: UInt64, purgeablePages: UInt64, externalPages: UInt64,
        wiredPages: UInt64, compressedPages: UInt64, totalBytes: UInt64, swapUsedBytes: UInt64,
        pressure: MemoryPressure
    ) {
        self.pageSize = pageSize
        self.internalPages = internalPages
        self.purgeablePages = purgeablePages
        self.externalPages = externalPages
        self.wiredPages = wiredPages
        self.compressedPages = compressedPages
        self.totalBytes = totalBytes
        self.swapUsedBytes = swapUsedBytes
        self.pressure = pressure
    }
}

public enum MemoryPressure: String, Sendable, Equatable, CaseIterable, Comparable {
    case normal
    case warning
    case critical

    /// Maps `kern.memorystatus_vm_pressure_level` (1 normal, 2 warning, 4 critical).
    public init(kernelLevel: Int32) {
        switch kernelLevel {
        case 4: self = .critical
        case 2: self = .warning
        default: self = .normal
        }
    }

    public static func < (lhs: MemoryPressure, rhs: MemoryPressure) -> Bool {
        allCases.firstIndex(of: lhs) ?? 0 < allCases.firstIndex(of: rhs) ?? 0
    }
}

/// Memory breakdown in bytes, using the same categories as Activity Monitor.
public struct MemoryUsage: Sendable, Equatable {
    public var total: UInt64
    public var app: UInt64
    public var wired: UInt64
    public var compressed: UInt64
    public var cached: UInt64
    public var swapUsed: UInt64
    public var pressure: MemoryPressure

    public var used: UInt64 { app + wired + compressed }

    public var usedFraction: Double {
        guard total > 0 else { return 0 }
        return min(1, Double(used) / Double(total))
    }

    public init(
        total: UInt64, app: UInt64, wired: UInt64, compressed: UInt64,
        cached: UInt64, swapUsed: UInt64, pressure: MemoryPressure
    ) {
        self.total = total
        self.app = app
        self.wired = wired
        self.compressed = compressed
        self.cached = cached
        self.swapUsed = swapUsed
        self.pressure = pressure
    }
}
