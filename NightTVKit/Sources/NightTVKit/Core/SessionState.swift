/// What has happened since the app opened tonight. Nothing here is persisted except
/// the show choice, which the app saves as last night's show.
public struct SessionState: Sendable, Equatable {
    /// Episodes played or attempted this session (failed loads count, per FR-19).
    public private(set) var played: Set<String> = []
    /// Play order, most recent last.
    public private(set) var history: [String] = []
    /// Shows with nothing left to play this session.
    public private(set) var exhaustedShows: Set<String> = []
    public private(set) var currentShow: String?
    public private(set) var consecutiveFailures = 0

    /// Stop with an error screen after this many failures in a row (FR-19).
    public static let maxConsecutiveFailures = 3

    public init() {}

    public var shouldStopForFailures: Bool { consecutiveFailures >= Self.maxConsecutiveFailures }

    public mutating func setShow(_ key: String) { currentShow = key }

    public mutating func markExhausted(_ key: String) {
        exhaustedShows.insert(key)
        if currentShow == key { currentShow = nil }
    }

    public mutating func recordPicked(_ episodeKey: String) {
        if played.insert(episodeKey).inserted { history.append(episodeKey) }
    }

    /// Call when an episode starts playing successfully.
    public mutating func recordSuccess() { consecutiveFailures = 0 }

    /// Call when an episode fails to load. Returns true when playback should stop.
    @discardableResult
    public mutating func recordFailure() -> Bool {
        consecutiveFailures += 1
        return shouldStopForFailures
    }
}
