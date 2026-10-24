/// Raw access to cumulative chip energy counters. Faked in tests.
public protocol EnergyReading: Sendable {
    func energyCounters() throws -> EnergyCounters
}

/// Maps IOReport "Energy Model" channels to components and units to nanojoules.
enum EnergyChannel {
    static func component(forChannel name: String) -> PowerComponent? {
        switch name {
        case "CPU Energy": return .cpu
        // The nJ GPU channel comes from the GPU driver; the mJ "GPU0" channels come from the power manager.
        case "GPU Energy": return .gpu
        default:
            if isNumbered(name, prefix: "ANE") { return .neuralEngine }
            if isNumbered(name, prefix: "DRAM") { return .memory }
            return nil
        }
    }

    static func nanojoulesPerUnit(_ label: String) -> Int64? {
        switch label {
        case "nJ": 1
        case "uJ", "µJ": 1_000
        case "mJ": 1_000_000
        case "J": 1_000_000_000
        default: nil
        }
    }

    private static func isNumbered(_ name: String, prefix: String) -> Bool {
        name.hasPrefix(prefix) && name.count > prefix.count && name.dropFirst(prefix.count).allSatisfy(\.isNumber)
    }
}
