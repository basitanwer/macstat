import Testing
@testable import MacPulseCore

struct MetricFormatTests {
    @Test func percentRoundsAndClamps() {
        #expect(MetricFormat.percent(0.234) == "23%")
        #expect(MetricFormat.percent(0.235) == "24%")
        #expect(MetricFormat.percent(1.4) == "100%")
        #expect(MetricFormat.percent(-0.1) == "0%")
    }

    @Test func gigabytesUseBinaryUnits() {
        #expect(MetricFormat.gigabytes(34_359_738_368) == "32.0 GB")
        #expect(MetricFormat.gigabytes(21_045_339_750) == "19.6 GB")
        #expect(MetricFormat.gigabytes(34_359_738_368, decimals: 0) == "32 GB")
    }

    @Test func durationPicksTwoLargestUnits() {
        #expect(MetricFormat.duration(59) == "0 m")
        #expect(MetricFormat.duration(12 * 60) == "12 m")
        #expect(MetricFormat.duration(4 * 3600 + 12 * 60) == "4 h 12 m")
        #expect(MetricFormat.duration(3 * 86400 + 4 * 3600 + 59) == "3 d 4 h")
    }

    @Test func wattsShowMorePrecisionBelowOneWatt() {
        #expect(MetricFormat.watts(10.86) == "10.9 W")
        #expect(MetricFormat.watts(1.0) == "1.0 W")
        #expect(MetricFormat.watts(0.349) == "0.35 W")
        #expect(MetricFormat.watts(0.02) == "0.02 W")
        #expect(MetricFormat.watts(-0.01) == "0.00 W")
    }

    @Test func loadAverageFormat() {
        #expect(MetricFormat.loadAverage(LoadAverage(one: 2.414, five: 2.08, fifteen: 1.9)) == "2.41 · 2.08 · 1.90")
    }
}
