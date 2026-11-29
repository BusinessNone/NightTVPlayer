/// Pure selection rules (FR-10 to FR-13). No I/O; randomness is injected so every
/// rule is unit tested with a seeded generator.
public enum EpisodePicker {
    /// FR-10: a starred show, uniformly at random, skipping `excluded` shows (exhausted
    /// this session). Last night's show is skipped when two or more candidates remain.
    public static func pickShow<G: RandomNumberGenerator>(
        starred: [String],
        lastNightShow: String?,
        excluding excluded: Set<String> = [],
        using rng: inout G
    ) -> String? {
        var candidates = unique(starred).filter { !excluded.contains($0) }
        if candidates.count >= 2, let last = lastNightShow {
            candidates.removeAll { $0 == last }
        }
        return candidates.randomElement(using: &rng)
    }

    /// FR-11 to FR-13: a random unwatched episode (viewCount 0, specials excluded); when
    /// none are left, a random watched one. Episodes already played this session are never
    /// returned, which also satisfies FR-12's "not one of the last 20". Returns nil when the
    /// show has nothing left to play this session.
    public static func pickEpisode<G: RandomNumberGenerator>(
        from episodes: [PlexEpisode],
        playedThisSession played: Set<String>,
        using rng: inout G
    ) -> PlexEpisode? {
        let eligible = episodes.filter { !$0.isSpecial && !played.contains($0.ratingKey) }
        let unwatched = eligible.filter(\.isUnwatched)
        return (unwatched.isEmpty ? eligible : unwatched).randomElement(using: &rng)
    }

    private static func unique(_ keys: [String]) -> [String] {
        var seen = Set<String>()
        return keys.filter { seen.insert($0).inserted }
    }
}
