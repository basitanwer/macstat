import Foundation
import Testing
@testable import MacPulseCore

struct CoreTopologyTests {
    @Test func mapsClusterTypesByLogicalID() {
        let entries = [(logicalID: 1, clusterType: "P"), (0, "E"), (2, "P")]
        #expect(CoreTopology.kinds(from: entries, cpuCount: 3) == [.efficiency, .performance, .performance])
    }

    @Test func leavesMissingAndUnrecognisedEntriesUnknown() {
        let entries = [(logicalID: 0, clusterType: "X"), (5, "P")]
        #expect(CoreTopology.kinds(from: entries, cpuCount: 2) == [.unknown, .unknown])
    }

    @Test func decodesDeviceTreeData() {
        #expect(CoreTopology.littleEndianInt([0x0b, 0, 0, 0]) == 11)
        #expect(CoreTopology.littleEndianInt([]) == nil)
        #expect(CoreTopology.cString([0x45, 0]) == "E")
        #expect(CoreTopology.cString([0]) == nil)
        #expect(CoreTopology.integer(NSNumber(value: 7)) == 7)
        #expect(CoreTopology.integer(Data([0x04, 0, 0, 0])) == 4)
        #expect(CoreTopology.integer("x") == nil)
    }

    @Test func detectsCoresOnThisMac() {
        let info = MachineInfo.current()
        #expect(!info.coreKinds.isEmpty)
        // MacPulse targets Apple Silicon, where every core reports a cluster type.
        #expect(info.coreCount(.unknown) == 0)
        #expect(info.coreCount(.performance) > 0)
        #expect(info.coreCount(.efficiency) > 0)
    }
}
