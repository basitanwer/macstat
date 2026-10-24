/// Per-core loads of one core type, in logical CPU order.
public struct CoreGroup: Sendable, Equatable {
    public var kind: CoreKind
    public var loads: [Double]

    public init(kind: CoreKind, loads: [Double]) {
        self.kind = kind
        self.loads = loads
    }

    /// Groups per-core loads for display: performance first, then efficiency, then cores of unknown type.
    /// Empty groups are omitted; cores without a known kind fall into `.unknown`.
    public static func grouping(_ perCore: [Double], kinds: [CoreKind]) -> [CoreGroup] {
        [CoreKind.performance, .efficiency, .unknown].compactMap { kind in
            let loads = perCore.indices
                .filter { (kinds.indices.contains($0) ? kinds[$0] : .unknown) == kind }
                .map { perCore[$0] }
            return loads.isEmpty ? nil : CoreGroup(kind: kind, loads: loads)
        }
    }
}
