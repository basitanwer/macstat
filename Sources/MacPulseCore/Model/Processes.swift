/// Cumulative counters for one process, as read from `proc_pid_rusage`.
public struct ProcessCounters: Sendable, Equatable {
    public var pid: Int32
    /// Distinguishes a reused pid from the process that had it before.
    public var startTime: UInt64
    /// The app (or service) macOS holds responsible for this process; its own pid for apps and services.
    public var responsiblePid: Int32
    public var cpuNanoseconds: UInt64
    public var footprintBytes: UInt64
    public var energyNanojoules: UInt64

    public init(
        pid: Int32, startTime: UInt64, responsiblePid: Int32? = nil,
        cpuNanoseconds: UInt64, footprintBytes: UInt64, energyNanojoules: UInt64
    ) {
        self.pid = pid
        self.startTime = startTime
        self.responsiblePid = responsiblePid ?? pid
        self.cpuNanoseconds = cpuNanoseconds
        self.footprintBytes = footprintBytes
        self.energyNanojoules = energyNanojoules
    }
}

public struct ProcessScan: Sendable, Equatable {
    public var processes: [ProcessCounters]
    /// Processes that refused to be read (owned by root or another user).
    public var hiddenCount: Int

    public init(processes: [ProcessCounters], hiddenCount: Int) {
        self.processes = processes
        self.hiddenCount = hiddenCount
    }
}

/// An app or background service with all the processes it's responsible for (e.g. Firefox and its helpers).
public struct ProcessUsage: Sendable, Equatable {
    /// The responsible process: the app itself, or the service.
    public var pid: Int32
    public var name: String
    public var processCount: Int
    /// CPU over the interval where 1.0 is one full core, as in Activity Monitor (can exceed 1).
    public var cpu: Double
    public var memoryBytes: UInt64
    public var watts: Double

    public init(pid: Int32, name: String, processCount: Int = 1, cpu: Double, memoryBytes: UInt64, watts: Double) {
        self.pid = pid
        self.name = name
        self.processCount = processCount
        self.cpu = cpu
        self.memoryBytes = memoryBytes
        self.watts = watts
    }
}

public struct ProcessList: Sendable, Equatable {
    public var byCPU: [ProcessUsage]
    public var byMemory: [ProcessUsage]
    public var byPower: [ProcessUsage]
    public var hiddenCount: Int

    public init(byCPU: [ProcessUsage], byMemory: [ProcessUsage], byPower: [ProcessUsage], hiddenCount: Int) {
        self.byCPU = byCPU
        self.byMemory = byMemory
        self.byPower = byPower
        self.hiddenCount = hiddenCount
    }
}
