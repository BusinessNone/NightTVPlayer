import Foundation
import Observation
import UIKit
import NightTVKit

/// App-wide state: sign-in progress, the connected server, the show list, and which screen is up.
@MainActor
@Observable
final class AppModel {
    enum Phase: Equatable {
        case launching
        case signIn
        case chooseUser
        case connecting
        case ready
        case connectionFailed(String)
    }

    enum Screen: Equatable {
        case picker
        case settings
        case player(showKey: String?)
    }

    private(set) var phase: Phase = .launching
    var screen: Screen = .picker
    private(set) var shows: [PlexShow] = []
    private(set) var showsLoading = false
    private(set) var showsError: String?
    private(set) var library: PlexLibrary?
    private(set) var starredKeys: [String]
    private(set) var dimStep: Int
    private(set) var homeUserTitle: String?
    private(set) var serverURLText: String

    @ObservationIgnored let settings: SettingsStore
    @ObservationIgnored let tokens: any TokenStore
    @ObservationIgnored let client: PlexClient

    var auth: PlexAuth { PlexAuth(client: client) }

#if os(tvOS)
    private static let plexPlatform = "tvOS"
    private static let networkHint = "Check that the Apple TV is online."
#else
    private static let plexPlatform = "iOS"
    private static let networkHint = "Check that this device is on your home Wi-Fi."
#endif

    init(settings: SettingsStore = SettingsStore(), tokens: any TokenStore = KeychainTokenStore()) {
        self.settings = settings
        self.tokens = tokens
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        client = PlexClient(info: PlexClientInfo(clientIdentifier: settings.clientIdentifier,
                                                 version: version,
                                                 platform: Self.plexPlatform,
                                                 deviceName: UIDevice.current.name))
        starredKeys = settings.starredShowKeys
        dimStep = settings.dimStep
        homeUserTitle = settings.homeUserTitle
        serverURLText = settings.serverURLOverride ?? ""
    }

    // MARK: Derived

    var starredShows: [PlexShow] {
        let starred = Set(starredKeys)
        return shows.filter { starred.contains($0.ratingKey) }
    }

    var dimOpacity: Double { Double(dimStep) / 10 }

    func isStarred(_ key: String) -> Bool { starredKeys.contains(key) }

    // MARK: Launch and sign-in flow

    func start() async {
        guard phase == .launching else { return }
        await route()
    }

    private func route() async {
        if tokens.token(.account) == nil {
            phase = .signIn
        } else if tokens.token(.homeUser) == nil {
            phase = .chooseUser
        } else {
            await connect()
        }
    }

    func didSignIn(accountToken: String) {
        tokens.setToken(accountToken, for: .account)
        phase = .chooseUser
    }

    /// Switches to a Plex Home user (FR-2). The PIN is used once and never stored.
    func selectUser(_ user: PlexHomeUser, pin: String?) async throws {
        guard let account = tokens.token(.account) else {
            phase = .signIn
            return
        }
        let token = try await auth.switchUser(uuid: user.uuid, pin: pin, accountToken: account)
        tokens.setToken(token, for: .homeUser)
        settings.homeUserTitle = user.title
        homeUserTitle = user.title
        await connect()
    }

    /// Finds the server with the Night TV user's token. Retries 3 times over about 15 s.
    func connect() async {
        guard let userToken = tokens.token(.homeUser) else {
            phase = .chooseUser
            return
        }
        phase = .connecting
        let override = settings.serverURLOverride.flatMap(URL.init(string:))
        var lastError: Error = PlexError.noServerFound
        for attempt in 0..<3 {
            if attempt > 0 { try? await Task.sleep(for: .seconds(5)) }
            do {
                let server = try await auth.findServer(userToken: userToken,
                                                       lastWorkingURI: settings.lastWorkingServerURI,
                                                       overrideURL: override,
                                                       serverID: SettingsStore.preferredServerID)
                settings.lastWorkingServerURI = server.baseURL.absoluteString
                library = PlexLibrary(client: client, server: server)
                phase = .ready
                await loadShows()
                if starredKeys.isEmpty { screen = .settings }
                return
            } catch PlexError.unauthorized {
                handleUnauthorized()
                return
            } catch {
                lastError = error
            }
        }
        phase = .connectionFailed(Self.message(for: lastError))
    }

    func loadShows() async {
        guard let library else { return }
        showsLoading = true
        showsError = nil
        defer { showsLoading = false }
        do {
            shows = try await library.allShows()
        } catch PlexError.unauthorized {
            handleUnauthorized()
        } catch {
            showsError = Self.message(for: error)
        }
    }

    /// The Night TV token stopped working: back to user selection, keeping starred shows.
    func handleUnauthorized() {
        tokens.setToken(nil, for: .homeUser)
        library = nil
        screen = .picker
        phase = tokens.token(.account) == nil ? .signIn : .chooseUser
    }

    func switchUser() {
        tokens.setToken(nil, for: .homeUser)
        library = nil
        shows = []
        screen = .picker
        phase = .chooseUser
    }

    func signOut() {
        tokens.removeAll()
        settings.homeUserTitle = nil
        homeUserTitle = nil
        library = nil
        shows = []
        screen = .picker
        phase = .signIn
    }

    // MARK: Settings

    func toggleStar(_ key: String) {
        settings.toggleStar(key)
        starredKeys = settings.starredShowKeys
    }

    /// Saves a manual server URL (empty clears it) and reconnects. Returns false when the
    /// URL is not allowed (only https, or http on the home network).
    @discardableResult
    func setServerOverride(_ text: String) async -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        settings.serverURLOverride = trimmed
        let saved = settings.serverURLOverride ?? ""
        serverURLText = saved
        guard saved == trimmed else { return false }
        await connect()
        if phase == .ready { screen = .settings }
        return true
    }

    func adjustDim(by delta: Int) {
        dimStep = settings.adjustDim(by: delta)
    }

    // MARK: Navigation

    func play(showKey: String?) {
        guard library != nil, !starredKeys.isEmpty else { return }
        screen = .player(showKey: showKey)
    }

    func returnToPicker() {
        screen = .picker
    }

    /// The Apple TV went to sleep, the phone was locked, or the user left the app:
    /// stop playback and come back on the Picker.
    func didEnterBackground() {
        if case .player = screen { screen = .picker }
    }

    func makePlayer(showKey: String?) -> PlayerController? {
        guard let library else { return nil }
        return PlayerController(
            library: library,
            starred: starredKeys,
            lastNightShow: settings.lastPlayedShowKey,
            showKey: showKey,
            onShowChosen: { [weak self] key in self?.settings.lastPlayedShowKey = key },
            onUnauthorized: { [weak self] in self?.handleUnauthorized() }
        )
    }

    // MARK: Errors

    static func message(for error: any Error) -> String {
        if let plex = error as? PlexError {
            switch plex {
            case .unauthorized: return "Plex didn't accept the sign-in."
            case .noServerFound: return "Can't reach \(SettingsStore.preferredServerName), or this user doesn't have access to it."
            case .wrongPIN: return "That PIN didn't work."
            case .userSwitchRequiresPIN: return "This user needs a PIN."
            case .pinTimedOut: return "The code expired."
            case .insecureServerURL: return "That server address isn't allowed."
            case .http(let status): return "Plex returned error \(status)."
            case .invalidResponse, .decoding: return "Plex sent something unexpected."
            }
        }
        if error is URLError { return "Network problem. \(networkHint)" }
        return error.localizedDescription
    }
}
