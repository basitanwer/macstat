/// Facts about the machine that do not change while the app runs.
public struct MachineInfo: Sendable, Equatable {
    public var chipName: String?
    public var physicalMemory: UInt64?
    /// Core type per logical CPU index.
    public var coreKinds: [CoreKind]

    public init(chipName: String?, physicalMemory: UInt64?, coreKinds: [CoreKind]) {
        self.chipName = chipName
        self.physicalMemory = physicalMemory
        self.coreKinds = coreKinds
    }

    public func coreCount(_ kind: CoreKind) -> Int {
        coreKinds.count { $0 == kind }
    }

    public static func current() -> MachineInfo {
        let cpuCount = Sysctl.value("hw.logicalcpu", as: Int32.self).map(Int.init) ?? 0
        return MachineInfo(
            chipName: Sysctl.string("machdep.cpu.brand_string"),
            physicalMemory: Sysctl.value("hw.memsize", as: UInt64.self),
            coreKinds: CoreTopology.detect(cpuCount: cpuCount)
        )
    }
}
