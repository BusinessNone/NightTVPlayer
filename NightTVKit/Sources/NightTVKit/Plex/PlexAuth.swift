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
            do {
                if let token = try await checkPIN(id: pinID).authToken, !token.isEmpty {
                    return token
                }
            } catch PlexError.unauthorized {
                throw PlexError.unauthorized
            } catch PlexError.decoding(let message) {
                throw PlexError.decoding(message)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // Transient network or 5xx failure: keep polling until the timeout.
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
        let url = PlexURL.make(Self.plexTV, path: "/api/v2/home/users/\(PlexURL.segment(uuid))/switch", query: query)
        do {
            return try await client.get(PlexSwitchUserResponse.self, from: url, method: "POST",
                                        token: accountToken).authToken
        } catch PlexError.unauthorized {
            throw (pin?.isEmpty ?? true) ? PlexError.userSwitchRequiresPIN : PlexError.wrongPIN
        }
    }

    // MARK: Servers

    public func resources(userToken: String) async throws -> [PlexResource] {
        let url = PlexURL.make(Self.plexTV, path: "/api/v2/resources",
                               query: [("includeHttps", "1"), ("includeRelay", "0")])
        return try await client.get([PlexResource].self, from: url, token: userToken)
    }

    /// Finds a reachable server for the Night TV user. A manual `overrideURL` (FR-6) is tried
    /// first with the server's access token; otherwise `lastWorkingURI`, then each server's
    /// connections in `ServerLocator` order. With a `serverID`, only that server is considered.
    public func findServer(userToken: String, lastWorkingURI: String?, overrideURL: URL? = nil,
                           serverID: String? = nil) async throws -> PlexServer {
        let all = try await resources(userToken: userToken)
            .filter { serverID == nil || $0.clientIdentifier == serverID }
        let client = self.client
        let probe: ServerLocator.Probe = { url, token in
            await ServerLocator.probe(client: client, baseURL: url, token: token)
        }
        if let overrideURL, let server = await ServerLocator.override(overrideURL, in: all, probe: probe) {
            return server
        }
        return try await ServerLocator.locate(in: all, lastWorkingURI: lastWorkingURI, probe: probe)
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
                              probe: @escaping Probe) async throws -> PlexServer {
        let servers = resources.filter { $0.isServer && $0.accessToken != nil }
            // Owned servers first; Night TV is expected to use the owner's home server.
            .enumerated()
            .sorted { ($0.element.owned ? 0 : 1, $0.offset) < ($1.element.owned ? 0 : 1, $1.offset) }
            .map(\.element)
        for server in servers {
            guard let token = server.accessToken else { continue }
            let urls = orderedConnections(for: server, lastWorkingURI: lastWorkingURI)
                .compactMap { URL(string: $0.uri) }
                .filter(PlexURL.isAllowedServerURL)
            // Probe concurrently, then take the first success in preference order.
            let reachable = await withTaskGroup(of: (Int, Bool).self) { group in
                for (i, url) in urls.enumerated() {
                    group.addTask { (i, await probe(url, token)) }
                }
                var ok = Set<Int>()
                for await (i, success) in group where success { ok.insert(i) }
                return ok
            }
            if let i = reachable.min() {
                return PlexServer(name: server.name, baseURL: urls[i], accessToken: token)
            }
        }
        throw PlexError.noServerFound
    }

    /// Uses a manually entered server URL with the first (owned first) server's access token,
    /// when that URL is allowed and answers.
    public static func override(_ url: URL, in resources: [PlexResource], probe: Probe) async -> PlexServer? {
        guard PlexURL.isAllowedServerURL(url) else { return nil }
        let servers = resources.filter { $0.isServer && $0.accessToken != nil }
        let ordered = servers.filter(\.owned) + servers.filter { !$0.owned }
        for server in ordered {
            guard let token = server.accessToken else { continue }
            if await probe(url, token) {
                return PlexServer(name: server.name, baseURL: url, accessToken: token)
            }
        }
        return nil
    }

    /// `GET {server}/identity` with a short timeout.
    public static func probe(client: PlexClient, baseURL: URL, token: String) async -> Bool {
        guard PlexURL.isAllowedServerURL(baseURL) else { return false }
        let request = client.makeRequest(PlexURL.make(baseURL, path: "/identity"), token: token, timeout: 4)
        return (try? await client.send(request)) != nil
    }
}
