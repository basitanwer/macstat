import Testing
@testable import MacPulseCore

struct MemoryCalculatorTests {
    private func counters(anonymous: UInt64 = 100, purgeable: UInt64 = 10, external: UInt64 = 40,
                          wired: UInt64 = 20, compressed: UInt64 = 5, total: UInt64 = 1_600) -> MemoryCounters {
        MemoryCounters(pageSize: 4, internalPages: anonymous, purgeablePages: purgeable, externalPages: external,
                       wiredPages: wired, compressedPages: compressed, totalBytes: total, swapUsedBytes: 7,
                       pressure: .warning)
    }

    @Test func matchesActivityMonitorBreakdown() {
        let usage = MemoryCalculator.usage(from: counters())
        #expect(usage.app == 360)
        #expect(usage.wired == 80)
        #expect(usage.compressed == 20)
        #expect(usage.cached == 200)
        #expect(usage.used == 460)
        #expect(usage.usedFraction == 460.0 / 1_600)
        #expect(usage.swapUsed == 7)
        #expect(usage.pressure == .warning)
    }

    @Test func purgeableLargerThanInternalDoesNotUnderflow() {
        let usage = MemoryCalculator.usage(from: counters(anonymous: 5, purgeable: 9))
        #expect(usage.app == 0)
    }

    @Test func zeroTotalGivesZeroFraction() {
        #expect(MemoryCalculator.usage(from: counters(total: 0)).usedFraction == 0)
    }

    @Test(arguments: [(Int32(1), MemoryPressure.normal), (2, .warning), (4, .critical), (0, .normal)])
    func mapsKernelPressureLevel(level: Int32, expected: MemoryPressure) {
        #expect(MemoryPressure(kernelLevel: level) == expected)
    }
}
