/// The Mac's addresses as the internet sees them.
public struct PublicAddresses: Sendable, Equatable {
    public var ipv4: Reading<String>
    public var ipv6: Reading<String>

    public init(ipv4: Reading<String>, ipv6: Reading<String>) {
        self.ipv4 = ipv4
        self.ipv6 = ipv6
    }
}
