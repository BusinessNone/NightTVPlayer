import AVFoundation
import Foundation
import Observation
import NightTVKit

/// Runs one night of playback: AVPlayer, intro/credits skipping, next-episode prefetch,
/// Plex progress reporting, failure skipping, and reconnecting when the server drops.
@MainActor
@Observable
final class PlayerController {
    enum Status: Equatable {
        case loading
        case playing
        case paused
        case reconnecting
        case finished
        case failed(String)
    }

    struct NowPlaying: Equatable {
        let show: String
        let code: String
        let title: String
    }

    private(set) var status: Status = .loading
    private(set) var nowPlaying: NowPlaying?
    private(set) var showsNowPlaying = false

    @ObservationIgnored let player = AVPlayer()

    private typealias Session = NightSession<SystemRandomNumberGenerator>

    private struct Prepared {
        let pick: Session.Pick
        /// The episode with markers when they could be loaded, else the list entry.
        let episode: PlexEpisode
        let transcodeSession: String
        let item: AVPlayerItem

        var ratingKey: String { pick.episode.ratingKey }
        var durationMs: Int { episode.duration ?? pick.episode.duration ?? 0 }
        /// Where the next episode should start: the credits marker, or the end of the file.
        var switchPointMs: Int? {
            if let credits = episode.creditsMarker { return credits.startTimeOffset }
            return durationMs > 0 ? durationMs : nil
        }
    }

    @ObservationIgnored private let library: PlexLibrary
    @ObservationIgnored private let session: Session
    @ObservationIgnored private let initialShow: String?
    @ObservationIgnored private let onShowChosen: @MainActor (String) -> Void
    @ObservationIgnored private let onUnauthorized: @MainActor () -> Void

    @ObservationIgnored private var current: Prepared?
    @ObservationIgnored private var upcoming: Prepared?
    @ObservationIgnored private var prefetchTask: Task<Void, Never>?
    @ObservationIgnored private var timeObservers: [Any] = []
    @ObservationIgnored private var notificationTokens: [any NSObjectProtocol] = []
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    @ObservationIgnored private var labelTask: Task<Void, Never>?
    @ObservationIgnored private var lastReport = Date.distantPast
    @ObservationIgnored private var hasStartedCurrent = false
    @ObservationIgnored private var introSkipped = false
    @ObservationIgnored private var advancing = false
    @ObservationIgnored private var stopped = false
    @ObservationIgnored private var started = false
    @ObservationIgnored private var pendingSeekMs: Int?

    init(library: PlexLibrary, starred: [String], lastNightShow: String?, showKey: String?,
         onShowChosen: @escaping @MainActor (String) -> Void,
         onUnauthorized: @escaping @MainActor () -> Void) {
        self.library = library
        let lib = library
        session = Session(starred: starred, lastNightShow: lastNightShow) { show in
            try await lib.episodes(ofShow: show)
        }
        initialShow = showKey
        self.onShowChosen = onShowChosen
        self.onUnauthorized = onUnauthorized
        player.automaticallyWaitsToMinimizeStalling = true
        player.preventsDisplaySleepDuringVideoPlayback = true
    }

    // MARK: Public controls

    func start() {
        guard !started else { return }
        started = true
        track(Task { await self.begin() })
    }

    func togglePlayPause() {
        switch status {
        case .playing:
            player.pause()
            status = .paused
            report(.paused)
        case .paused:
            player.play()
            status = .playing
            report(.playing)
        default:
            break
        }
    }

    /// Leaves playback: tells Plex, ends the transcode, releases the player.
    func stop() {
        guard !stopped else { return }
        stopped = true
        report(.stopped)
        for task in tasks { task.cancel() }
        tasks.removeAll()
        prefetchTask?.cancel()
        labelTask?.cancel()
        if let current { endTranscode(current) }
        if let upcoming { endTranscode(upcoming) }
        removeItemObservers()
        player.pause()
        player.replaceCurrentItem(with: nil)
        current = nil
        upcoming = nil
    }

    // MARK: Episode lifecycle

    private func begin() async {
        do {
            guard let pick = try await session.start(show: initialShow) else {
                status = .finished
                return
            }
            onShowChosen(pick.showKey)
            let prepared = await prepare(pick)
            guard !stopped else { return }
            play(prepared)
        } catch PlexError.unauthorized {
            onUnauthorized()
        } catch is CancellationError {
            return
        } catch {
            status = .failed(AppModel.message(for: error))
        }
    }

    private func prepare(_ pick: Session.Pick) async -> Prepared {
        let detailed = try? await library.episodeWithMarkers(pick.episode.ratingKey)
        let transcode = UUID().uuidString
        let item = AVPlayerItem(url: library.streamURL(ratingKey: pick.episode.ratingKey, session: transcode))
        item.preferredForwardBufferDuration = 30
        return Prepared(pick: pick, episode: detailed ?? pick.episode, transcodeSession: transcode, item: item)
    }

    private func play(_ prepared: Prepared, resumeAtMs: Int? = nil) {
        removeItemObservers()
        current = prepared
        upcoming = nil
        introSkipped = false
        hasStartedCurrent = false
        advancing = false
        pendingSeekMs = resumeAtMs
        status = .loading
        player.replaceCurrentItem(with: prepared.item)
        addItemObservers(for: prepared)
        player.play()
        if resumeAtMs == nil { flashNowPlaying(prepared) }
        watchReadiness(of: prepared)
    }

    /// Polls the item until it is ready (or fails) instead of KVO, which can fire off the main thread.
    private func watchReadiness(of prepared: Prepared) {
        let id = ObjectIdentifier(prepared.item)
        track(Task { [weak self] in
            for _ in 0..<80 {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self, !self.stopped, let current = self.current,
                      ObjectIdentifier(current.item) == id else { return }
                switch current.item.status {
                case .readyToPlay:
                    self.didStart()
                    return
                case .failed:
                    self.episodeFailed()
                    return
                default:
                    continue
                }
            }
            guard let self, let current = self.current, ObjectIdentifier(current.item) == id,
                  !self.hasStartedCurrent else { return }
            self.episodeFailed()
        })
    }

    private func didStart() {
        hasStartedCurrent = true
        if let ms = pendingSeekMs {
            pendingSeekMs = nil
            player.seek(to: Self.time(ms), toleranceBefore: .zero, toleranceAfter: .positiveInfinity)
        }
        status = .playing
        let session = self.session
        Task { await session.recordSuccess() }
        report(.playing)
    }

    /// FR-19: an episode that never starts is skipped; three in a row stops with an error.
    private func episodeFailed() {
        guard let failed = current, !advancing, !stopped else { return }
        if hasStartedCurrent {
            connectionLost()
            return
        }
        advancing = true
        endTranscode(failed)
        track(Task {
            let shouldStop = await self.session.recordFailure()
            if shouldStop {
                self.fail("Couldn't play three episodes in a row.")
            } else {
                await self.performAdvance(scrobble: false)
            }
        })
    }

    private func requestAdvance(scrobble: Bool) {
        guard !advancing, !stopped, current != nil else { return }
        advancing = true
        track(Task { await self.performAdvance(scrobble: scrobble) })
    }

    private func performAdvance(scrobble: Bool) async {
        if let finished = current {
            // FR-18: watched for the Night TV user when it reaches credits or the end.
            if scrobble {
                let lib = library, key = finished.ratingKey
                Task { try? await lib.scrobble(ratingKey: key) }
            }
            report(.stopped)
            endTranscode(finished)
            removeItemObservers()
            current = nil
        }

        if upcoming == nil, let prefetch = prefetchTask {
            await prefetch.value
        }
        prefetchTask = nil

        if let next = upcoming {
            play(next)
            return
        }

        do {
            guard let pick = try await session.next() else {
                finish()
                return
            }
            let prepared = await prepare(pick)
            guard !stopped else { return }
            play(prepared)
        } catch PlexError.unauthorized {
            onUnauthorized()
        } catch is CancellationError {
            return
        } catch {
            if await session.recordFailure() {
                fail(AppModel.message(for: error))
            } else {
                try? await Task.sleep(for: .seconds(5))
                guard !stopped else { return }
                await performAdvance(scrobble: false)
            }
        }
    }

    /// FR-14: resolve the next episode and build its item 60 s before the switch point.
    private func prefetchIfNeeded() {
        guard upcoming == nil, prefetchTask == nil, !stopped else { return }
        prefetchTask = Task {
            do {
                if let pick = try await self.session.next() {
                    let prepared = await self.prepare(pick)
                    if !self.stopped { self.upcoming = prepared }
                }
            } catch {
                // Picked again at the switch point.
            }
        }
    }

    private func finish() {
        status = .finished
        player.pause()
    }

    private func fail(_ message: String) {
        status = .failed(message)
        report(.stopped)
        if let current { endTranscode(current) }
        removeItemObservers()
        player.pause()
        player.replaceCurrentItem(with: nil)
        current = nil
    }

    // MARK: Server dropped mid-episode

    /// Pause, retry every 30 s for 10 minutes, then show a dim error.
    private func connectionLost() {
        guard status != .reconnecting, let lost = current else { return }
        status = .reconnecting
        player.pause()
        let positionMs = Self.milliseconds(player.currentTime()) ?? 0
        endTranscode(lost)
        removeItemObservers()
        let server = library.server, client = library.client
        track(Task {
            for _ in 0..<20 {
                try? await Task.sleep(for: .seconds(30))
                if Task.isCancelled || self.stopped { return }
                if await ServerLocator.probe(client: client, baseURL: server.baseURL, token: server.accessToken) {
                    let transcode = UUID().uuidString
                    let item = AVPlayerItem(url: self.library.streamURL(ratingKey: lost.ratingKey, session: transcode))
                    let resumed = Prepared(pick: lost.pick, episode: lost.episode, transcodeSession: transcode, item: item)
                    self.play(resumed, resumeAtMs: max(positionMs - 5000, 0))
                    return
                }
            }
            self.fail("Lost the connection to Plex.")
        })
    }

    // MARK: Observers

    private func addItemObservers(for prepared: Prepared) {
        // FR-15 / FR-16: boundary observers at marker starts.
        if let intro = prepared.episode.introMarker, intro.startTimeOffset > 0 {
            let obs = player.addBoundaryTimeObserver(forTimes: [NSValue(time: Self.time(intro.startTimeOffset))],
                                                     queue: .main) { [weak self] in
                MainActor.assumeIsolated { self?.skipIntroIfNeeded() }
            }
            timeObservers.append(obs)
        }
        if let credits = prepared.episode.creditsMarker {
            let obs = player.addBoundaryTimeObserver(forTimes: [NSValue(time: Self.time(credits.startTimeOffset))],
                                                     queue: .main) { [weak self] in
                MainActor.assumeIsolated { self?.requestAdvance(scrobble: true) }
            }
            timeObservers.append(obs)
        }

        // Half-second tick: intro fallback, credits fallback, prefetch, 10 s timeline.
        let tick = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 2), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time) }
        }
        timeObservers.append(tick)

        let center = NotificationCenter.default
        notificationTokens.append(center.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification,
                                                     object: prepared.item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.requestAdvance(scrobble: true) }
        })
        notificationTokens.append(center.addObserver(forName: AVPlayerItem.failedToPlayToEndTimeNotification,
                                                     object: prepared.item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.episodeFailed() }
        })
        notificationTokens.append(center.addObserver(forName: AVPlayerItem.playbackStalledNotification,
                                                     object: prepared.item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.stalled() }
        })
    }

    private func removeItemObservers() {
        for observer in timeObservers { player.removeTimeObserver(observer) }
        timeObservers.removeAll()
        for token in notificationTokens { NotificationCenter.default.removeObserver(token) }
        notificationTokens.removeAll()
    }

    private func tick(_ time: CMTime) {
        guard let current, hasStartedCurrent, !advancing, !stopped,
              let ms = Self.milliseconds(time) else { return }

        if let intro = current.episode.introMarker, !introSkipped,
           ms >= intro.startTimeOffset, ms < intro.endTimeOffset - 2000 {
            skipIntroIfNeeded()
        }
        if let credits = current.episode.creditsMarker, ms >= credits.startTimeOffset {
            requestAdvance(scrobble: true)
            return
        }
        if let switchPoint = current.switchPointMs, switchPoint - ms <= 60_000 {
            prefetchIfNeeded()
        }
        if status == .playing, Date().timeIntervalSince(lastReport) >= 10 {
            report(.playing)
        }
    }

    private func skipIntroIfNeeded() {
        guard let intro = current?.episode.introMarker, !introSkipped, !advancing else { return }
        introSkipped = true
        player.seek(to: Self.time(intro.endTimeOffset), toleranceBefore: .zero, toleranceAfter: .positiveInfinity)
    }

    /// AVPlayer resumes after short stalls on its own. If it is still stuck after 20 s,
    /// treat it as a lost connection.
    private func stalled() {
        guard let current else { return }
        let id = ObjectIdentifier(current.item)
        track(Task {
            try? await Task.sleep(for: .seconds(20))
            guard !self.stopped, let now = self.current, ObjectIdentifier(now.item) == id,
                  self.status == .playing, self.player.timeControlStatus != .playing else { return }
            self.connectionLost()
        })
    }

    // MARK: Reporting

    private func report(_ state: PlexLibrary.PlaybackState) {
        guard let current else { return }
        lastReport = Date()
        let lib = library
        let key = current.ratingKey
        let ms = Self.milliseconds(player.currentTime()) ?? 0
        let duration = current.durationMs
        Task { try? await lib.reportTimeline(ratingKey: key, state: state, timeMs: ms, durationMs: duration) }
    }

    private func endTranscode(_ prepared: Prepared) {
        let lib = library, transcode = prepared.transcodeSession
        Task { try? await lib.stopTranscode(session: transcode) }
    }

    // MARK: Now playing label (FR-23)

    private func flashNowPlaying(_ prepared: Prepared) {
        let episode = prepared.episode
        nowPlaying = NowPlaying(show: episode.showTitle ?? prepared.pick.episode.showTitle ?? "",
                                code: episode.seasonEpisodeLabel,
                                title: episode.title)
        showsNowPlaying = true
        labelTask?.cancel()
        labelTask = Task {
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { self.showsNowPlaying = false }
        }
    }

    // MARK: Helpers

    private func track(_ task: Task<Void, Never>) {
        tasks.removeAll { $0.isCancelled }
        tasks.append(task)
    }

    private static func time(_ ms: Int) -> CMTime {
        CMTime(value: CMTimeValue(ms), timescale: 1000)
    }

    private static func milliseconds(_ time: CMTime) -> Int? {
        guard time.isNumeric else { return nil }
        return Int(time.seconds * 1000)
    }
}
