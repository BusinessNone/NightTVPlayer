import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Plex Media Server calls, always made with the Night TV user's server access token (FR-3).
public struct PlexLibrary: Sendable {
    public let client: PlexClient
    public let server: PlexServer

    public init(client: PlexClient, server: PlexServer) {
        self.client = client
        self.server = server
    }

    private func url(_ path: String, _ query: [(String, String)] = []) -> URL {
        PlexURL.make(server.baseURL, path: path, query: query)
    }

    private func items<T: Decodable>(_ type: T.Type, _ path: String, _ query: [(String, String)] = []) async throws -> [T] {
        try await client.get(MediaContainerResponse<T>.self, from: url(path, query), token: server.accessToken).items
    }

    // MARK: Library

    public func tvSections() async throws -> [PlexLibrarySection] {
        try await items(PlexLibrarySection.self, "/library/sections").filter(\.isTVLibrary)
    }

    public func shows(inSection key: String) async throws -> [PlexShow] {
        try await items(PlexShow.self, "/library/sections/\(PlexURL.segment(key))/all", [("type", "2")])
    }

    /// Every show in every TV library, alphabetical (FR-7).
    public func allShows() async throws -> [PlexShow] {
        var result: [PlexShow] = []
        for section in try await tvSections() {
            result += try await shows(inSection: section.key)
        }
        return result.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    public func episodes(ofShow showKey: String) async throws -> [PlexEpisode] {
        try await items(PlexEpisode.self, "/library/metadata/\(PlexURL.segment(showKey))/allLeaves")
    }

    /// The episode with its intro and credits markers.
    public func episodeWithMarkers(_ key: String) async throws -> PlexEpisode? {
        try await items(PlexEpisode.self, "/library/metadata/\(PlexURL.segment(key))", [("includeMarkers", "1")]).first
    }

    // MARK: Playback reporting

    public enum PlaybackState: String, Sendable {
        case playing, paused, stopped
    }

    /// Progress report (FR-18). Times are milliseconds.
    public func reportTimeline(ratingKey: String, state: PlaybackState, timeMs: Int, durationMs: Int) async throws {
        let u = url("/:/timeline", [
            ("ratingKey", ratingKey),
            ("key", "/library/metadata/\(ratingKey)"),
            ("identifier", "com.plexapp.plugins.library"),
            ("state", state.rawValue),
            ("time", String(timeMs)),
            ("duration", String(durationMs)),
        ])
        try await client.send(client.makeRequest(u, token: server.accessToken))
    }

    /// Marks the episode watched for the Night TV user (FR-18).
    public func scrobble(ratingKey: String) async throws {
        let u = url("/:/scrobble", [("identifier", "com.plexapp.plugins.library"), ("key", ratingKey)])
        try await client.send(client.makeRequest(u, token: server.accessToken))
    }

    public func stopTranscode(session: String) async throws {
        let u = url("/video/:/transcode/universal/stop", [("session", session)])
        try await client.send(client.makeRequest(u, token: server.accessToken))
    }

    // MARK: URLs handed to AVPlayer and image loading

    /// Declares what tvOS decodes natively so Plex copies streams instead of transcoding.
    /// Needs tuning against real files (see README, Stream URL).
    public static let tvOSClientProfile =
        "add-transcode-target(type=videoProfile&context=streaming&protocol=hls&container=mpegts"
        + "&videoCodec=h264,hevc&audioCodec=aac,ac3,eac3)"

    /// HLS direct-stream URL (remux MKV to HLS, copy video). Use a new `session` per episode.
    public func streamURL(ratingKey: String, session: String, maxVideoBitrate: Int = 20000) -> URL {
        url("/video/:/transcode/universal/start.m3u8", [
            ("path", "/library/metadata/\(ratingKey)"),
            ("mediaIndex", "0"),
            ("partIndex", "0"),
            ("protocol", "hls"),
            ("offset", "0"),
            ("fastSeek", "1"),
            ("copyts", "1"),
            ("directPlay", "0"),
            ("directStream", "1"),
            ("directStreamAudio", "1"),
            ("videoResolution", "1920x1080"),
            ("maxVideoBitrate", String(maxVideoBitrate)),
            ("session", session),
            ("X-Plex-Session-Identifier", session),
            ("X-Plex-Client-Profile-Extra", Self.tvOSClientProfile),
        ] + client.info.parameters(token: server.accessToken))
    }

    /// Poster at 300x450 (cache in memory on the app side).
    public func posterURL(thumb: String, width: Int = 300, height: Int = 450) -> URL {
        url("/photo/:/transcode", [
            ("url", thumb),
            ("width", String(width)),
            ("height", String(height)),
            ("minSize", "1"),
            ("upscale", "1"),
            ("X-Plex-Token", server.accessToken),
        ])
    }
}
