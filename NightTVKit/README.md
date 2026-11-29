# NightTVKit

The platform-neutral core of Night TV: the Plex API client, models, and episode selection logic.
It builds and tests on Linux and macOS, and the tvOS app in Xcode uses it as a local package.
Anything that needs Apple frameworks (SwiftUI, AVPlayer, Keychain) lives in the app, except
`KeychainTokenStore`, which compiles only where `Security` is available.

## Run the tests

```sh
cd NightTVKit
swift test
```

Needs Swift 6.0 or later. On a Mac, Xcode 16 includes it.

## Use it from the Xcode app

File > Add Package Dependencies > Add Local, choose the `NightTVKit` folder, and add the
`NightTVKit` library to the Night TV tvOS target.

## What is here

| File | PRD coverage |
| --- | --- |
| `Plex/PlexClient.swift` | URLSession wrapper, `X-Plex-*` headers on every request, JSON decoding, error mapping |
| `Plex/PlexAuth.swift` | PIN sign-in and polling (FR-1), Home users and switch (FR-2), server discovery with LAN preference (FR-5) |
| `Plex/PlexLibrary.swift` | TV libraries and shows (FR-7), episodes and markers, HLS direct-stream URL, timeline and scrobble (FR-18), posters |
| `Plex/PlexModels.swift` | Codable models for every endpoint in the PRD table |
| `Core/EpisodePicker.swift` | Pure selection rules (FR-10 to FR-13) with an injectable random generator |
| `Core/NightSession.swift` | One night of playback: picks the show, hands out episodes, moves on when a show runs out |
| `Core/SessionState.swift` | Played set, history, exhausted shows, the 3-failure stop (FR-19) |
| `Core/Settings.swift` | Starred shows, dim level, server URL, last show, client identifier (UserDefaults) |
| `Core/TokenStore.swift` | Token storage protocol, in-memory store for tests, Keychain store for the app |

## Still to verify against the real server

The fixtures in `Tests/NightTVKitTests/Fixtures` were written by hand from the community-documented
Plex API. Replace them with captured responses (tokens stripped) and confirm the following:

- `POST /api/v2/pins?strong=false` returns a 4-character code that plex.tv/link accepts
- The shape of the home users response (wrapped `users` array or a bare array; both decode)
- The HLS stream parameters and `X-Plex-Client-Profile-Extra` produce a direct stream, not a
  video transcode (check the Plex dashboard)
