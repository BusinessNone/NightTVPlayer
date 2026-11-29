import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Identity sent with every Plex request as `X-Plex-*` headers (and as query
/// parameters on stream URLs, where headers cannot be attached).
public struct PlexClientInfo: Sendable, Equatable {
    public var clientIdentifier: String
    public var product: String
    public var version: String
    public var platform: String
    public var deviceName: String

    public init(clientIdentifier: String, product: String = "Night TV", version: String = "1.0",
                platform: String = "tvOS", deviceName: String = "Apple TV") {
        self.clientIdentifier = clientIdentifier
        self.product = product
        self.version = version
        self.platform = platform
        self.deviceName = deviceName
    }

    func parameters(token: String?) -> [(String, String)] {
        var p = [
            ("X-Plex-Client-Identifier", clientIdentifier),
            ("X-Plex-Product", product),
            ("X-Plex-Version", version),
            ("X-Plex-Platform", platform),
            ("X-Plex-Device-Name", deviceName),
        ]
        if let token { p.append(("X-Plex-Token", token)) }
        return p
    }
}

public enum PlexError: Error, Sendable, Equatable {
    /// 401: the token was revoked or the user was removed. Return to user selection.
    case unauthorized
    case http(status: Int)
    case invalidResponse
    case decoding(String)
    case pinTimedOut
    case noServerFound
    case userSwitchRequiresPIN
    case wrongPIN
    case insecureServerURL
}

/// Sends a request and returns the body. Injectable so the client can be tested without a network.
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionTransport: HTTPTransport {
    private let session: URLSession

    /// Ephemeral (no disk cache of token-bearing responses) and never follows a redirect to another host.
    public static func makeSession() -> URLSession {
        URLSession(configuration: .ephemeral, delegate: SameHostRedirects(), delegateQueue: nil)
    }

    public init(session: URLSession = URLSessionTransport.makeSession()) {
        self.session = session
    }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw PlexError.invalidResponse }
        return (data, http)
    }
}

private final class SameHostRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        let same = request.url?.host == task.originalRequest?.url?.host
        completionHandler(same ? request : nil)
    }
}

/// Thin URLSession wrapper: adds the Plex client headers, asks for JSON, maps errors, decodes.
public struct PlexClient: Sendable {
    public let info: PlexClientInfo
    private let transport: any HTTPTransport

    public init(info: PlexClientInfo, transport: any HTTPTransport = URLSessionTransport()) {
        self.info = info
        self.transport = transport
    }

    public func makeRequest(_ url: URL, method: String = "GET", token: String?,
                            timeout: TimeInterval = 15) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        for (name, value) in info.parameters(token: token) {
            request.setValue(value, forHTTPHeaderField: name)
        }
        return request
    }

    /// Sends the request and returns the raw body, throwing on non-2xx status.
    @discardableResult
    public func send(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await transport.send(request)
        switch response.statusCode {
        case 200..<300: return data
        case 401: throw PlexError.unauthorized
        default: throw PlexError.http(status: response.statusCode)
        }
    }

    public func get<T: Decodable>(_ type: T.Type, from url: URL, method: String = "GET",
                                  token: String?, timeout: TimeInterval = 15) async throws -> T {
        let data = try await send(makeRequest(url, method: method, token: token, timeout: timeout))
        return try Self.decode(type, from: data)
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw PlexError.decoding(String(describing: error))
        }
    }
}

// MARK: - URL building

enum PlexURL {
    /// Only unreserved characters pass through. Plex query values (paths, the client
    /// profile) contain `&`, `=`, `+` and `/`, which must be escaped to survive as one value.
    private static let unreserved: CharacterSet = {
        var set = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        set.insert(charactersIn: "-._~")
        return set
    }()

    static func encode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? value
    }

    /// Encodes one path segment so values from the server cannot add `/`, `..`, `?` or `#`.
    static func segment(_ value: String) -> String { encode(value) }

    /// https is always allowed; plain http only to loopback, `.local` and private-range hosts.
    static func isAllowedServerURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased() else { return false }
        if scheme == "https" { return true }
        guard scheme == "http" else { return false }
        if host == "localhost" || host.hasSuffix(".local") { return true }
        let parts = host.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4, parts.allSatisfy({ (0...255).contains($0) }) else { return false }
        switch (parts[0], parts[1]) {
        case (10, _), (127, _), (192, 168), (169, 254): return true
        case (172, 16...31): return true
        default: return false
        }
    }

    /// Joins `base` and `path` and appends strictly encoded query parameters.
    static func make(_ base: URL, path: String, query: [(String, String)] = []) -> URL {
        var string = base.absoluteString
        while string.hasSuffix("/") { string.removeLast() }
        string += path.hasPrefix("/") ? path : "/" + path
        if !query.isEmpty {
            string += "?" + query.map { "\(encode($0.0))=\(encode($0.1))" }.joined(separator: "&")
        }
        // Components are percent-encoded by callers; fall back to the base rather than crash.
        return URL(string: string) ?? base
    }
}
