import Foundation

/// Local preferences in UserDefaults: starred shows, dim level, server URI, last show,
/// client identifier. Tokens are not stored here; see `TokenStore`.
public final class SettingsStore {
    enum Key {
        static let starred = "starredShowKeys"
        static let dimStep = "dimStep"
        static let serverOverride = "serverURLOverride"
        static let lastWorkingURI = "lastWorkingServerURI"
        static let lastShow = "lastPlayedShowKey"
        static let clientID = "plexClientIdentifier"
        static let homeUserTitle = "plexHomeUserTitle"
    }

    /// Dim overlay: 0 to 80% in 10% steps, default 40% (FR-20).
    public static let maxDimStep = 8
    public static let defaultDimStep = 4
    public static let defaultServerURL = "http://192.168.10.10:32400"

    /// The home server to use ("Gallifrey"), by Plex machine identifier. The account also has
    /// other servers; starred show keys are only meaningful on this one.
    public static let preferredServerID = "930d7821a09e17a7f99b5e0a9f6b70e5cbefc131"
    public static let preferredServerName = "Gallifrey"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    // MARK: Curation (FR-8, FR-9)

    public var starredShowKeys: [String] {
        get { defaults.stringArray(forKey: Key.starred) ?? [] }
        set { defaults.set(newValue, forKey: Key.starred) }
    }

    public func isStarred(_ key: String) -> Bool { starredShowKeys.contains(key) }

    public func toggleStar(_ key: String) {
        var keys = starredShowKeys
        if let i = keys.firstIndex(of: key) { keys.remove(at: i) } else { keys.append(key) }
        starredShowKeys = keys
    }

    // MARK: Dimming (FR-20 to FR-22)

    public var dimStep: Int {
        get {
            guard defaults.object(forKey: Key.dimStep) != nil else { return Self.defaultDimStep }
            return min(max(defaults.integer(forKey: Key.dimStep), 0), Self.maxDimStep)
        }
        set { defaults.set(min(max(newValue, 0), Self.maxDimStep), forKey: Key.dimStep) }
    }

    /// Overlay opacity, 0.0 to 0.8.
    public var dimOpacity: Double { Double(dimStep) / 10 }

    /// Swipe up brightens (less dim), swipe down darkens. Returns the new step.
    @discardableResult
    public func adjustDim(by delta: Int) -> Int {
        dimStep += delta
        return dimStep
    }

    // MARK: Server (FR-5, FR-6)

    public var serverURLOverride: String? {
        get { defaults.string(forKey: Key.serverOverride) }
        set {
            // Tokens are sent to this URL, so reject anything but https or private-network http.
            if let newValue, !newValue.isEmpty,
               !(URL(string: newValue).map(PlexURL.isAllowedServerURL) ?? false) { return }
            set(newValue, Key.serverOverride)
        }
    }

    public var lastWorkingServerURI: String? {
        get { defaults.string(forKey: Key.lastWorkingURI) }
        set { set(newValue, Key.lastWorkingURI) }
    }

    // MARK: Session memory (FR-10)

    public var lastPlayedShowKey: String? {
        get { defaults.string(forKey: Key.lastShow) }
        set { set(newValue, Key.lastShow) }
    }

    /// Display name of the selected Plex Home user, shown in Settings.
    public var homeUserTitle: String? {
        get { defaults.string(forKey: Key.homeUserTitle) }
        set { set(newValue, Key.homeUserTitle) }
    }

    /// `X-Plex-Client-Identifier`, generated once.
    public var clientIdentifier: String {
        if let id = defaults.string(forKey: Key.clientID) { return id }
        let id = UUID().uuidString
        defaults.set(id, forKey: Key.clientID)
        return id
    }

    private func set(_ value: String?, _ key: String) {
        if let value, !value.isEmpty { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
    }
}
