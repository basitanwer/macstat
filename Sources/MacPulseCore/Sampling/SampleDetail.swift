/// Optional, costlier parts of a sample, taken only while something on screen needs them.
public struct SampleDetail: OptionSet, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let power = SampleDetail(rawValue: 1 << 0)
    public static let sensors = SampleDetail(rawValue: 1 << 1)
    public static let processes = SampleDetail(rawValue: 1 << 2)
    /// Interfaces, addresses and Wi-Fi details for the Network page.
    public static let network = SampleDetail(rawValue: 1 << 3)

    public static let all: SampleDetail = [.power, .sensors, .processes, .network]
}
