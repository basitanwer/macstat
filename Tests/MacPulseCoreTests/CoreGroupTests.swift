import Testing
@testable import MacPulseCore

struct CoreGroupTests {
    @Test func ordersPerformanceBeforeEfficiency() {
        let groups = CoreGroup.grouping([0.1, 0.2, 0.3, 0.4], kinds: [.efficiency, .efficiency, .performance, .performance])
        #expect(groups == [CoreGroup(kind: .performance, loads: [0.3, 0.4]), CoreGroup(kind: .efficiency, loads: [0.1, 0.2])])
    }

    @Test func coresWithoutKindAreUnknown() {
        let groups = CoreGroup.grouping([0.5, 0.6], kinds: [.performance])
        #expect(groups == [CoreGroup(kind: .performance, loads: [0.5]), CoreGroup(kind: .unknown, loads: [0.6])])
    }

    @Test func noCoresGivesNoGroups() {
        #expect(CoreGroup.grouping([], kinds: [.performance]).isEmpty)
    }
}
