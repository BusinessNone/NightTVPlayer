import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import NightTVKit

@Suite("PlexClient")
struct PlexClientTests {
    @Test func everyRequestCarriesClientHeaders() async throws {
        let transport = MockTransport(routes: ["/api/v2/pins": "pin_created"])
        let auth = PlexAuth(client: PlexClient(info: testInfo, transport: transport))
        let pin = try await auth.createPIN()
        #expect(pin.code == "K7QX")

        let request = try #require(transport.requests.first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.queryParameters["strong"] == "false")
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
        #expect(request.value(forHTTPHeaderField: "X-Plex-Client-Identifier") == "test-client-id")
        #expect(request.value(forHTTPHeaderField: "X-Plex-Product") == "Night TV")
        #expect(request.value(forHTTPHeaderField: "X-Plex-Version") == "1.0")
        #expect(request.value(forHTTPHeaderField: "X-Plex-Platform") == "tvOS")
        #expect(request.value(forHTTPHeaderField: "X-Plex-Device-Name") == "Bedroom")
        #expect(request.value(forHTTPHeaderField: "X-Plex-Token") == nil)
    }

    @Test func unauthorizedMapsToError() async {
        let client = PlexClient(info: testInfo, transport: MockTransport { _ in (401, Data()) })
        await #expect(throws: PlexError.unauthorized) {
            try await client.send(client.makeRequest(URL(string: "http://x/")!, token: "t"))
        }
    }

    @Test func serverErrorMapsToStatus() async {
        let client = PlexClient(info: testInfo, transport: MockTransport { _ in (500, Data()) })
        await #expect(throws: PlexError.http(status: 500)) {
            try await client.send(client.makeRequest(URL(string: "http://x/")!, token: "t"))
        }
    }
}

@Suite("PlexAuth")
struct PlexAuthTests {
    @Test func pollsUntilTokenArrives() async throws {
        let polls = LoadCounter()
        let transport = MockTransport { _ in
            polls.increment("pin")
            return (200, try Fixture.data(polls.count("pin") < 3 ? "pin_created" : "pin_authorized"))
        }
        let auth = PlexAuth(client: PlexClient(info: testInfo, transport: transport), sleep: { _ in })
        let token = try await auth.waitForAccountToken(pinID: 1234567890)
        #expect(token == "ACCOUNT-TOKEN-xyz")
        #expect(polls.count("pin") == 3)
        #expect(transport.requests.first?.url?.path == "/api/v2/pins/1234567890")
    }

    @Test func pollTimesOut() async {
        let transport = MockTransport { _ in (200, try Fixture.data("pin_created")) }
        let auth = PlexAuth(client: PlexClient(info: testInfo, transport: transport), sleep: { _ in })
        await #expect(throws: PlexError.pinTimedOut) {
            try await auth.waitForAccountToken(pinID: 1, interval: .seconds(2), timeout: .seconds(10))
        }
        #expect(transport.requests.count == 5)
    }

    @Test func listAndSwitchUserWithPIN() async throws {
        let transport = MockTransport(routes: [
            "/api/v2/home/users": "home_users",
            "/api/v2/home/users/nighttv-uuid-0002/switch": "switch_user",
        ])
        let auth = PlexAuth(client: PlexClient(info: testInfo, transport: transport))
        let users = try await auth.homeUsers(accountToken: "ACCOUNT")
        let nightTV = try #require(users.first { $0.title == "Night TV" })
        let token = try await auth.switchUser(uuid: nightTV.uuid, pin: "1234", accountToken: "ACCOUNT")
        #expect(token == "NIGHTTV-USER-TOKEN-abc")

        let switchRequest = try #require(transport.requests.last)
        #expect(switchRequest.httpMethod == "POST")
        #expect(switchRequest.url?.queryParameters["pin"] == "1234")
        #expect(switchRequest.value(forHTTPHeaderField: "X-Plex-Token") == "ACCOUNT")
    }

    @Test func protectedUserWithoutPINAsksForOne() async {
        let auth = PlexAuth(client: PlexClient(info: testInfo, transport: MockTransport { _ in (401, Data()) }))
        await #expect(throws: PlexError.userSwitchRequiresPIN) {
            try await auth.switchUser(uuid: "u", pin: nil, accountToken: "ACCOUNT")
        }
    }

    @Test func wrongPINIsDistinctFromMissingPIN() async {
        let auth = PlexAuth(client: PlexClient(info: testInfo, transport: MockTransport { _ in (401, Data()) }))
        await #expect(throws: PlexError.wrongPIN) {
            try await auth.switchUser(uuid: "u", pin: "0000", accountToken: "ACCOUNT")
        }
    }

    @Test func findServerPrefersLAN() async throws {
        let transport = MockTransport { request in
            if request.url?.path == "/api/v2/resources" {
                #expect(request.url?.queryParameters["includeRelay"] == "0")
                return (200, try Fixture.data("resources"))
            }
            // Every connection answers; the first one tried wins.
            return (200, Data())
        }
        let auth = PlexAuth(client: PlexClient(info: testInfo, transport: transport))
        let server = try await auth.findServer(userToken: "USER", lastWorkingURI: nil)
        #expect(server.baseURL.absoluteString == "https://192-168-10-11.abc.plex.direct:32400")
        #expect(server.accessToken == "SERVER-ACCESS-TOKEN-nighttv")
        let probe = try #require(transport.requests.last)
        #expect(probe.url?.path == "/identity")
        #expect(probe.value(forHTTPHeaderField: "X-Plex-Token") == "SERVER-ACCESS-TOKEN-nighttv")
    }

    @Test func findServerUsesOnlyTheRequestedServer() async throws {
        func server(_ id: String) -> String {
            """
            {"name":"\(id)","product":"Plex Media Server","clientIdentifier":"\(id)","provides":"server",
             "owned":true,"accessToken":"TOKEN-\(id)","connections":[{"protocol":"https","address":"\(id)",
             "port":32400,"uri":"https://\(id).plex.direct:32400","local":true,"relay":false,"IPv6":false}]}
            """
        }
        let json = Data("[\(server("other")),\(server("wanted"))]".utf8)
        let transport = MockTransport { request in
            (200, request.url?.path == "/api/v2/resources" ? json : Data())
        }
        let auth = PlexAuth(client: PlexClient(info: testInfo, transport: transport))
        let found = try await auth.findServer(userToken: "USER", lastWorkingURI: nil, serverID: "wanted")
        #expect(found.name == "wanted")
        #expect(found.accessToken == "TOKEN-wanted")
        await #expect(throws: PlexError.noServerFound) {
            try await auth.findServer(userToken: "USER", lastWorkingURI: nil, serverID: "missing")
        }
    }
}

@Suite("ServerLocator")
struct ServerLocatorTests {
    let resource = try! PlexClient.decode([PlexResource].self, from: Fixture.data("resources"))[1]

    @Test func orderIsLastWorkingThenLocalThenRemoteAndNoRelay() {
        let uris = ServerLocator.orderedConnections(for: resource, lastWorkingURI: "http://192.168.10.11:32400").map(\.uri)
        #expect(uris == [
            "http://192.168.10.11:32400",
            "https://192-168-10-11.abc.plex.direct:32400",
            "https://203-0-113-9.abc.plex.direct:32400",
        ])
    }

    @Test func fallsBackWhenLANIsDown() async throws {
        let server = try await ServerLocator.locate(in: [resource], lastWorkingURI: nil) { url, _ in
            url.host?.hasPrefix("203-") == true
        }
        #expect(server.baseURL.host == "203-0-113-9.abc.plex.direct")
    }

    @Test func nothingReachableThrows() async {
        await #expect(throws: PlexError.noServerFound) {
            try await ServerLocator.locate(in: [resource], lastWorkingURI: nil) { _, _ in false }
        }
    }

    @Test func overrideUsesServerTokenWhenReachable() async {
        let url = URL(string: "http://192.168.10.11:32400")!
        let server = await ServerLocator.override(url, in: [resource]) { _, token in token == "SERVER-ACCESS-TOKEN-nighttv" }
        #expect(server?.baseURL == url)
        #expect(server?.accessToken == "SERVER-ACCESS-TOKEN-nighttv")
    }

    @Test func overrideRejectsPublicHTTPAndUnreachable() async {
        let insecure = await ServerLocator.override(URL(string: "http://203.0.113.9:32400")!, in: [resource]) { _, _ in true }
        #expect(insecure == nil)
        let down = await ServerLocator.override(URL(string: "http://192.168.10.11:32400")!, in: [resource]) { _, _ in false }
        #expect(down == nil)
    }
}

@Suite("PlexLibrary")
struct PlexLibraryTests {
    let server = PlexServer(name: "Home", baseURL: URL(string: "http://192.168.10.11:32400")!, accessToken: "SRV")

    func library(_ transport: MockTransport) -> PlexLibrary {
        PlexLibrary(client: PlexClient(info: testInfo, transport: transport), server: server)
    }

    @Test func allShowsAcrossTVLibrariesAlphabetical() async throws {
        let transport = MockTransport { request in
            switch request.url?.path {
            case "/library/sections": return (200, try Fixture.data("sections"))
            case "/library/sections/2/all": return (200, try Fixture.data("shows"))
            case "/library/sections/3/all":
                return (200, Data(#"{"MediaContainer":{"Metadata":[{"ratingKey":"3003","title":"Arthur"}]}}"#.utf8))
            default: return (404, Data())
            }
        }
        let shows = try await library(transport).allShows()
        #expect(shows.map(\.title) == ["Arthur", "Bob's Burgers", "The Office"])
        #expect((!transport.requests.contains { $0.url?.path == "/library/sections/1/all" }) == true)
        #expect((transport.requests.allSatisfy { $0.value(forHTTPHeaderField: "X-Plex-Token") == "SRV" }) == true)
        #expect((transport.requests.filter { $0.url?.path.hasSuffix("/all") == true }
            .allSatisfy { $0.url?.queryParameters["type"] == "2" }) == true)
    }

    @Test func episodesAndMarkers() async throws {
        let transport = MockTransport(routes: [
            "/library/metadata/1001/allLeaves": "all_leaves",
            "/library/metadata/5102": "episode_markers",
        ])
        let lib = library(transport)
        #expect(try await lib.episodes(ofShow: "1001").count == 4)
        let ep = try await lib.episodeWithMarkers("5102")
        #expect(ep?.creditsMarker != nil)
        #expect(transport.requests.last?.url?.queryParameters["includeMarkers"] == "1")
    }

    @Test func streamURLDirectStreamsHLS() {
        let url = library(MockTransport { _ in (200, Data()) }).streamURL(ratingKey: "5102", session: "S-1")
        #expect(url.path == "/video/:/transcode/universal/start.m3u8")
        let q = url.queryParameters
        #expect(q["path"] == "/library/metadata/5102")
        #expect(q["protocol"] == "hls")
        #expect(q["directPlay"] == "0")
        #expect(q["directStream"] == "1")
        #expect(q["directStreamAudio"] == "1")
        #expect(q["videoResolution"] == "1920x1080")
        #expect(q["maxVideoBitrate"] == "20000")
        #expect(q["session"] == "S-1")
        #expect(q["X-Plex-Token"] == "SRV")
        #expect(q["X-Plex-Client-Identifier"] == "test-client-id")
        #expect(q["X-Plex-Product"] == "Night TV")
        // The profile contains & and = and must arrive as a single parameter.
        #expect(q["X-Plex-Client-Profile-Extra"] == PlexLibrary.tvOSClientProfile)
        #expect(q["context"] == nil && q["videoCodec"] == nil)
    }

    @Test func posterURL() {
        let url = library(MockTransport { _ in (200, Data()) }).posterURL(thumb: "/library/metadata/1001/thumb/170")
        #expect(url.path == "/photo/:/transcode")
        let q = url.queryParameters
        #expect(q["url"] == "/library/metadata/1001/thumb/170")
        #expect(q["width"] == "300" && q["height"] == "450")
        #expect(q["X-Plex-Token"] == "SRV")
    }

    @Test func timelineScrobbleAndStop() async throws {
        let transport = MockTransport { _ in (200, Data()) }
        let lib = library(transport)
        try await lib.reportTimeline(ratingKey: "5102", state: .playing, timeMs: 10_000, durationMs: 1_320_000)
        try await lib.scrobble(ratingKey: "5102")
        try await lib.stopTranscode(session: "S-1")

        let r = transport.requests.map { $0.url! }
        #expect(r[0].path == "/:/timeline")
        #expect(r[0].queryParameters["key"] == "/library/metadata/5102")
        #expect(r[0].queryParameters["state"] == "playing")
        #expect(r[0].queryParameters["time"] == "10000")
        #expect(r[0].queryParameters["duration"] == "1320000")
        #expect(r[1].path == "/:/scrobble")
        #expect(r[1].queryParameters["identifier"] == "com.plexapp.plugins.library")
        #expect(r[1].queryParameters["key"] == "5102")
        #expect(r[2].path == "/video/:/transcode/universal/stop")
        #expect(r[2].queryParameters["session"] == "S-1")
    }

    @Test func baseURLWithTrailingSlash() {
        let url = PlexURL.make(URL(string: "http://h:32400/")!, path: "/identity")
        #expect(url.absoluteString == "http://h:32400/identity")
    }
}

@Suite("PlexURL safety")
struct PlexURLSafetyTests {
    @Test func segmentCannotEscapeItsPath() {
        let url = PlexURL.make(URL(string: "http://h:32400")!, path: "/library/metadata/\(PlexURL.segment("../x?y#z a"))/allLeaves")
        #expect(url.absoluteString == "http://h:32400/library/metadata/..%2Fx%3Fy%23z%20a/allLeaves")
    }

    @Test func plainHTTPOnlyOnPrivateHosts() {
        #expect(PlexURL.isAllowedServerURL(URL(string: "http://192.168.1.5:32400")!))
        #expect(PlexURL.isAllowedServerURL(URL(string: "https://203-0-113-9.abc.plex.direct:32400")!))
        #expect(!PlexURL.isAllowedServerURL(URL(string: "http://203.0.113.9:32400")!))
        #expect(!PlexURL.isAllowedServerURL(URL(string: "ftp://192.168.1.5")!))
    }
}
