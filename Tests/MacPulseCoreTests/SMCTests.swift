import Foundation
import Testing
@testable import MacPulseCore

/// An in-memory SMC built from real bytes captured on an M2 Pro running macOS 27.
final class FakeSMC: SMCReading, @unchecked Sendable {
    // Mutated only by tests between calls.
    var values: [(key: SMCKey, type: SMCKey, bytes: [UInt8])]
    var failing = false

    init(_ values: [(String, String, [UInt8])]) {
        self.values = values.map { (SMCKey(stringLiteral: $0.0), SMCKey(stringLiteral: $0.1), $0.2) }
    }

    static func m2Pro() -> FakeSMC {
        FakeSMC([
            ("#KEY", "ui32", [0x00, 0x00, 0x00, 0x0c]),
            ("FNum", "ui8 ", [0x02]),
            ("F0Ac", "flt ", [0x00, 0x00, 0x00, 0x00]),
            ("F0Mn", "flt ", [0x00, 0xc0, 0xa8, 0x44]),
            ("F0Mx", "flt ", [0x00, 0x28, 0xa7, 0x45]),
            ("F1Ac", "flt ", [0x00, 0x00, 0x00, 0x00]),
            ("F1Mn", "flt ", [0x00, 0x40, 0xb6, 0x44]),
            ("F1Mx", "flt ", [0x00, 0x88, 0xb4, 0x45]),
            ("Tp01", "flt ", [0x66, 0x66, 0xd6, 0x40]), // 6.7 °C: not a plausible die temperature
            ("Tp0D", "flt ", [0x00, 0x00, 0x60, 0x42]), // 56.0 °C
            ("Tg0f", "flt ", [0x1a, 0x3d, 0x21, 0x42]), // 40.31 °C
            ("TPD0", "flt ", [0xa4, 0x92, 0x0a, 0x42]), // different sensor family, must be ignored
            ("Te05", "flt ", [0x00, 0x00, 0x2c, 0x42]), // 43.0 °C
            ("Tf04", "flt ", [0x66, 0x66, 0xb0, 0x42]), // 88.2 °C, stuck family: must be ignored
        ])
    }

    private func entry(_ key: SMCKey) throws -> (key: SMCKey, type: SMCKey, bytes: [UInt8]) {
        if failing { throw HardwareError.smc("fake failure") }
        guard let entry = values.first(where: { $0.key == key }) else { throw HardwareError.smc("SMC key \(key) unavailable (132)") }
        return entry
    }

    func keyCount() throws -> Int {
        if failing { throw HardwareError.smc("fake failure") }
        return values.count
    }

    func key(at index: Int) throws -> SMCKey {
        if failing { throw HardwareError.smc("fake failure") }
        return values[index].key
    }

    func info(for key: SMCKey) throws -> SMCKeyInfo {
        let entry = try entry(key)
        return SMCKeyInfo(size: UInt32(entry.bytes.count), type: entry.type)
    }

    func bytes(for key: SMCKey, info: SMCKeyInfo) throws -> [UInt8] {
        try entry(key).bytes
    }
}

struct SMCKeyTests {
    @Test func roundTripsFourCharacterCodes() {
        let key: SMCKey = "F0Ac"
        #expect(key.code == 0x4630_4163)
        #expect(key.description == "F0Ac")
        let names = ["flt ", "toolong", "ab\u{1}c"]
        #expect(SMCKey(names[0])?.description == "flt ")
        #expect(SMCKey(names[1]) == nil)
        #expect(SMCKey(names[2]) == nil)
    }
}

struct SMCRequestTests {
    @Test func encodesFieldsAtVerifiedOffsetsInNativeByteOrder() {
        let request = SMCRequest(command: .readBytes, key: "F0Ac", dataSize: 4, index: 7)
        #expect(request.raw.count == 80)
        // The key is a native little-endian UInt32, not its characters in reading order.
        #expect(Array(request.raw[0..<4]) == [0x63, 0x41, 0x30, 0x46])
        #expect(Array(request.raw[28..<32]) == [4, 0, 0, 0])
        #expect(request.raw[42] == 5)
        #expect(Array(request.raw[44..<48]) == [7, 0, 0, 0])
    }

    @Test func decodesReplyFields() {
        var raw = [UInt8](repeating: 0, count: 80)
        raw.replaceSubrange(0..<4, with: [0x63, 0x41, 0x30, 0x46])
        raw.replaceSubrange(28..<32, with: [4, 0, 0, 0])
        raw.replaceSubrange(32..<36, with: [0x20, 0x74, 0x6c, 0x66]) // "flt " as a native integer
        raw[40] = 132
        raw.replaceSubrange(48..<52, with: [1, 2, 3, 4])
        let reply = SMCRequest(raw: raw)
        #expect(reply.key == "F0Ac")
        #expect(reply.dataSize == 4)
        #expect(reply.dataType == "flt ")
        #expect(reply.result == 132)
        #expect(reply.bytes(count: 4) == [1, 2, 3, 4])
        #expect(reply.bytes(count: 99).count == 32)
    }
}

struct SMCValueDecoderTests {
    @Test func decodesLittleEndianFloatsCapturedFromHardware() {
        #expect(SMCValueDecoder.decode([0x00, 0xc0, 0xa8, 0x44], type: "flt ") == 1350)
        #expect(SMCValueDecoder.decode([0x00, 0x28, 0xa7, 0x45], type: "flt ") == 5349)
        #expect(abs((SMCValueDecoder.decode([0x1a, 0x3d, 0x21, 0x42], type: "flt ") ?? 0) - 40.31) < 0.01)
    }

    @Test func decodesBigEndianIntegersAndFixedPoint() {
        #expect(SMCValueDecoder.decode([0x02], type: "ui8 ") == 2)
        #expect(SMCValueDecoder.decode([0x01, 0x00], type: "ui16") == 256)
        #expect(SMCValueDecoder.decode([0x00, 0x00, 0x09, 0x38], type: "ui32") == 2360)
        #expect(SMCValueDecoder.decode([0x3a, 0x80], type: "sp78") == 58.5)
        #expect(SMCValueDecoder.decode([0xff, 0x00], type: "sp78") == -1)
        #expect(SMCValueDecoder.decode([0x15, 0x18], type: "fpe2") == 1350)
    }

    @Test func rejectsWrongSizesAndUnknownTypes() {
        #expect(SMCValueDecoder.decode([0x00, 0x00], type: "flt ") == nil)
        #expect(SMCValueDecoder.decode([0x00, 0x00, 0xc0, 0x7f], type: "flt ") == nil) // NaN
        #expect(SMCValueDecoder.decode([0x01], type: "ch8*") == nil)
    }
}

private func readingsHaveChipTemperature(_ readings: SensorReadings) -> Bool {
    // GPU and Te sensors report even at idle, so the chip summary should always have a value on Apple Silicon.
    readings.chip.value.map { TemperatureSummary.plausible.contains($0.average) } ?? false
}

struct SensorCatalogTests {
    @Test func discoversCPUGPUAndFanKeysCaseSensitively() throws {
        let catalog = try SensorCatalog.discover(FakeSMC.m2Pro())
        #expect(catalog.temperatures[.performanceCores]?.map(\.key.description) == ["Tp01", "Tp0D"])
        #expect(catalog.temperatures[.gpu]?.map(\.key.description) == ["Tg0f"])
        #expect(catalog.temperatures[.otherDie]?.map(\.key.description) == ["Te05"])
        #expect(catalog.fans.map(\.index) == [0, 1])
    }

    @Test func summarisesOnlyPlausibleTemperatures() throws {
        let smc = FakeSMC.m2Pro()
        let readings = try SensorCatalog.discover(smc).read(smc)
        #expect(readings.cpu == .value(TemperatureSummary(maximum: 56, average: 56, sensorCount: 1)))
        #expect(readings.gpu.value?.sensorCount == 1)
        let fans = try #require(readings.fans.value)
        #expect(fans.map(\.isOff) == [true, true])
        #expect(fans.map(\.minimumRPM) == [1350, 1458])
        #expect(fans.map(\.maximumRPM) == [5349, 5777])
    }

    @Test func chipAveragesOnlySteadyGroups() throws {
        let smc = FakeSMC.m2Pro()
        let readings = try SensorCatalog.discover(smc).read(smc)
        // Te05 43 and Tg0f 40.31 only: performance-core, TPD and Tf sensors are excluded from the chip number.
        let chip = try #require(readings.chip.value)
        #expect(chip.sensorCount == 2)
        #expect(chip.maximum == 43)
        #expect(abs(chip.average - (43 + 40.31) / 2) < 0.01)
        #expect(readings.groups.map(\.group) == [.performanceCores, .otherDie, .gpu])
        #expect(readings.groups.first?.values == [SensorValue(key: "Tp0D", celsius: 56)])
    }

    @Test func chipStillReportsWhenPerformanceCoresAreIdle() throws {
        let smc = FakeSMC([
            ("Tp01", "flt ", [0x66, 0x66, 0xd6, 0x40]),
            ("Te05", "flt ", [0x00, 0x00, 0x2c, 0x42]),
            ("Tg0f", "flt ", [0x1a, 0x3d, 0x21, 0x42]),
        ])
        let readings = try SensorCatalog.discover(smc).read(smc)
        #expect(readings.cpu == .unavailable(reason: SensorReadings.performanceCoresIdleReason))
        let chip = try #require(readings.chip.value)
        #expect(chip.sensorCount == 2)
        #expect(chip.maximum == 43)
    }

    @Test(arguments: [(45.0, TemperatureLevel.normal), (59.9, .normal), (60, .warm), (69.9, .warm), (70, .hot), (95, .hot)])
    func temperatureLevels(celsius: Double, level: TemperatureLevel) {
        #expect(TemperatureLevel(celsius: celsius) == level)
    }

    @Test func reportsMissingGroupsAsUnavailable() throws {
        let smc = FakeSMC([("Tp0D", "flt ", [0x00, 0x00, 0x60, 0x42])])
        let readings = try SensorCatalog.discover(smc).read(smc)
        #expect(readings.gpu == .unavailable(reason: "No GPU temperature sensors found on this Mac"))
        #expect(readings.fans == .unavailable(reason: "No fans reported by this Mac"))
        #expect(readings.cpu.value?.maximum == 56)
    }

    @Test func implausibleOnlyGroupIsUnavailableNotZero() throws {
        let smc = FakeSMC([("Tp01", "flt ", [0x66, 0x66, 0xd6, 0x40])])
        let readings = try SensorCatalog.discover(smc).read(smc)
        #expect(readings.cpu == .unavailable(reason: SensorReadings.performanceCoresIdleReason))
    }

    @Test func temperatureSummaryFiltersRange() {
        #expect(TemperatureSummary.summarising([5, 8.43, 15, 50, 70, 150]) == TemperatureSummary(maximum: 70, average: 60, sensorCount: 2))
        #expect(TemperatureSummary.summarising([]) == nil)
    }
}

struct SamplerSensorTests {
    private let ticks = [CoreTicks(user: 0, system: 0, idle: 0, nice: 0)]

    private final class Reader: SystemReading, @unchecked Sendable {
        func cpuTicks() throws -> [CoreTicks] { [CoreTicks(user: 0, system: 0, idle: 0, nice: 0)] }
        func memoryCounters() throws -> MemoryCounters { throw HardwareError.sysctl("unused") }
        func thermalLevel() -> ThermalLevel { .nominal }
        func loadAverage() -> LoadAverage? { nil }
        func uptime(now: Date) -> TimeInterval? { nil }
    }

    @Test func failureIsReportedAndRetriedAfterSensorsWereHidden() async {
        let smc = FakeSMC.m2Pro()
        smc.failing = true
        let sampler = Sampler(reader: Reader(), energyReader: nil, openSMC: { smc }, coreKinds: [])

        let failed = await sampler.sample()
        #expect(failed.sensors.cpu.unavailableReason?.hasPrefix("Couldn't read the SMC") == true)

        smc.failing = false
        // Still failed until sensors are hidden and shown again (the next popover open).
        #expect(await sampler.sample().sensors.cpu.value == nil)
        _ = await sampler.sample(detail: [])
        #expect(await sampler.sample().sensors.cpu.value?.maximum == 56)
    }

    @Test func hiddenSensorsAreNotRead() async {
        let smc = FakeSMC.m2Pro()
        smc.failing = true
        let sampler = Sampler(reader: Reader(), energyReader: nil, openSMC: { smc }, coreKinds: [])
        let hidden = await sampler.sample(detail: [])
        #expect(hidden.sensors.cpu == .unavailable(reason: Sampler.notSampledReason))
    }

    @Test func historyReadReadsSensors() async {
        let sampler = Sampler(reader: Reader(), energyReader: nil, openSMC: { FakeSMC.m2Pro() }, coreKinds: [])
        #expect(await sampler.sample(detail: .history).sensors.cpu.value?.maximum == 56)
    }
}

struct SMCConnectionTests {
    /// Known fan limits on the target Mac catch any byte-order or offset mistake end to end.
    @Test func readsKnownFanLimitsOnTargetMac() throws {
        let smc = try SMCConnection()
        let catalog = try SensorCatalog.discover(smc)
        #expect(catalog.temperatures[.performanceCores]?.isEmpty == false)
        #expect(catalog.temperatures[.gpu]?.isEmpty == false)
        #expect(readingsHaveChipTemperature(catalog.read(smc)))
        let readings = catalog.read(smc)
        // Idle performance cores report no plausible values, so either outcome is valid; a fake 0 °C is not.
        switch readings.cpu {
        case .value(let summary): #expect((20...110).contains(summary.maximum))
        case .unavailable(let reason): #expect(reason == SensorReadings.performanceCoresIdleReason)
        }
        guard Sysctl.string("hw.model") == "Mac14,10" else { return }
        let fans = try #require(readings.fans.value)
        #expect(fans.map(\.minimumRPM) == [1350, 1458])
        #expect(fans.map(\.maximumRPM) == [5349, 5777])
    }

    @Test func missingKeyThrowsInsteadOfReturningZeros() throws {
        let smc = try SMCConnection()
        #expect(throws: HardwareError.self) { try smc.info(for: "ZZZZ") }
    }
}

struct ThermalFormatTests {
    @Test func formatsTemperatureAndRPM() {
        #expect(DisplayUnits().temperature(71.6) == "72°")
        #expect(MetricFormat.rpm(0) == "0 rpm")
        #expect(MetricFormat.rpm(950) == "950 rpm")
        #expect(MetricFormat.rpm(1350) == "1,350 rpm")
        #expect(MetricFormat.rpm(12_345_678) == "12,345,678 rpm")
    }
}
