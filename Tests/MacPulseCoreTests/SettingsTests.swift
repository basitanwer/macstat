import Testing
@testable import MacPulseCore

struct DisplayUnitsTests {
    @Test func temperatureInFahrenheit() {
        let units = DisplayUnits(temperature: .fahrenheit)
        #expect(units.temperature(72) == "162°")
        #expect(units.degrees(100) == 212)
        #expect(abs(units.celsius(fromDegrees: 158) - 70) < 1e-9)
        #expect(units.temperatureSymbol == "°F")
        #expect(DisplayUnits().temperature(47.4) == "47°")
    }

    @Test func bitRates() {
        #expect(MetricFormat.bitRate(0) == "0.0 Mbps")
        #expect(MetricFormat.bitRate(100) == "<0.1 Mbps")
        #expect(MetricFormat.bitRate(118_000) == "0.9 Mbps")
        #expect(MetricFormat.bitRate(3_500_000) == "28 Mbps")
        #expect(MetricFormat.bitRate(200_000_000) == "1.6 Gbps")
        #expect(DisplayUnits(throughput: .bits).throughput(3_500_000) == "28 Mbps")
        #expect(DisplayUnits().throughput(3_500_000) == "3.5 MB/s")
    }
}

struct MenuBarOptionsTests {
    @Test func lastVisiblePartCantBeHidden() {
        var options = MenuBarOptions(cpu: .hidden, memory: .hidden)
        #expect(!options.canHideNetwork)
        #expect(options.canHideCPU)
        options.memory = .number
        #expect(options.canHideNetwork)
        #expect(options.canHideMemory)
    }

    @Test func allHiddenFallsBackToCPU() {
        #expect(MenuBarOptions(cpu: .hidden, memory: .hidden, network: .hidden).normalised.cpu == .bars)
    }

    @Test func extrasNeedTheirReadings() {
        #expect(MenuBarOptions().sampleDetail == [])
        #expect(MenuBarOptions(extras: [.fanSpeed]).sampleDetail == .sensors)
        #expect(MenuBarOptions(extras: [.chipTemperature, .chipPower]).sampleDetail == [.sensors, .power])
    }
}
