import Foundation
import Testing
@testable import NightTVKit

@Suite("Plex model decoding")
struct PlexModelsDecodingTests {
    @Test func pinBeforeAndAfterAuthorization() throws {
        let created = try PlexClient.decode(PlexPin.self, from: Fixture.data("pin_created"))
        #expect(created.code == "K7QX")
        #expect(created.authToken == nil)
        let authorized = try PlexClient.decode(PlexPin.self, from: Fixture.data("pin_authorized"))
        #expect(authorized.authToken == "ACCOUNT-TOKEN-xyz")
    }

    @Test func homeUsersWrappedAndBare() throws {
        let users = try PlexClient.decode(PlexHomeUsersResponse.self, from: Fixture.data("home_users")).users
        #expect(users.map(\.title) == ["Owner", "Night TV"])
        #expect(users[0].isProtected && users[0].isAdmin)
        #expect(!users[1].isProtected)

        let bare = Data(#"[{"id":1,"uuid":"u","title":"T","protected":1}]"#.utf8)
        let decoded = try PlexClient.decode(PlexHomeUsersResponse.self, from: bare).users
        #expect(decoded.first?.isProtected == true)
    }

    @Test func switchUserToken() throws {
        let response = try PlexClient.decode(PlexSwitchUserResponse.self, from: Fixture.data("switch_user"))
        #expect(response.authToken == "NIGHTTV-USER-TOKEN-abc")
    }

    @Test func resources() throws {
        let resources = try PlexClient.decode([PlexResource].self, from: Fixture.data("resources"))
        #expect(resources.count == 2)
        #expect(!resources[0].isServer)
        let server = resources[1]
        #expect(server.isServer)
        #expect(server.accessToken == "SERVER-ACCESS-TOKEN-nighttv")
        #expect(server.connections.count == 4)
        #expect(server.connections.filter(\.local).count == 2)
        #expect(server.connections.filter(\.relay).count == 1)
    }

    @Test func sectionsFilterToTV() throws {
        let sections = try PlexClient.decode(MediaContainerResponse<PlexLibrarySection>.self,
                                             from: Fixture.data("sections")).items
        #expect(sections.count == 3)
        #expect(sections.filter(\.isTVLibrary).map(\.key) == ["2", "3"])
    }

    @Test func shows() throws {
        let shows = try PlexClient.decode(MediaContainerResponse<PlexShow>.self, from: Fixture.data("shows")).items
        #expect(shows.map(\.ratingKey) == ["1001", "2002"])
        #expect(shows[0].leafCount == 201)
        #expect(shows[1].viewedLeafCount == nil)
        #expect(shows[0].thumb == "/library/metadata/1001/thumb/1700000000")
    }

    @Test func episodesDefaultViewCountAndSpecials() throws {
        let episodes = try PlexClient.decode(MediaContainerResponse<PlexEpisode>.self,
                                             from: Fixture.data("all_leaves")).items
        #expect(episodes.count == 4)
        #expect(episodes[0].isSpecial)
        #expect(episodes[1].viewCount == 2)
        #expect(episodes[2].viewCount == 0 && episodes[2].isUnwatched)
        #expect(episodes[2].seasonEpisodeLabel == "S01E02")
        #expect(episodes[2].showTitle == "The Office")
        #expect(episodes[2].showRatingKey == "1001")
        #expect(episodes[3].duration == 1_300_000)
        #expect((episodes.allSatisfy { $0.markers.isEmpty }) == true)
    }

    @Test func markersPreferFinalCredits() throws {
        let episode = try #require(try PlexClient.decode(MediaContainerResponse<PlexEpisode>.self,
                                                         from: Fixture.data("episode_markers")).items.first)
        #expect(episode.markers.count == 3)
        #expect(episode.introMarker == PlexMarker(type: "intro", startTimeOffset: 15000, endTimeOffset: 45500))
        #expect(episode.creditsMarker?.startTimeOffset == 1_290_000)
    }

    @Test func creditsWithoutFinalFlagUsesLatest() {
        let episode = PlexEpisode(ratingKey: "1", seasonNumber: 1, episodeNumber: 1, markers: [
            PlexMarker(type: "credits", startTimeOffset: 900, endTimeOffset: 1000),
            PlexMarker(type: "credits", startTimeOffset: 100, endTimeOffset: 200),
        ])
        #expect(episode.creditsMarker?.startTimeOffset == 900)
    }

    @Test func noMarkersMeansPlayToEnd() {
        let episode = PlexEpisode(ratingKey: "1", seasonNumber: 1, episodeNumber: 1)
        #expect(episode.introMarker == nil && episode.creditsMarker == nil)
    }

    @Test func emptyMediaContainer() throws {
        let data = Data(#"{"MediaContainer":{"size":0}}"#.utf8)
        #expect(try PlexClient.decode(MediaContainerResponse<PlexShow>.self, from: data).items.isEmpty)
    }

    @Test func malformedJSONThrowsDecodingError() {
        #expect(throws: PlexError.self) {
            try PlexClient.decode(PlexPin.self, from: Data("{}".utf8))
        }
    }
}
