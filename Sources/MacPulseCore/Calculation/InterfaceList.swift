/// Builds the interface list from raw address entries and SystemConfiguration's interface descriptions.
public enum InterfaceList {
    /// One address of one interface, as `getifaddrs` reports it.
    public struct Address: Sendable, Equatable {
        public enum Family: Sendable { case ipv4, ipv6 }

        public var interface: String
        public var family: Family
        /// Numeric form; IPv6 link-local addresses carry a `%scope` suffix.
        public var address: String
        /// `IFF_UP` and `IFF_RUNNING` are both set.
        public var isRunning: Bool

        public init(interface: String, family: Family, address: String, isRunning: Bool) {
            self.interface = interface
            self.family = family
            self.address = address
            self.isRunning = isRunning
        }
    }

    /// SystemConfiguration's type string (`IEEE80211`, `Ethernet`, `Bridge`) and localized name for an interface.
    public struct Description: Sendable, Equatable {
        public var type: String
        public var displayName: String

        public init(type: String, displayName: String) {
            self.type = type
            self.displayName = displayName
        }
    }

    /// Interfaces that are running and have at least one routable address, the primary first, then by name.
    /// Loopback and link-local-only interfaces (AirDrop's `awdl0`, system `utun`s) are left out.
    public static func build(addresses: [Address], descriptions: [String: Description], primary: String?) -> [NetworkInterface] {
        let routable = addresses.filter { $0.isRunning && isRoutable($0) }
        let names = Set(routable.map(\.interface))
        let interfaces = names.compactMap { name -> NetworkInterface? in
            guard !name.hasPrefix("lo") else { return nil }
            let own = routable.filter { $0.interface == name }
            let description = descriptions[name]
            let kind = kind(name: name, description: description)
            return NetworkInterface(
                name: name,
                displayName: description?.displayName ?? (kind == .vpn ? "VPN" : name),
                kind: kind,
                isPrimary: name == primary,
                ipv4: own.filter { $0.family == .ipv4 }.map(\.address),
                ipv6: own.filter { $0.family == .ipv6 }.map(\.address)
            )
        }
        return interfaces.sorted { ($0.isPrimary ? 0 : 1, $0.name) < ($1.isPrimary ? 0 : 1, $1.name) }
    }

    static func kind(name: String, description: Description?) -> InterfaceKind {
        switch description?.type {
        case "IEEE80211": return .wifi
        case "Bridge": return .bridge
        case "Ethernet": return description?.displayName.hasPrefix("Thunderbolt") == true ? .thunderbolt : .ethernet
        default:
            // Tunnels have no SystemConfiguration description; one with a routable address is a VPN.
            return ["utun", "ipsec", "ppp"].contains { name.hasPrefix($0) } ? .vpn : .other
        }
    }

    private static func isRoutable(_ address: Address) -> Bool {
        switch address.family {
        case .ipv4: !address.address.hasPrefix("169.254.")
        case .ipv6: !address.address.lowercased().hasPrefix("fe80:")
        }
    }
}
