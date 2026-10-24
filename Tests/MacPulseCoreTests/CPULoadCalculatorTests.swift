import Testing
@testable import MacPulseCore

struct CPULoadCalculatorTests {
    private func ticks(_ user: UInt32, _ system: UInt32, _ idle: UInt32, nice: UInt32 = 0) -> CoreTicks {
        CoreTicks(user: user, system: system, idle: idle, nice: nice)
    }

    @Test func computesTotalsAndPerCore() throws {
        let before = [ticks(0, 0, 0), ticks(0, 0, 0)]
        let after = [ticks(30, 10, 60), ticks(0, 0, 100)]
        let load = try #require(CPULoadCalculator.load(from: before, to: after, kinds: [.unknown, .unknown]))
        #expect(load.user == 0.15)
        #expect(load.system == 0.05)
        #expect(abs(load.total - 0.2) < 1e-9)
        #expect(load.perCore == [0.4, 0])
    }

    @Test func countsNiceAsUser() throws {
        let load = try #require(CPULoadCalculator.load(from: [ticks(0, 0, 0)], to: [ticks(10, 0, 80, nice: 10)], kinds: []))
        #expect(load.user == 0.2)
    }

    @Test func splitsPerformanceAndEfficiencyClusters() throws {
        let before = Array(repeating: ticks(0, 0, 0), count: 3)
        let after = [ticks(10, 0, 90), ticks(50, 0, 50), ticks(70, 10, 20)]
        let load = try #require(CPULoadCalculator.load(from: before, to: after, kinds: [.efficiency, .performance, .performance]))
        #expect(load.efficiency == 0.1)
        #expect(load.performance == 0.65)
    }

    @Test func omitsClustersThatAreNotPresent() throws {
        let load = try #require(CPULoadCalculator.load(from: [ticks(0, 0, 0)], to: [ticks(1, 0, 1)], kinds: [.unknown]))
        #expect(load.performance == nil)
        #expect(load.efficiency == nil)
    }

    @Test func handlesCounterWraparound() throws {
        let before = [ticks(UInt32.max - 4, 0, UInt32.max - 4)]
        let after = [ticks(5, 0, 5)]
        let load = try #require(CPULoadCalculator.load(from: before, to: after, kinds: []))
        #expect(load.user == 0.5)
    }

    @Test func idleIntervalIsZeroNotNaN() throws {
        let sample = [ticks(5, 5, 5)]
        let load = try #require(CPULoadCalculator.load(from: sample, to: sample, kinds: []))
        #expect(load.total == 0)
        #expect(load.perCore == [0])
    }

    @Test func rejectsMismatchedSamples() {
        #expect(CPULoadCalculator.load(from: [ticks(0, 0, 0)], to: [ticks(1, 1, 1), ticks(1, 1, 1)], kinds: []) == nil)
        #expect(CPULoadCalculator.load(from: [], to: [], kinds: []) == nil)
    }
}
