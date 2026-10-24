import Darwin
import Foundation

/// Looks up the public IPv4 and IPv6 addresses from icanhazip's single-stack hosts, on demand only.
///
/// A result is reused for 10 minutes while the primary interface stays the same. If either family failed (often
/// IPv6 on an IPv4-only network) both are looked up again after a minute: two tiny requests while the page is open. Callers ask only while the Network page is on screen, so nothing is fetched while it's closed.
public actor PublicAddressFetcher {
    static let ipv4URL = URL(string: "https://ipv4.icanhazip.com")
    static let ipv6URL = URL(string: "https://ipv6.icanhazip.com")
    static let successLifetime: TimeInterval = 600
    static let failureLifetime: TimeInterval = 60

    private struct Entry {
        var addresses: PublicAddresses
        var interface: String
        var date: Date
    }

    private let transport: any PublicAddressTransport
    private var cached: Entry?
    private var inFlight: (interface: String, task: Task<PublicAddresses, Never>)?

    public init(transport: any PublicAddressTransport) {
        self.transport = transport
    }

    /// `primaryInterface` is `nil` while offline. Concurrent callers share one lookup.
    public func addresses(primaryInterface: String?, now: Date = .now) async -> PublicAddresses {
        guard let primaryInterface else {
            return PublicAddresses(ipv4: .unavailable(reason: "Offline"), ipv6: .unavailable(reason: "Offline"))
        }
        if let cached, cached.interface == primaryInterface, now.timeIntervalSince(cached.date) < lifetime(of: cached.addresses) {
            return cached.addresses
        }
        if let inFlight, inFlight.interface == primaryInterface {
            return await inFlight.task.value
        }
        let task = Task { [transport] in
            async let ipv4 = Self.lookup(Self.ipv4URL, family: AF_INET, transport: transport)
            async let ipv6 = Self.lookup(Self.ipv6URL, family: AF_INET6, transport: transport)
            return PublicAddresses(ipv4: await ipv4, ipv6: await ipv6)
        }
        inFlight = (primaryInterface, task)
        let addresses = await task.value
        if inFlight?.interface == primaryInterface {
            inFlight = nil
        }
        cached = Entry(addresses: addresses, interface: primaryInterface, date: now)
        return addresses
    }

    private func lifetime(of addresses: PublicAddresses) -> TimeInterval {
        addresses.ipv4.value != nil && addresses.ipv6.value != nil ? Self.successLifetime : Self.failureLifetime
    }

    private static func lookup(_ url: URL?, family: Int32, transport: any PublicAddressTransport) async -> Reading<String> {
        guard let url else { return .unavailable(reason: "Invalid lookup address") }
        let host = url.host() ?? "the lookup service"
        do {
            let text = try await transport.text(from: url).trimmingCharacters(in: .whitespacesAndNewlines)
            guard isAddress(text, family: family) else {
                return .unavailable(reason: "\(host) returned something that isn't an address")
            }
            return .value(text)
        } catch let error as URLError {
            return .unavailable(reason: reason(for: error, family: family, host: host))
        } catch {
            return .unavailable(reason: "\(host): \(error.localizedDescription)")
        }
    }

    static func reason(for error: URLError, family: Int32, host: String) -> String {
        switch error.code {
        case .notConnectedToInternet: return "Offline"
        // The single-stack host has no record for the missing family, so lookup or connection fails.
        case .cannotFindHost, .cannotConnectToHost, .networkConnectionLost, .dnsLookupFailed:
            return family == AF_INET6 ? "No IPv6 connection to the internet" : "Couldn't reach \(host)"
        case .timedOut: return "\(host) didn't answer in time"
        default: return "\(host): \(error.localizedDescription)"
        }
    }

    static func isAddress(_ text: String, family: Int32) -> Bool {
        var buffer = [UInt8](repeating: 0, count: 16)
        return text.withCString { inet_pton(family, $0, &buffer) } == 1
    }
}
