import Foundation

/// Fetches a small text response. Faked in tests.
public protocol PublicAddressTransport: Sendable {
    func text(from url: URL) async throws -> String
}

/// HTTPS through an ephemeral session: no cookies, no cache, a short timeout.
public struct URLSessionAddressTransport: PublicAddressTransport {
    private let session: URLSession

    public init(timeout: TimeInterval = 5) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        configuration.waitsForConnectivity = false
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: configuration)
    }

    public func text(from url: URL) async throws -> String {
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return String(decoding: data.prefix(256), as: UTF8.self)
    }
}
