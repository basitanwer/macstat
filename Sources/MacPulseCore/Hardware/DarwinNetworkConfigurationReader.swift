import CoreWLAN
import Darwin
import SystemConfiguration

/// Reads addresses (`getifaddrs`), interface names and router/DNS (SystemConfiguration) and Wi-Fi details (CoreWLAN).
public struct DarwinNetworkConfigurationReader: NetworkConfigurationReading {
    public init() {}

    public func addresses() -> [InterfaceList.Address] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return [] }
        defer { freeifaddrs(list) }

        var result: [InterfaceList.Address] = []
        var entry = list
        while let current = entry?.pointee {
            entry = current.ifa_next
            guard let address = current.ifa_addr else { continue }
            let family: InterfaceList.Address.Family
            switch Int32(address.pointee.sa_family) {
            case AF_INET: family = .ipv4
            case AF_INET6: family = .ipv6
            default: continue
            }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let running = UInt32(IFF_UP | IFF_RUNNING)
            result.append(InterfaceList.Address(
                interface: String(cString: current.ifa_name), family: family,
                address: String(decoding: host.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self),
                isRunning: current.ifa_flags & running == running
            ))
        }
        return result
    }

    public func descriptions() -> [String: InterfaceList.Description] {
        guard let interfaces = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] else { return [:] }
        var result: [String: InterfaceList.Description] = [:]
        for interface in interfaces {
            guard let name = SCNetworkInterfaceGetBSDName(interface) as String?,
                  let type = SCNetworkInterfaceGetInterfaceType(interface) as String? else { continue }
            result[name] = InterfaceList.Description(
                type: type, displayName: SCNetworkInterfaceGetLocalizedDisplayName(interface) as String? ?? name
            )
        }
        return result
    }

    public func routerAndDNS() -> (router: String?, dnsServers: [String]) {
        guard let store = SCDynamicStoreCreate(nil, "MacPulse" as CFString, nil, nil) else { return (nil, []) }
        let ipv4 = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any]
        let dns = SCDynamicStoreCopyValue(store, "State:/Network/Global/DNS" as CFString) as? [String: Any]
        return (ipv4?["Router"] as? String, dns?["ServerAddresses"] as? [String] ?? [])
    }

    public func wifi() -> Reading<WiFiDetails>? {
        guard let interface = CWWiFiClient.shared().interface() else { return nil }
        guard interface.powerOn() else { return .unavailable(reason: "Wi-Fi is off") }
        guard let channel = interface.wlanChannel(), interface.rssiValue() != 0 else {
            return .unavailable(reason: "Wi-Fi isn't connected to a network")
        }
        return .value(WiFiDetails(
            signal: interface.rssiValue(),
            noise: interface.noiseMeasurement(),
            transmitRateMbps: interface.transmitRate(),
            channel: channel.channelNumber,
            band: WiFiDescription.band(channel.channelBand.rawValue),
            width: WiFiDescription.width(channel.channelWidth.rawValue),
            standard: WiFiDescription.standard(phyMode: interface.activePHYMode().rawValue),
            security: WiFiDescription.security(interface.security().rawValue)
        ))
    }
}
