import Foundation

/// The readings the Dashboard charts at one moment. Missing values keep the snapshot's reason so a gap can explain itself.
public struct HistoryPoint: Sendable, Equatable {
    public var date: Date
    /// Total CPU load, 0...1.
    public var cpu: Reading<Double>
    /// Bytes in use (app + wired + compressed).
    public var memoryUsed: Reading<Double>
    /// Watts per component.
    public var power: [PowerComponent: Reading<Double>]
    /// Average of the always-reporting die sensors, °C.
    public var chipTemperature: Reading<Double>
    /// Hottest performance-core sensor, °C. Only reports while those cores are busy.
    public var hottestPerformanceCore: Reading<Double>
    /// Primary interface, bytes per second.
    public var upload: Reading<Double>
    public var download: Reading<Double>
    /// RPM per fan, by SMC index. Empty on a Mac without fans.
    public var fans: Reading<[Double]>

    public init(
        date: Date, cpu: Reading<Double>, memoryUsed: Reading<Double>, power: [PowerComponent: Reading<Double>],
        chipTemperature: Reading<Double>, hottestPerformanceCore: Reading<Double>,
        upload: Reading<Double>, download: Reading<Double>, fans: Reading<[Double]>
    ) {
        self.date = date
        self.cpu = cpu
        self.memoryUsed = memoryUsed
        self.power = power
        self.chipTemperature = chipTemperature
        self.hottestPerformanceCore = hottestPerformanceCore
        self.upload = upload
        self.download = download
        self.fans = fans
    }

    public init(_ snapshot: SystemSnapshot) {
        self.init(
            date: snapshot.date,
            cpu: snapshot.cpu.map(\.total),
            memoryUsed: snapshot.memory.map { Double($0.used) },
            power: Dictionary(uniqueKeysWithValues: PowerComponent.allCases.map { ($0, snapshot.power[$0]) }),
            chipTemperature: snapshot.sensors.chip.map(\.average),
            hottestPerformanceCore: snapshot.sensors.cpu.map(\.maximum),
            upload: snapshot.network.map(\.uploadBytesPerSecond),
            download: snapshot.network.map(\.downloadBytesPerSecond),
            fans: snapshot.sensors.fans.map { $0.map(\.rpm) }
        )
    }

    public subscript(component: PowerComponent) -> Reading<Double> {
        power[component] ?? .unavailable(reason: "Not measured")
    }
}
