import Foundation

/// One `powermetrics -f plist` record, reduced to the values MacPulse shows.
public struct PowermetricsSample: Sendable, Equatable {
    public var elapsed: TimeInterval
    public var watts: [PowerComponent: Double]

    public init(elapsed: TimeInterval, watts: [PowerComponent: Double]) {
        self.elapsed = elapsed
        self.watts = watts
    }
}

/// Parses the NUL-separated plist stream that `powermetrics -f plist` writes.
enum PowermetricsParser {
    private static let keys: [(key: String, component: PowerComponent)] = [
        ("cpu_power", .cpu), ("gpu_power", .gpu), ("ane_power", .neuralEngine),
    ]

    /// Removes and returns every complete record at the front of `buffer`, leaving a partial one in place.
    static func takeRecords(from buffer: inout Data) -> [Data] {
        var records: [Data] = []
        while let end = buffer.firstIndex(of: 0) {
            records.append(buffer[buffer.startIndex..<end])
            buffer.removeSubrange(buffer.startIndex...end)
        }
        return records
    }

    static func sample(from record: Data) -> PowermetricsSample? {
        guard let plist = try? PropertyListSerialization.propertyList(from: record, format: nil) as? [String: Any],
              let elapsed = (plist["elapsed_ns"] as? NSNumber)?.doubleValue,
              let processor = plist["processor"] as? [String: Any] else { return nil }

        var watts: [PowerComponent: Double] = [:]
        for (key, component) in keys {
            if let milliwatts = (processor[key] as? NSNumber)?.doubleValue, milliwatts.isFinite, milliwatts >= 0 {
                watts[component] = milliwatts / 1000
            }
        }
        return watts.isEmpty ? nil : PowermetricsSample(elapsed: elapsed / 1e9, watts: watts)
    }
}
