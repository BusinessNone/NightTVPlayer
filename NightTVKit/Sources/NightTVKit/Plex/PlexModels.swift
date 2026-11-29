import Foundation

// MARK: - plex.tv (account) models

/// A PIN from `POST https://plex.tv/api/v2/pins`. `authToken` is set once the
/// owner enters `code` at plex.tv/link.
public struct PlexPin: Decodable, Sendable, Equatable {
    public let id: Int
    public let code: String
    public let authToken: String?
    public let expiresIn: Int?

    public init(id: Int, code: String, authToken: String? = nil, expiresIn: Int? = nil) {
        self.id = id
        self.code = code
        self.authToken = authToken
        self.expiresIn = expiresIn
    }
}

/// A Plex Home user from `GET https://plex.tv/api/v2/home/users`.
public struct PlexHomeUser: Decodable, Sendable, Equatable, Identifiable {
    public let id: Int
    public let uuid: String
    public let title: String
    public let isProtected: Bool
    public let isAdmin: Bool
    public let thumb: String?

    enum CodingKeys: String, CodingKey {
        case id, uuid, title, thumb
        case isProtected = "protected"
        case isAdmin = "admin"
    }

    public init(id: Int, uuid: String, title: String, isProtected: Bool, isAdmin: Bool = false, thumb: String? = nil) {
        self.id = id
        self.uuid = uuid
        self.title = title
        self.isProtected = isProtected
        self.isAdmin = isAdmin
        self.thumb = thumb
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        uuid = try c.decode(String.self, forKey: .uuid)
        title = try c.decode(String.self, forKey: .title)
        isProtected = try c.decodeFlexibleBool(forKey: .isProtected) ?? false
        isAdmin = try c.decodeFlexibleBool(forKey: .isAdmin) ?? false
        thumb = try c.decodeIfPresent(String.self, forKey: .thumb)
    }
}

/// The home users endpoint has been seen both as `{ "users": [...] }` and as a bare array.
struct PlexHomeUsersResponse: Decodable {
    let users: [PlexHomeUser]

    init(from decoder: any Decoder) throws {
        if let array = try? [PlexHomeUser](from: decoder) {
            users = array
            return
        }
        enum Keys: String, CodingKey { case users }
        users = try decoder.container(keyedBy: Keys.self).decode([PlexHomeUser].self, forKey: .users)
    }
}

/// Response of `POST https://plex.tv/api/v2/home/users/{uuid}/switch`.
struct PlexSwitchUserResponse: Decodable {
    let authToken: String
}

/// A device from `GET https://plex.tv/api/v2/resources`. Servers have "server" in `provides`.
public struct PlexResource: Decodable, Sendable, Equatable {
    public let name: String
    public let product: String?
    public let clientIdentifier: String
    public let provides: String
    public let owned: Bool
    public let accessToken: String?
    public let connections: [PlexConnection]

    public var isServer: Bool {
        provides.split(separator: ",").contains { $0.trimmingCharacters(in: .whitespaces) == "server" }
    }

    enum CodingKeys: String, CodingKey {
        case name, product, clientIdentifier, provides, owned, accessToken, connections
    }

    public init(name: String, product: String? = "Plex Media Server", clientIdentifier: String,
                provides: String = "server", owned: Bool = true, accessToken: String?,
                connections: [PlexConnection]) {
        self.name = name
        self.product = product
        self.clientIdentifier = clientIdentifier
        self.provides = provides
        self.owned = owned
        self.accessToken = accessToken
        self.connections = connections
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        product = try c.decodeIfPresent(String.self, forKey: .product)
        clientIdentifier = try c.decode(String.self, forKey: .clientIdentifier)
        provides = try c.decodeIfPresent(String.self, forKey: .provides) ?? ""
        owned = try c.decodeFlexibleBool(forKey: .owned) ?? false
        accessToken = try c.decodeIfPresent(String.self, forKey: .accessToken)
        connections = try c.decodeIfPresent([PlexConnection].self, forKey: .connections) ?? []
    }
}

public struct PlexConnection: Decodable, Sendable, Equatable {
    public let `protocol`: String
    public let address: String
    public let port: Int
    public let uri: String
    public let local: Bool
    public let relay: Bool

    enum CodingKeys: String, CodingKey {
        case `protocol`, address, port, uri, local, relay
    }

    public init(protocol: String, address: String, port: Int, uri: String, local: Bool, relay: Bool = false) {
        self.protocol = `protocol`
        self.address = address
        self.port = port
        self.uri = uri
        self.local = local
        self.relay = relay
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        `protocol` = try c.decodeIfPresent(String.self, forKey: .protocol) ?? "http"
        address = try c.decodeIfPresent(String.self, forKey: .address) ?? ""
        port = try c.decodeIfPresent(Int.self, forKey: .port) ?? 32400
        uri = try c.decode(String.self, forKey: .uri)
        local = try c.decodeFlexibleBool(forKey: .local) ?? false
        relay = try c.decodeFlexibleBool(forKey: .relay) ?? false
    }
}

// MARK: - Plex Media Server models

/// Plex Media Server wraps every JSON response in `{ "MediaContainer": { ... } }`.
struct MediaContainerResponse<Item: Decodable>: Decodable {
    let items: [Item]

    private enum RootKeys: String, CodingKey { case mediaContainer = "MediaContainer" }
    private enum ContainerKeys: String, CodingKey {
        case metadata = "Metadata"
        case directory = "Directory"
    }

    init(from decoder: any Decoder) throws {
        let root = try decoder.container(keyedBy: RootKeys.self)
        let container = try root.nestedContainer(keyedBy: ContainerKeys.self, forKey: .mediaContainer)
        items = try container.decodeIfPresent([Item].self, forKey: .metadata)
            ?? container.decodeIfPresent([Item].self, forKey: .directory)
            ?? []
    }
}

/// A library section from `GET /library/sections`.
public struct PlexLibrarySection: Decodable, Sendable, Equatable {
    public let key: String
    public let title: String
    public let type: String

    public var isTVLibrary: Bool { type == "show" }

    public init(key: String, title: String, type: String) {
        self.key = key
        self.title = title
        self.type = type
    }
}

/// A TV show from `GET /library/sections/{id}/all?type=2`.
public struct PlexShow: Decodable, Sendable, Equatable, Identifiable {
    public let ratingKey: String
    public let title: String
    public let thumb: String?
    /// Total episode count.
    public let leafCount: Int?
    public let viewedLeafCount: Int?

    public var id: String { ratingKey }

    public init(ratingKey: String, title: String, thumb: String? = nil, leafCount: Int? = nil, viewedLeafCount: Int? = nil) {
        self.ratingKey = ratingKey
        self.title = title
        self.thumb = thumb
        self.leafCount = leafCount
        self.viewedLeafCount = viewedLeafCount
    }
}

/// An episode from `/library/metadata/{showKey}/allLeaves` or `/library/metadata/{key}?includeMarkers=1`.
public struct PlexEpisode: Decodable, Sendable, Equatable, Identifiable {
    public let ratingKey: String
    public let title: String
    public let showTitle: String?
    public let showRatingKey: String?
    /// Season number. Season 0 holds specials.
    public let seasonNumber: Int?
    public let episodeNumber: Int?
    /// Plex omits `viewCount` when the episode is unwatched, so it defaults to 0.
    public let viewCount: Int
    /// Duration in milliseconds.
    public let duration: Int?
    /// Only present when fetched with `includeMarkers=1`.
    public let markers: [PlexMarker]

    public var id: String { ratingKey }
    public var isSpecial: Bool { seasonNumber == 0 }
    public var isUnwatched: Bool { viewCount == 0 }

    /// "S01E05", or "" when numbering is missing.
    public var seasonEpisodeLabel: String {
        guard let s = seasonNumber, let e = episodeNumber else { return "" }
        return String(format: "S%02dE%02d", s, e)
    }

    public var introMarker: PlexMarker? { markers.first { $0.kind == .intro } }

    /// The marker that should trigger the next episode. Plex flags the closing credits
    /// with `final`; without that flag, the latest-starting credits marker is used.
    public var creditsMarker: PlexMarker? {
        let credits = markers.filter { $0.kind == .credits }
        return credits.first { $0.isFinal } ?? credits.max { $0.startTimeOffset < $1.startTimeOffset }
    }

    enum CodingKeys: String, CodingKey {
        case ratingKey, title, viewCount, duration
        case showTitle = "grandparentTitle"
        case showRatingKey = "grandparentRatingKey"
        case seasonNumber = "parentIndex"
        case episodeNumber = "index"
        case markers = "Marker"
    }

    public init(ratingKey: String, title: String = "", showTitle: String? = nil, showRatingKey: String? = nil,
                seasonNumber: Int?, episodeNumber: Int?, viewCount: Int = 0, duration: Int? = nil,
                markers: [PlexMarker] = []) {
        self.ratingKey = ratingKey
        self.title = title
        self.showTitle = showTitle
        self.showRatingKey = showRatingKey
        self.seasonNumber = seasonNumber
        self.episodeNumber = episodeNumber
        self.viewCount = viewCount
        self.duration = duration
        self.markers = markers
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ratingKey = try c.decode(String.self, forKey: .ratingKey)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        showTitle = try c.decodeIfPresent(String.self, forKey: .showTitle)
        showRatingKey = try c.decodeIfPresent(String.self, forKey: .showRatingKey)
        seasonNumber = try c.decodeIfPresent(Int.self, forKey: .seasonNumber)
        episodeNumber = try c.decodeIfPresent(Int.self, forKey: .episodeNumber)
        viewCount = try c.decodeIfPresent(Int.self, forKey: .viewCount) ?? 0
        duration = try c.decodeIfPresent(Int.self, forKey: .duration)
        markers = try c.decodeIfPresent([PlexMarker].self, forKey: .markers) ?? []
    }
}

public struct PlexMarker: Decodable, Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        case intro, credits, other(String)
    }

    public let type: String
    /// Milliseconds from the start of the episode.
    public let startTimeOffset: Int
    public let endTimeOffset: Int
    public let isFinal: Bool

    public var kind: Kind {
        switch type {
        case "intro": .intro
        case "credits": .credits
        default: .other(type)
        }
    }

    enum CodingKeys: String, CodingKey {
        case type, startTimeOffset, endTimeOffset
        case isFinal = "final"
    }

    public init(type: String, startTimeOffset: Int, endTimeOffset: Int, isFinal: Bool = false) {
        self.type = type
        self.startTimeOffset = startTimeOffset
        self.endTimeOffset = endTimeOffset
        self.isFinal = isFinal
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = try c.decode(String.self, forKey: .type)
        startTimeOffset = try c.decode(Int.self, forKey: .startTimeOffset)
        endTimeOffset = try c.decode(Int.self, forKey: .endTimeOffset)
        isFinal = try c.decodeFlexibleBool(forKey: .isFinal) ?? false
    }
}

// MARK: - Lenient decoding

extension KeyedDecodingContainer {
    /// Plex mixes `true`, `1` and `"1"` for booleans depending on endpoint and version.
    func decodeFlexibleBool(forKey key: Key) throws -> Bool? {
        guard contains(key), try !decodeNil(forKey: key) else { return nil }
        if let b = try? decode(Bool.self, forKey: key) { return b }
        if let i = try? decode(Int.self, forKey: key) { return i != 0 }
        if let s = try? decode(String.self, forKey: key) {
            return ["1", "true", "yes"].contains(s.lowercased())
        }
        return nil
    }
}
