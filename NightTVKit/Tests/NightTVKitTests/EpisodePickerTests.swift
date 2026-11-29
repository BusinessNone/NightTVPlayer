import Foundation
import Testing
@testable import NightTVKit

@Suite("EpisodePicker")
struct EpisodePickerTests {
    // MARK: pickShow (FR-10)

    @Test func noStarredShowsReturnsNil() {
        var rng = SeededGenerator(seed: 1)
        #expect(EpisodePicker.pickShow(starred: [], lastNightShow: nil, using: &rng) == nil)
    }

    @Test func singleStarredShowIgnoresLastNightRule() {
        var rng = SeededGenerator(seed: 1)
        #expect(EpisodePicker.pickShow(starred: ["A"], lastNightShow: "A", using: &rng) == "A")
    }

    @Test func lastNightShowIsExcludedWhenTwoOrMoreStarred() {
        for seed in 0..<200 as Range<UInt64> {
            var rng = SeededGenerator(seed: seed)
            let pick = EpisodePicker.pickShow(starred: ["A", "B", "C"], lastNightShow: "B", using: &rng)
            #expect(pick != nil && pick != "B")
        }
    }

    @Test func showChoiceIsRoughlyUniform() {
        var rng = SeededGenerator(seed: 42)
        var counts: [String: Int] = [:]
        for _ in 0..<3000 {
            counts[EpisodePicker.pickShow(starred: ["A", "B", "C"], lastNightShow: nil, using: &rng)!, default: 0] += 1
        }
        for show in ["A", "B", "C"] {
            #expect((800...1200).contains(counts[show] ?? 0), "\(show): \(counts[show] ?? 0)")
        }
    }

    @Test func exhaustedShowsAreSkipped() {
        var rng = SeededGenerator(seed: 3)
        let pick = EpisodePicker.pickShow(starred: ["A", "B"], lastNightShow: nil, excluding: ["A"], using: &rng)
        #expect(pick == "B")
    }

    @Test func lastNightShowAllowedWhenItIsTheOnlyOneLeft() {
        var rng = SeededGenerator(seed: 3)
        let pick = EpisodePicker.pickShow(starred: ["A", "B"], lastNightShow: "A", excluding: ["B"], using: &rng)
        #expect(pick == "A")
    }

    @Test func duplicateStarredKeysDoNotSkewChoice() {
        var rng = SeededGenerator(seed: 9)
        var counts: [String: Int] = [:]
        for _ in 0..<2000 {
            counts[EpisodePicker.pickShow(starred: ["A", "A", "A", "B"], lastNightShow: nil, using: &rng)!, default: 0] += 1
        }
        #expect((800...1200).contains(counts["B"] ?? 0))
    }

    // MARK: pickEpisode (FR-11 to FR-13)

    @Test func emptyShowReturnsNil() {
        var rng = SeededGenerator(seed: 1)
        #expect(EpisodePicker.pickEpisode(from: [], playedThisSession: [], using: &rng) == nil)
    }

    @Test func unwatchedEpisodesComeFirst() {
        let episodes = [episode("w1", viewCount: 1), episode("u1"), episode("w2", viewCount: 3), episode("u2")]
        for seed in 0..<100 as Range<UInt64> {
            var rng = SeededGenerator(seed: seed)
            let pick = EpisodePicker.pickEpisode(from: episodes, playedThisSession: [], using: &rng)
            #expect(pick?.isUnwatched == true)
        }
    }

    @Test func specialsAreNeverPicked() {
        let episodes = [episode("s0", season: 0), episode("s0b", season: 0, viewCount: 1), episode("e1", viewCount: 5)]
        for seed in 0..<100 as Range<UInt64> {
            var rng = SeededGenerator(seed: seed)
            #expect(EpisodePicker.pickEpisode(from: episodes, playedThisSession: [], using: &rng)?.ratingKey == "e1")
        }
    }

    @Test func allWatchedFallsBackToWatchedEpisodes() {
        let episodes = (1...5).map { episode("w\($0)", number: $0, viewCount: 1) }
        var rng = SeededGenerator(seed: 7)
        let pick = EpisodePicker.pickEpisode(from: episodes, playedThisSession: ["w1", "w2"], using: &rng)
        #expect(pick != nil)
        #expect(!["w1", "w2"].contains(pick!.ratingKey))
    }

    @Test func noRepeatsUntilShowIsExhausted() {
        let episodes = (1...30).map { episode("e\($0)", number: $0, viewCount: $0 % 3 == 0 ? 1 : 0) }
        var rng = SeededGenerator(seed: 11)
        var played = Set<String>()
        var order: [PlexEpisode] = []
        while let next = EpisodePicker.pickEpisode(from: episodes, playedThisSession: played, using: &rng) {
            #expect(!played.contains(next.ratingKey))
            played.insert(next.ratingKey)
            order.append(next)
        }
        #expect(order.count == 30)
        // All 20 unwatched play before any of the 10 watched.
        #expect((order.prefix(20).allSatisfy { $0.isUnwatched }) == true)
        #expect((order.suffix(10).allSatisfy { !$0.isUnwatched }) == true)
    }

    @Test func pickIsDeterministicForASeed() {
        let episodes = (1...50).map { episode("e\($0)", number: $0) }
        var a = SeededGenerator(seed: 99), b = SeededGenerator(seed: 99)
        #expect(EpisodePicker.pickEpisode(from: episodes, playedThisSession: [], using: &a)
            == EpisodePicker.pickEpisode(from: episodes, playedThisSession: [], using: &b))
    }
}

@Suite("SessionState")
struct SessionStateTests {
    @Test func stopsAfterThreeConsecutiveFailures() {
        var state = SessionState()
        let first = state.recordFailure(), second = state.recordFailure(), third = state.recordFailure()
        #expect(!first && !second && third)
    }

    @Test func successResetsFailureCount() {
        var state = SessionState()
        state.recordFailure()
        state.recordFailure()
        state.recordSuccess()
        let stop = state.recordFailure()
        #expect(!stop)
        #expect(state.consecutiveFailures == 1)
    }

    @Test func historyKeepsOrderWithoutDuplicates() {
        var state = SessionState()
        state.recordPicked("a")
        state.recordPicked("b")
        state.recordPicked("a")
        #expect(state.history == ["a", "b"])
    }
}

@Suite("NightSession")
struct NightSessionTests {
    static let library: [String: [PlexEpisode]] = [
        "A": [episode("a1"), episode("a2"), episode("a0", season: 0)],
        "B": [episode("b1"), episode("b2", viewCount: 1), episode("b3")],
        "C": [],
    ]

    static func loader(_ calls: LoadCounter? = nil) -> NightSession<SeededGenerator>.EpisodeLoader {
        { show in
            calls?.increment(show)
            return library[show] ?? []
        }
    }

    @Test func surpriseMeStaysOnOneShowUntilItRunsOut() async throws {
        let session = NightSession(starred: ["A", "B"], lastNightShow: nil, rng: SeededGenerator(seed: 5),
                                   loadEpisodes: Self.loader())
        let first = try #require(try await session.start())
        let second = try #require(try await session.next())
        #expect(first.showKey == second.showKey)
        #expect(first.episode != second.episode)
    }

    @Test func playsEverythingOnceThenStops() async throws {
        let session = NightSession(starred: ["A", "B", "C"], lastNightShow: "A", rng: SeededGenerator(seed: 8),
                                   loadEpisodes: Self.loader())
        var picks: [NightSession<SeededGenerator>.Pick] = []
        var next = try await session.start()
        while let pick = next {
            picks.append(pick)
            next = try await session.next()
        }
        // A has 2 playable (special excluded), B has 3, C has none.
        #expect(picks.count == 5)
        #expect(Set(picks.map(\.episode.ratingKey)).count == 5)
        #expect((!picks.contains { $0.episode.ratingKey == "a0" }) == true)
        // Last night's show (A) is not chosen first.
        #expect(picks.first?.showKey != "A")
        // Within B, unwatched episodes come before the watched one.
        let bOrder = picks.filter { $0.showKey == "B" }.map(\.episode.ratingKey)
        #expect(bOrder.last == "b2")
    }

    @Test func posterFlowStartsWithChosenShow() async throws {
        let session = NightSession(starred: ["A", "B"], lastNightShow: nil, rng: SeededGenerator(seed: 1),
                                   loadEpisodes: Self.loader())
        #expect(try await session.start(show: "B")?.showKey == "B")
    }

    @Test func emptyShowFallsThroughToAnother() async throws {
        let session = NightSession(starred: ["C", "A"], lastNightShow: nil, rng: SeededGenerator(seed: 1),
                                   loadEpisodes: Self.loader())
        #expect(try await session.start(show: "C")?.showKey == "A")
    }

    @Test func noStarredShowsReturnsNil() async throws {
        let session = NightSession(starred: [], lastNightShow: nil, rng: SeededGenerator(seed: 1),
                                   loadEpisodes: Self.loader())
        #expect(try await session.start() == nil)
    }

    @Test func episodesAreLoadedOncePerShow() async throws {
        let counter = LoadCounter()
        let session = NightSession(starred: ["B"], lastNightShow: nil, rng: SeededGenerator(seed: 1),
                                   loadEpisodes: Self.loader(counter))
        _ = try await session.start()
        _ = try await session.next()
        _ = try await session.next()
        #expect(counter.count("B") == 1)
    }

    @Test func loaderErrorsPropagate() async {
        struct Boom: Error {}
        let session = NightSession(starred: ["A"], lastNightShow: nil, rng: SeededGenerator(seed: 1),
                                   loadEpisodes: { _ in throw Boom() })
        await #expect(throws: Boom.self) { try await session.start() }
    }
}

final class LoadCounter: @unchecked Sendable {
    private var counts: [String: Int] = [:]
    private let lock = NSLock()
    func increment(_ key: String) { lock.withLock { counts[key, default: 0] += 1 } }
    func count(_ key: String) -> Int { lock.withLock { counts[key] ?? 0 } }
}
