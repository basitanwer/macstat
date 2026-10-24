/// Upload and download rate of one interface between two samples.
public struct NetworkThroughput: Sendable, Equatable {
    /// BSD name, e.g. `en0`.
    public var interface: String
    public var uploadBytesPerSecond: Double
    public var downloadBytesPerSecond: Double

    public init(interface: String, uploadBytesPerSecond: Double, downloadBytesPerSecond: Double) {
        self.interface = interface
        self.uploadBytesPerSecond = uploadBytesPerSecond
        self.downloadBytesPerSecond = downloadBytesPerSecond
    }
}
