/// What the Network page shows beyond the primary interface's rates.
public struct NetworkDetails: Sendable, Equatable {
    /// Active interfaces with a routable address, the primary one first.
    public var interfaces: [NetworkInterface]
    /// IPv4 default gateway of the primary interface.
    public var router: String?
    /// Resolvers macOS uses first (may be a VPN's, e.g. Tailscale's 100.100.100.100).
    public var dnsServers: [String]
    /// `nil` when the Mac has no Wi-Fi hardware.
    public var wifi: Reading<WiFiDetails>?

    public init(interfaces: [NetworkInterface], router: String?, dnsServers: [String], wifi: Reading<WiFiDetails>?) {
        self.interfaces = interfaces
        self.router = router
        self.dnsServers = dnsServers
        self.wifi = wifi
    }
}

public enum InterfaceKind: Sendable, Equatable {
    case wifi, ethernet, thunderbolt, bridge, vpn, other
}

public struct NetworkInterface: Sendable, Equatable {
    /// BSD name, e.g. `en0`.
    public var name: String
    /// macOS's name for it ("Wi-Fi", "Thunderbolt 1"), or a generic one ("VPN") when macOS has none.
    public var displayName: String
    public var kind: InterfaceKind
    public var isPrimary: Bool
    public var ipv4: [String]
    /// Global and unique-local addresses; link-local (`fe80::`) ones are left out.
    public var ipv6: [String]
    public var throughput: Reading<NetworkThroughput>

    public init(name: String, displayName: String, kind: InterfaceKind, isPrimary: Bool, ipv4: [String], ipv6: [String],
                throughput: Reading<NetworkThroughput> = .unavailable(reason: "Collecting first sample")) {
        self.name = name
        self.displayName = displayName
        self.kind = kind
        self.isPrimary = isPrimary
        self.ipv4 = ipv4
        self.ipv6 = ipv6
        self.throughput = throughput
    }
}

/// Wi-Fi link details readable without Location permission (so no network name).
public struct WiFiDetails: Sendable, Equatable {
    /// dBm.
    public var signal: Int
    /// dBm.
    public var noise: Int
    public var transmitRateMbps: Double
    public var channel: Int
    /// "2.4 GHz", "5 GHz", "6 GHz"; `nil` if CoreWLAN reports an unknown band.
    public var band: String?
    /// "20 MHz" … "160 MHz"; `nil` if unknown.
    public var width: String?
    /// "802.11ax (Wi-Fi 6)"; `nil` if unknown.
    public var standard: String?
    /// "WPA2 Personal"; `nil` if unknown.
    public var security: String?

    public init(signal: Int, noise: Int, transmitRateMbps: Double, channel: Int,
                band: String?, width: String?, standard: String?, security: String?) {
        self.signal = signal
        self.noise = noise
        self.transmitRateMbps = transmitRateMbps
        self.channel = channel
        self.band = band
        self.width = width
        self.standard = standard
        self.security = security
    }
}
