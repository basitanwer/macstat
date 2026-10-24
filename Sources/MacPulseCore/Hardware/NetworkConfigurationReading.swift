/// Raw access to interface addresses and configuration. Faked in tests.
public protocol NetworkConfigurationReading: Sendable {
    func addresses() -> [InterfaceList.Address]
    /// Costs a few milliseconds; callers cache it and re-read when an unknown interface appears.
    func descriptions() -> [String: InterfaceList.Description]
    func routerAndDNS() -> (router: String?, dnsServers: [String])
    /// `nil` when the Mac has no Wi-Fi interface.
    func wifi() -> Reading<WiFiDetails>?
}
