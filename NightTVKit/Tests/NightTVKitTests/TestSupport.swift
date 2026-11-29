import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import NightTVKit

/// Deterministic generator (SplitMix64) so random picks are reproducible.
struct SeededGenerator: RandomNumberGenerator, Sendable {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

enum Fixture {
    static func data(_ name: String) throws -> Data {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures") else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: name])
        }
        return try Data(contentsOf: url)
    }
}

/// Answers requests from a closure and records every request it saw.
final class MockTransport: HTTPTransport, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) throws -> (Int, Data)
    private let handler: Handler
    private let lock = NSLock()
    private var _requests: [URLRequest] = []

    var requests: [URLRequest] { lock.withLock { _requests } }

    init(_ handler: @escaping Handler) { self.handler = handler }

    /// Serves fixtures keyed by URL path.
    convenience init(routes: [String: String]) {
        self.init { request in
            let path = request.url?.path ?? ""
            guard let name = routes[path] else { return (404, Data()) }
            return (200, try Fixture.data(name))
        }
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        lock.withLock { _requests.append(request) }
        let (status, data) = try handler(request)
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (data, response)
    }
}

extension URL {
    /// Decoded query parameters (last value wins).
    var queryParameters: [String: String] {
        let items = URLComponents(url: self, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { $1 })
    }
}

func episode(_ key: String, season: Int = 1, number: Int = 1, viewCount: Int = 0) -> PlexEpisode {
    PlexEpisode(ratingKey: key, title: "Ep \(key)", seasonNumber: season, episodeNumber: number, viewCount: viewCount)
}

let testInfo = PlexClientInfo(clientIdentifier: "test-client-id", version: "1.0", deviceName: "Bedroom")
