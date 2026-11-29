import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A reachable Plex Media Server and the Night TV user's access token for it (FR-3).
public struct PlexServer: Sendable, Equatable {
    public let name: String
    public let baseURL: URL
    public let accessToken: String

    public init(name: String, baseURL: URL, accessToken: String) {
        self.name = name
        self.baseURL = baseURL
        self.accessToken = accessToken
    }
}

/// plex.tv account calls: PIN sign-in (FR-1), Home user switch (FR-2), server discovery (FR-5).
public struct PlexAuth: Sendable {
    public static let plexTV = URL(string: "https://plex.tv")!

    public let client: PlexClient
    private let sleep: @Sendable (Duration) async throws -> Void

    public init(client: PlexClient,
                sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.client = client
        self.sleep = sleep
    }

    // MARK: PIN flow

    /// Creates a 4-character PIN (`strong=false`) for the owner to enter at plex.tv/link.
    public func createPIN() async throws -> PlexPin {
        let url = PlexURL.make(Self.plexTV, path: "/api/v2/pins", query: [("strong", "false")])
        return try await client.get(PlexPin.self, from: url, method: "POST", token: nil)
    }

    public func checkPIN(id: Int) async throws -> PlexPin {
        let url = PlexURL.make(Self.plexTV, path: "/api/v2/pins/\(id)")
        return try await client.get(PlexPin.self, from: url, token: nil)
    }

    /// Polls every `interval` until the PIN carries an account token, or throws `pinTimedOut`.
    public func waitForAccountToken(pinID: Int, interval: Duration = .seconds(2),
                                    timeout: Duration = .seconds(600)) async throws -> String {
        var waited = Duration.zero
        while waited < timeout {
            if let token = try await checkPIN(id: pinID).authToken, !token.isEmpty {
                return token
            }
            try await sleep(interval)
            waited += interval
        }
        throw PlexError.pinTimedOut
    }

    // MARK: Home users

    public func homeUsers(accountToken: String) async throws -> [PlexHomeUser] {
        let url = PlexURL.make(Self.plexTV, path: "/api/v2/home/users")
        return try await client.get(PlexHomeUsersResponse.self, from: url, token: accountToken).users
    }

    /// Switches to a Home user and returns that user's plex.tv token. The PIN is sent once
    /// and never stored.
    public func switchUser(uuid: String, pin: String?, accountToken: String) async throws -> String {
        var query: [(String, String)] = []
        if let pin, !pin.isEmpty { query.append(("pin", pin)) }
        let url = PlexURL.make(Self.plexTV, path: "/api/v2/home/users/\(uuid)/switch", query: query)
        do {
            return try await client.get(PlexSwitchUserResponse.self, from: url, method: "POST",
                                        token: accountToken).authToken
        } catch PlexError.unauthorized where pin == nil {
            throw PlexError.userSwitchRequiresPIN
        }
    }

    // MARK: Servers

    public func resources(userToken: String) async throws -> [PlexResource] {
        let url = PlexURL.make(Self.plexTV, path: "/api/v2/resources",
                               query: [("includeHttps", "1"), ("includeRelay", "0")])
        return try await client.get([PlexResource].self, from: url, token: userToken)
    }

    /// Finds a reachable server for the Night TV user. Tries `lastWorkingURI` first, then
    /// each server's connections in `ServerLocator` order.
    public func findServer(userToken: String, lastWorkingURI: String?) async throws -> PlexServer {
        let all = try await resources(userToken: userToken)
        let client = self.client
        return try await ServerLocator.locate(in: all, lastWorkingURI: lastWorkingURI) { url, token in
            await ServerLocator.probe(client: client, baseURL: url, token: token)
        }
    }
}

/// Chooses a server connection (FR-5): last working URI, then LAN, then any other non-relay.
public enum ServerLocator {
    public typealias Probe = @Sendable (URL, String) async -> Bool

    /// Connection URIs in the order they should be tried.
    public static func orderedConnections(for resource: PlexResource, lastWorkingURI: String?) -> [PlexConnection] {
        let candidates = resource.connections.filter { !$0.relay }
        func rank(_ c: PlexConnection) -> Int {
            if c.uri == lastWorkingURI { return 0 }
            return c.local ? 1 : 2
        }
        // Stable sort keeps plex.tv's order within a rank.
        return candidates.enumerated()
            .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }
            .map(\.element)
    }

    public static func locate(in resources: [PlexResource], lastWorkingURI: String?,
                              probe: Probe) async throws -> PlexServer {
        let servers = resources.filter { $0.isServer && $0.accessToken != nil }
            // Owned servers first; Night TV is expected to use the owner's home server.
            .sorted { $0.owned && !$1.owned }
        for server in servers {
            guard let token = server.accessToken else { continue }
            for connection in orderedConnections(for: server, lastWorkingURI: lastWorkingURI) {
                guard let url = URL(string: connection.uri) else { continue }
                if await probe(url, token) {
                    return PlexServer(name: server.name, baseURL: url, accessToken: token)
                }
            }
        }
        throw PlexError.noServerFound
    }

    /// `GET {server}/identity` with a short timeout.
    public static func probe(client: PlexClient, baseURL: URL, token: String) async -> Bool {
        let request = client.makeRequest(PlexURL.make(baseURL, path: "/identity"), token: token, timeout: 4)
        return (try? await client.send(request)) != nil
    }
}
