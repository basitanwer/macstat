/// The SMC keys MacPulse reads, discovered once by enumerating the SMC rather than hard-coded per model.
struct SensorCatalog: Sendable {
    struct Entry: Sendable, Equatable {
        let key: SMCKey
        let info: SMCKeyInfo
    }

    struct FanKeys: Sendable, Equatable {
        let index: Int
        let actual: Entry
        let minimum: Entry?
        let maximum: Entry?
    }

    /// SMC key prefixes per group. Case-sensitive: `TPD*` is a different, cooler family than `Tp*`.
    /// `Tf*` (stuck at 88.2 °C) and HID sensors are deliberately not used (see feasibility).
    static let prefixes: [(group: SensorGroup, prefix: String)] = [
        (.performanceCores, "Tp"), (.otherDie, "Te"), (.gpu, "Tg"),
    ]

    let temperatures: [SensorGroup: [Entry]]
    let fans: [FanKeys]

    static func discover(_ smc: some SMCReading) throws -> SensorCatalog {
        var temperatures: [SensorGroup: [Entry]] = [:]
        for index in 0..<(try smc.keyCount()) {
            let key = try smc.key(at: index)
            // Filter by name before asking for key info, which halves the IOKit calls.
            guard let group = prefixes.first(where: { key.hasPrefix($0.prefix) })?.group,
                  let info = try? smc.info(for: key), info.type == "flt " else { continue }
            temperatures[group, default: []].append(Entry(key: key, info: info))
        }
        return SensorCatalog(temperatures: temperatures, fans: discoverFans(smc))
    }

    private static func discoverFans(_ smc: some SMCReading) -> [FanKeys] {
        let countKey: SMCKey = "FNum"
        guard let info = try? smc.info(for: countKey),
              let bytes = try? smc.bytes(for: countKey, info: info),
              let count = SMCValueDecoder.decode(bytes, type: info.type) else { return [] }

        return (0..<min(Int(count), 10)).compactMap { index in
            func entry(_ suffix: String) -> Entry? {
                guard let key = SMCKey("F\(index)\(suffix)"), let info = try? smc.info(for: key) else { return nil }
                return Entry(key: key, info: info)
            }
            guard let actual = entry("Ac") else { return nil }
            return FanKeys(index: index, actual: actual, minimum: entry("Mn"), maximum: entry("Mx"))
        }
    }

    /// Reads current values. A failing individual key is skipped; implausible values are dropped.
    func read(_ smc: some SMCReading) -> SensorReadings {
        let groups = SensorGroup.allCases.compactMap { group -> SensorGroupReading? in
            guard let entries = temperatures[group], !entries.isEmpty else { return nil }
            let values = entries.compactMap { entry -> SensorValue? in
                guard let celsius = value(of: entry, smc: smc), TemperatureSummary.plausible.contains(celsius) else { return nil }
                return SensorValue(key: entry.key.description, celsius: celsius)
            }
            return SensorGroupReading(group: group, values: values)
        }
        return SensorReadings(
            chip: chip(groups),
            cpu: summary(groups, .performanceCores, name: "CPU", noValuesReason: SensorReadings.performanceCoresIdleReason),
            gpu: summary(groups, .gpu, name: "GPU", noValuesReason: "GPU temperature sensors returned no plausible values"),
            groups: groups,
            fans: readFans(smc)
        )
    }

    /// Groups that report at idle as well as under load, so their average is steady.
    static let chipGroups: [SensorGroup] = [.otherDie, .gpu]

    private func chip(_ groups: [SensorGroupReading]) -> Reading<TemperatureSummary> {
        let steady = groups.filter { Self.chipGroups.contains($0.group) }
        let summary = TemperatureSummary.summarising(steady.flatMap { $0.values.map(\.celsius) })
        return summary.map(Reading.value) ?? .unavailable(reason: "No chip temperature sensors are reporting plausible values")
    }

    private func summary(_ groups: [SensorGroupReading], _ group: SensorGroup, name: String, noValuesReason: String) -> Reading<TemperatureSummary> {
        guard let reading = groups.first(where: { $0.group == group }) else {
            return .unavailable(reason: "No \(name) temperature sensors found on this Mac")
        }
        return reading.summary.map(Reading.value) ?? .unavailable(reason: noValuesReason)
    }

    private func readFans(_ smc: some SMCReading) -> Reading<[Fan]> {
        guard !fans.isEmpty else { return .unavailable(reason: "No fans reported by this Mac") }
        let readings = fans.compactMap { keys -> Fan? in
            guard let rpm = value(of: keys.actual, smc: smc) else { return nil }
            return Fan(
                index: keys.index, rpm: max(0, rpm),
                minimumRPM: keys.minimum.flatMap { value(of: $0, smc: smc) },
                maximumRPM: keys.maximum.flatMap { value(of: $0, smc: smc) }
            )
        }
        return readings.isEmpty ? .unavailable(reason: "Fan speeds couldn't be read") : .value(readings)
    }

    private func value(of entry: Entry, smc: some SMCReading) -> Double? {
        guard let bytes = try? smc.bytes(for: entry.key, info: entry.info) else { return nil }
        return SMCValueDecoder.decode(bytes, type: entry.info.type)
    }
}
