import Foundation
import Testing
@testable import NightTVKit

@Suite("SettingsStore")
struct SettingsTests {
    func makeStore() -> SettingsStore {
        let suite = "nighttv.tests.\(UUID().uuidString)"
        return SettingsStore(defaults: UserDefaults(suiteName: suite)!)
    }

    @Test func starsToggleAndPersist() {
        let store = makeStore()
        #expect(store.starredShowKeys.isEmpty)
        store.toggleStar("1001")
        store.toggleStar("2002")
        #expect(store.starredShowKeys == ["1001", "2002"])
        store.toggleStar("1001")
        #expect(store.starredShowKeys == ["2002"])
        #expect(store.isStarred("2002") && !store.isStarred("1001"))
    }

    @Test func dimDefaultsToFortyPercentAndClamps() {
        let store = makeStore()
        #expect(store.dimStep == 4)
        #expect(store.dimOpacity == 0.4)
        #expect(store.adjustDim(by: 10) == 8)
        #expect(store.dimOpacity == 0.8)
        #expect(store.adjustDim(by: -20) == 0)
        store.adjustDim(by: 3)
        #expect(store.dimStep == 3)
    }

    @Test func clientIdentifierIsStable() {
        let store = makeStore()
        let id = store.clientIdentifier
        #expect(!id.isEmpty)
        #expect(store.clientIdentifier == id)
    }

    @Test func optionalStringsClearOnNilOrEmpty() {
        let store = makeStore()
        store.serverURLOverride = SettingsStore.defaultServerURL
        #expect(store.serverURLOverride == SettingsStore.defaultServerURL)
        store.serverURLOverride = ""
        #expect(store.serverURLOverride == nil)
        store.homeUserTitle = "Night TV"
        #expect(store.homeUserTitle == "Night TV")
        store.homeUserTitle = nil
        #expect(store.homeUserTitle == nil)
        store.lastPlayedShowKey = "1001"
        store.lastPlayedShowKey = nil
        #expect(store.lastPlayedShowKey == nil)
    }

    @Test func signOutClearsTokensOnly() {
        let tokens = InMemoryTokenStore([.account: "A", .homeUser: "U"])
        let store = makeStore()
        store.toggleStar("1001")
        tokens.removeAll()
        #expect(tokens.token(.account) == nil && tokens.token(.homeUser) == nil)
        #expect(store.starredShowKeys == ["1001"])
    }
}
