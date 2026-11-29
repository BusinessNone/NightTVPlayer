/// One night of playback: chooses the show, then hands out episodes one at a time,
/// moving to another starred show when the current one runs out.
public actor NightSession<RNG: RandomNumberGenerator & Sendable> {
    public typealias EpisodeLoader = @Sendable (String) async throws -> [PlexEpisode]

    public struct Pick: Sendable, Equatable {
        public let showKey: String
        public let episode: PlexEpisode
    }

    private let starred: [String]
    private let lastNightShow: String?
    private let loadEpisodes: EpisodeLoader
    private var rng: RNG
    private var cache: [String: [PlexEpisode]] = [:]
    public private(set) var state = SessionState()

    public init(starred: [String], lastNightShow: String?, rng: RNG, loadEpisodes: @escaping EpisodeLoader) {
        self.starred = starred
        self.lastNightShow = lastNightShow
        self.rng = rng
        self.loadEpisodes = loadEpisodes
    }

    /// Starts the night. Pass a show for the poster flow, or nil for "Surprise me".
    public func start(show: String? = nil) async throws -> Pick? {
        if let show { state.setShow(show) }
        return try await next()
    }

    /// The next episode, or nil when every starred show is exhausted for this session.
    /// The returned episode is recorded as played immediately, so a failed load is never retried.
    public func next() async throws -> Pick? {
        while true {
            let show: String
            if let current = state.currentShow {
                show = current
            } else if let chosen = EpisodePicker.pickShow(starred: starred, lastNightShow: lastNightShow,
                                                           excluding: state.exhaustedShows, using: &rng) {
                state.setShow(chosen)
                show = chosen
            } else {
                return nil
            }

            let episodes = try await episodes(for: show)
            if let episode = EpisodePicker.pickEpisode(from: episodes, playedThisSession: state.played, using: &rng) {
                state.recordPicked(episode.ratingKey)
                return Pick(showKey: show, episode: episode)
            }
            state.markExhausted(show)
        }
    }

    public func recordSuccess() { state.recordSuccess() }

    /// Returns true when playback should stop with an error screen (FR-19).
    public func recordFailure() -> Bool { state.recordFailure() }

    private func episodes(for show: String) async throws -> [PlexEpisode] {
        if let cached = cache[show] { return cached }
        let loaded = try await loadEpisodes(show)
        cache[show] = loaded
        return loaded
    }
}

extension NightSession where RNG == SystemRandomNumberGenerator {
    public init(starred: [String], lastNightShow: String?, loadEpisodes: @escaping EpisodeLoader) {
        self.init(starred: starred, lastNightShow: lastNightShow, rng: SystemRandomNumberGenerator(),
                  loadEpisodes: loadEpisodes)
    }
}
