import Darwin
import Foundation
import Testing
@testable import MacPulseCore

private actor FakeTransport: PublicAddressTransport {
    var responses: [String: Result<String, URLError>]
    private(set) var requests: [String] = []

    init(_ responses: [String: Result<String, URLError>]) {
        self.responses = responses
    }

    func set(_ host: String, _ response: Result<String, URLError>) {
        responses[host] = response
    }

    func text(from url: URL) async throws -> String {
        let host = url.host() ?? ""
        requests.append(host)
        guard let response = responses[host] else { throw URLError(.cannotFindHost) }
        return try response.get()
    }
}

struct PublicAddressFetcherTests {
    private let start = Date(timeIntervalSinceReferenceDate: 0)
    private let v4 = "ipv4.icanhazip.com"
    private let v6 = "ipv6.icanhazip.com"

    @Test func fetchesBothFamiliesAndTrimsTheNewline() async {
        let transport = FakeTransport([v4: .success("203.0.113.47\n"), v6: .success("2001:db8:4f2a:1100::5e\n")])
        let addresses = await PublicAddressFetcher(transport: transport).addresses(primaryInterface: "en0", now: start)
        #expect(addresses == PublicAddresses(ipv4: .value("203.0.113.47"), ipv6: .value("2001:db8:4f2a:1100::5e")))
    }

    @Test func cachesForTenMinutesOnTheSameInterface() async {
        let transport = FakeTransport([v4: .success("203.0.113.47"), v6: .success("2001:db8::5e")])
        let fetcher = PublicAddressFetcher(transport: transport)
        _ = await fetcher.addresses(primaryInterface: "en0", now: start)
        _ = await fetcher.addresses(primaryInterface: "en0", now: start.addingTimeInterval(599))
        #expect(await transport.requests.count == 2)
        _ = await fetcher.addresses(primaryInterface: "en0", now: start.addingTimeInterval(601))
        #expect(await transport.requests.count == 4)
    }

    @Test func interfaceChangeLooksUpAgain() async {
        let transport = FakeTransport([v4: .success("203.0.113.47"), v6: .success("2001:db8::5e")])
        let fetcher = PublicAddressFetcher(transport: transport)
        _ = await fetcher.addresses(primaryInterface: "en0", now: start)
        await transport.set(v4, .success("198.51.100.9"))
        let after = await fetcher.addresses(primaryInterface: "en5", now: start.addingTimeInterval(5))
        #expect(after.ipv4 == .value("198.51.100.9"))
    }

    @Test func offlineMakesNoRequest() async {
        let transport = FakeTransport([:])
        let addresses = await PublicAddressFetcher(transport: transport).addresses(primaryInterface: nil, now: start)
        #expect(addresses == PublicAddresses(ipv4: .unavailable(reason: "Offline"), ipv6: .unavailable(reason: "Offline")))
        #expect(await transport.requests.isEmpty)
    }

    @Test func missingIPv6IsExplainedAndRetriedAfterAMinute() async {
        let transport = FakeTransport([v4: .success("203.0.113.47"), v6: .failure(URLError(.cannotFindHost))])
        let fetcher = PublicAddressFetcher(transport: transport)
        let first = await fetcher.addresses(primaryInterface: "en0", now: start)
        #expect(first == PublicAddresses(ipv4: .value("203.0.113.47"), ipv6: .unavailable(reason: "No IPv6 connection to the internet")))
        _ = await fetcher.addresses(primaryInterface: "en0", now: start.addingTimeInterval(59))
        #expect(await transport.requests.count == 2)
        _ = await fetcher.addresses(primaryInterface: "en0", now: start.addingTimeInterval(61))
        #expect(await transport.requests.count == 4)
    }

    @Test func requestErrorsBecomeReasons() async {
        let transport = FakeTransport([v4: .failure(URLError(.notConnectedToInternet)), v6: .failure(URLError(.timedOut))])
        let addresses = await PublicAddressFetcher(transport: transport).addresses(primaryInterface: "en0", now: start)
        #expect(addresses.ipv4 == .unavailable(reason: "Offline"))
        #expect(addresses.ipv6 == .unavailable(reason: "ipv6.icanhazip.com didn't answer in time"))
    }

    @Test func responseThatIsNotAnAddressIsRejected() async {
        // A captive portal answers with its own HTML page.
        let transport = FakeTransport([v4: .success("<html>Sign in to Wi-Fi</html>"), v6: .success("203.0.113.47")])
        let addresses = await PublicAddressFetcher(transport: transport).addresses(primaryInterface: "en0", now: start)
        #expect(addresses.ipv4 == .unavailable(reason: "ipv4.icanhazip.com returned something that isn't an address"))
        // An IPv4 address from the IPv6 host is wrong too.
        #expect(addresses.ipv6 == .unavailable(reason: "ipv6.icanhazip.com returned something that isn't an address"))
    }

    @Test func addressValidation() {
        #expect(PublicAddressFetcher.isAddress("203.0.113.47", family: AF_INET))
        #expect(!PublicAddressFetcher.isAddress("203.0.113", family: AF_INET))
        #expect(!PublicAddressFetcher.isAddress("2001:db8::1", family: AF_INET))
        #expect(PublicAddressFetcher.isAddress("2001:db8:4f2a:1100:5e:1:2:3", family: AF_INET6))
        #expect(!PublicAddressFetcher.isAddress("", family: AF_INET6))
    }
}

/// Live check: one real request, so a format change at icanhazip shows up as a failure here.
struct URLSessionAddressTransportTests {
    @Test func ipv4HostReturnsABareAddress() async throws {
        guard PrimaryInterfaceMonitor().primaryInterface != nil, let url = PublicAddressFetcher.ipv4URL else { return }
        let text: String
        do {
            text = try await URLSessionAddressTransport().text(from: url)
        } catch {
            return  // Network trouble isn't what this test is about.
        }
        #expect(PublicAddressFetcher.isAddress(text.trimmingCharacters(in: .whitespacesAndNewlines), family: AF_INET))
    }
}
