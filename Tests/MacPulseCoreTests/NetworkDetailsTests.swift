import Foundation
import Testing
@testable import MacPulseCore

/// Addresses and descriptions in the shape this M2 Pro reported (Wi-Fi primary, Tailscale on utun4), with documentation addresses.
private enum Fixture {
    static func address(_ interface: String, _ family: InterfaceList.Address.Family, _ address: String, running: Bool = true) -> InterfaceList.Address {
        InterfaceList.Address(interface: interface, family: family, address: address, isRunning: running)
    }

    static let addresses = [
        address("lo0", .ipv4, "127.0.0.1"),
        address("lo0", .ipv6, "::1"),
        address("lo0", .ipv6, "fe80::1%lo0"),
        address("en0", .ipv6, "fe80::1%en0"),
        address("en0", .ipv6, "2001:db8:1::1"),
        address("en0", .ipv6, "2001:db8:1::2"),
        address("en0", .ipv4, "192.0.2.100"),
        address("awdl0", .ipv6, "fe80::2%awdl0"),
        address("llw0", .ipv6, "fe80::2%llw0"),
        address("utun0", .ipv6, "fe80::3%utun0"),
        address("utun4", .ipv6, "fe80::4%utun4"),
        address("utun4", .ipv4, "100.64.12.34"),
        address("utun4", .ipv6, "fd7a:115c:a1e0::1234"),
    ]

    static let descriptions: [String: InterfaceList.Description] = [
        "en0": .init(type: "IEEE80211", displayName: "Wi-Fi"),
        "en1": .init(type: "Ethernet", displayName: "Thunderbolt 1"),
        "en4": .init(type: "Ethernet", displayName: "Ethernet Adapter (en4)"),
        "bridge0": .init(type: "Bridge", displayName: "Thunderbolt Bridge"),
    ]
}

struct InterfaceListTests {
    @Test func keepsRoutableInterfacesPrimaryFirst() {
        let list = InterfaceList.build(addresses: Fixture.addresses, descriptions: Fixture.descriptions, primary: "en0")
        #expect(list.map(\.name) == ["en0", "utun4"])
        #expect(list[0] == NetworkInterface(name: "en0", displayName: "Wi-Fi", kind: .wifi, isPrimary: true,
                                            ipv4: ["192.0.2.100"], ipv6: ["2001:db8:1::1", "2001:db8:1::2"]))
        #expect(list[1] == NetworkInterface(name: "utun4", displayName: "VPN", kind: .vpn, isPrimary: false,
                                            ipv4: ["100.64.12.34"], ipv6: ["fd7a:115c:a1e0::1234"]))
    }

    @Test func primaryMovesToTheFront() {
        let list = InterfaceList.build(addresses: Fixture.addresses, descriptions: Fixture.descriptions, primary: "utun4")
        #expect(list.map(\.name) == ["utun4", "en0"])
    }

    @Test func offlineHasNoPrimary() {
        let list = InterfaceList.build(addresses: Fixture.addresses, descriptions: Fixture.descriptions, primary: nil)
        #expect(list.allSatisfy { !$0.isPrimary })
    }

    @Test func downInterfacesAndSelfAssignedAddressesAreLeftOut() {
        let addresses = [
            Fixture.address("en5", .ipv4, "192.0.2.31", running: false),
            Fixture.address("en6", .ipv4, "169.254.10.2"),
        ]
        #expect(InterfaceList.build(addresses: addresses, descriptions: [:], primary: nil).isEmpty)
    }

    @Test func kinds() {
        #expect(InterfaceList.kind(name: "en0", description: Fixture.descriptions["en0"]) == .wifi)
        #expect(InterfaceList.kind(name: "en1", description: Fixture.descriptions["en1"]) == .thunderbolt)
        #expect(InterfaceList.kind(name: "en4", description: Fixture.descriptions["en4"]) == .ethernet)
        #expect(InterfaceList.kind(name: "bridge0", description: Fixture.descriptions["bridge0"]) == .bridge)
        #expect(InterfaceList.kind(name: "utun4", description: nil) == .vpn)
        #expect(InterfaceList.kind(name: "ipsec0", description: nil) == .vpn)
        #expect(InterfaceList.kind(name: "gif0", description: nil) == .other)
    }
}

struct WiFiDescriptionTests {
    @Test func namesKnownValues() {
        #expect(WiFiDescription.standard(phyMode: 6) == "802.11ax (Wi-Fi 6)")
        #expect(WiFiDescription.standard(phyMode: 7) == "802.11be (Wi-Fi 7)")
        #expect(WiFiDescription.band(1) == "2.4 GHz")
        #expect(WiFiDescription.band(2) == "5 GHz")
        #expect(WiFiDescription.width(2) == "40 MHz")
        #expect(WiFiDescription.security(4) == "WPA2 Personal")
        #expect(WiFiDescription.security(13) == "WPA2/WPA3 Personal")
    }

    @Test func unknownValuesAreNil() {
        #expect(WiFiDescription.standard(phyMode: 0) == nil)
        #expect(WiFiDescription.standard(phyMode: 99) == nil)
        #expect(WiFiDescription.band(0) == nil)
        #expect(WiFiDescription.width(5) == nil)
        #expect(WiFiDescription.security(Int.max) == nil)
    }
}

private final class FakeConfiguration: NetworkConfigurationReading, @unchecked Sendable {
    // Changed by the test between samples, never concurrently.
    var addressList = Fixture.addresses
    var descriptionReads = 0

    func addresses() -> [InterfaceList.Address] { addressList }
    func descriptions() -> [String: InterfaceList.Description] {
        descriptionReads += 1
        return Fixture.descriptions
    }
    func routerAndDNS() -> (router: String?, dnsServers: [String]) { ("192.0.2.1", ["100.100.100.100"]) }
    func wifi() -> Reading<WiFiDetails>? { .unavailable(reason: "Wi-Fi isn't connected to a network") }
}

private final class CountingNetworkReader: NetworkReading, @unchecked Sendable {
    // Accessed only from the Sampler actor, one call at a time.
    var bytes: UInt64 = 0

    func counters(for interface: String) throws -> InterfaceCounters {
        bytes += 2_000
        return InterfaceCounters(name: interface, index: 1, bytesIn: bytes, bytesOut: 0)
    }
}

private struct FixedPrimary: PrimaryInterfaceSource {
    let primaryInterface: String?
}

private struct NoCPUReader: SystemReading {
    func cpuTicks() throws -> [CoreTicks] { [] }
    func memoryCounters() throws -> MemoryCounters { throw HardwareError.sysctl("hw.memsize") }
    func thermalLevel() -> ThermalLevel { .nominal }
    func loadAverage() -> LoadAverage? { nil }
    func uptime(now: Date) -> TimeInterval? { nil }
}

struct SamplerNetworkDetailsTests {
    private let start = Date(timeIntervalSinceReferenceDate: 0)

    @Test func detailsOnlyWhenRequested() async {
        let sampler = Sampler(reader: NoCPUReader(), energyReader: nil, networkReader: CountingNetworkReader(),
                              primaryInterface: FixedPrimary(primaryInterface: "en0"), networkConfiguration: FakeConfiguration(), coreKinds: [])
        #expect(await sampler.sample(detail: []).networkDetails.value == nil)
        let details = await sampler.sample(detail: .network).networkDetails.value
        #expect(details?.router == "192.0.2.1")
        #expect(details?.dnsServers == ["100.100.100.100"])
        #expect(details?.interfaces.map(\.name) == ["en0", "utun4"])
        #expect(details?.wifi == .unavailable(reason: "Wi-Fi isn't connected to a network"))
    }

    @Test func otherInterfacesGetTheirOwnRates() async {
        let sampler = Sampler(reader: NoCPUReader(), energyReader: nil, networkReader: CountingNetworkReader(),
                              primaryInterface: FixedPrimary(primaryInterface: "en0"), networkConfiguration: FakeConfiguration(), coreKinds: [])
        _ = await sampler.sample(at: start, detail: .network)
        let details = await sampler.sample(at: start.addingTimeInterval(2), detail: .network).networkDetails.value
        let vpn = details?.interfaces.first { $0.name == "utun4" }
        // The counting reader advances 2,000 bytes per read; en0 and utun4 alternate, so each sees 4,000 per 2 s.
        #expect(vpn?.throughput.value?.downloadBytesPerSecond == 2_000)
        #expect(details?.interfaces.first?.throughput.value?.interface == "en0")
    }

    @Test func descriptionsAreReadAgainOnlyForNewInterfaces() async {
        let configuration = FakeConfiguration()
        let sampler = Sampler(reader: NoCPUReader(), energyReader: nil, networkReader: CountingNetworkReader(),
                              primaryInterface: FixedPrimary(primaryInterface: "en0"), networkConfiguration: configuration, coreKinds: [])
        _ = await sampler.sample(detail: .network)
        _ = await sampler.sample(detail: .network)
        #expect(configuration.descriptionReads == 1)
        configuration.addressList.append(Fixture.address("en5", .ipv4, "192.0.2.31"))
        _ = await sampler.sample(detail: .network)
        #expect(configuration.descriptionReads == 2)
    }
}

/// Live checks on this Mac.
struct DarwinNetworkConfigurationReaderTests {
    @Test func primaryInterfaceHasTheAddressIpconfigReports() throws {
        guard let primary = PrimaryInterfaceMonitor().primaryInterface else { return }
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/ipconfig")
        process.arguments = ["getifaddr", primary]
        process.standardOutput = pipe
        try process.run()
        let expected = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        process.waitUntilExit()
        guard !expected.isEmpty else { return }  // IPv6-only network

        let reader = DarwinNetworkConfigurationReader()
        let list = InterfaceList.build(addresses: reader.addresses(), descriptions: reader.descriptions(), primary: primary)
        #expect(list.first?.name == primary)
        #expect(list.first?.ipv4.contains(expected) == true)
        #expect(reader.routerAndDNS().dnsServers.isEmpty == false)
    }

    @Test func wifiValuesAreInPlausibleUnits() throws {
        guard case .value(let wifi)? = DarwinNetworkConfigurationReader().wifi() else { return }
        #expect((-100 ... -1).contains(wifi.signal))
        #expect(wifi.noise < wifi.signal)
        #expect(wifi.transmitRateMbps > 0 && wifi.transmitRateMbps < 50_000)
        #expect(wifi.channel > 0 && wifi.channel < 234)
        #expect(wifi.band != nil && wifi.standard != nil)
    }
}
