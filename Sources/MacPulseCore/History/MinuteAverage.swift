import Foundation

/// Averages the points of one minute. Missing samples are skipped; a reading with no value in the whole minute
/// stays unavailable with the latest reason, never 0.
enum MinuteAverage {
    static func of(_ points: [HistoryPoint], at date: Date) -> HistoryPoint? {
        guard !points.isEmpty else { return nil }
        return HistoryPoint(
            date: date,
            cpu: mean(points.map(\.cpu)),
            memoryUsed: mean(points.map(\.memoryUsed)),
            power: Dictionary(uniqueKeysWithValues: PowerComponent.allCases.map { component in
                (component, mean(points.map { $0[component] }))
            }),
            chipTemperature: mean(points.map(\.chipTemperature)),
            hottestPerformanceCore: mean(points.map(\.hottestPerformanceCore)),
            upload: mean(points.map(\.upload)),
            download: mean(points.map(\.download)),
            fans: meanPerFan(points.map(\.fans))
        )
    }

    static func mean(_ readings: [Reading<Double>]) -> Reading<Double> {
        let values = readings.compactMap(\.value)
        guard !values.isEmpty else { return .unavailable(reason: latestReason(readings)) }
        return .value(values.reduce(0, +) / Double(values.count))
    }

    /// Each fan is averaged over the samples that include it.
    private static func meanPerFan(_ readings: [Reading<[Double]>]) -> Reading<[Double]> {
        let samples = readings.compactMap(\.value)
        guard !samples.isEmpty else { return .unavailable(reason: latestReason(readings)) }
        let fanCount = samples.map(\.count).max() ?? 0
        return .value((0..<fanCount).map { index in
            let rpms = samples.compactMap { $0.indices.contains(index) ? $0[index] : nil }
            return rpms.reduce(0, +) / Double(rpms.count)
        })
    }

    private static func latestReason<Value>(_ readings: [Reading<Value>]) -> String {
        readings.reversed().lazy.compactMap(\.unavailableReason).first ?? "Not measured"
    }
}
