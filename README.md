# Night TV: tvOS Plex Sleep App PRD

Nov 29, 2026 · @Ben Vollmer

## Overview

Night TV is a personal tvOS app that plays random unwatched episodes of one comfort show all night from a home Plex server, dimmed for sleeping, under a dedicated Plex user so the owner's real watch history stays clean. It is a hobby build, sideloaded from Xcode with a free Apple ID.

**Goals**

- One remote press from the picker to continuous overnight playback
- Random unwatched episodes of a single show per night, with no manual queueing
- No impact on the owner's Plex watch state (all plays recorded against a "Night TV" managed user)
- A darker picture through an adjustable overlay
- Seamless flow between episodes by skipping intros and end credits

**Non-goals (v1)**

- Mixing several shows in one night
- Sleep timer or stop time (playback runs until the TV or Apple TV is turned off)
- iPhone companion app (remote control or queueing from the phone), App Store or TestFlight distribution

The same app also runs on iPhone and iPad as a standalone player (added after v1; see SETUP.md). On the phone, the screen stays on while playing, and locking the phone stops playback.
- Playback outside the home network
- Movies, music, or non-TV libraries

## Users and core flows

Two people use it, at bedtime, with a Siri Remote, half asleep. Every flow must work with the fewest possible presses and no reading.

**First run (once)**

1. App shows a 4-character code and "Go to plex.tv/link".
2. Owner enters the code on a phone; the app receives the Plex account token.
3. App lists Plex Home users; owner selects "Night TV" (enters its PIN if one is set).
4. App discovers the Plex server and its LAN address.
5. App opens Settings with the TV library; owner stars the sleep shows.

**Nightly (every use)**

1. Open app. Picker screen appears with focus already on "Surprise me".
2. Press Select. App picks a random starred show and starts a random episode.
3. Episodes continue back to back until the TV is turned off.

**Alternate nightly**: swipe to a show poster, press Select, playback starts with that show.

**During playback**: swipe up/down on the remote to change dimming; Menu/Back returns to the picker.

## Functional requirements

**Authentication and user**

- FR-1: Sign in with the Plex PIN flow (plex.tv/link). Store the account token in the Keychain.
- FR-2: List Plex Home users and switch to the selected one ("Night TV" by default), with PIN entry if protected. Store that user's token in the Keychain.
- FR-3: All library reads, playback, and progress reporting use the Night TV user's server access token, never the owner's.
- FR-4: Settings offers "Switch user" and "Sign out".

**Server**

- FR-5: Discover servers from plex.tv resources. Prefer the local (LAN) connection, then any other reachable connection. Remember the last working URI.
- FR-6: Settings allows a manual server URL override (default expected: http://192.168.10.10:32400). The app only uses the server Gallifrey, matched by its Plex machine identifier.

**Curation**

- FR-7: Settings lists every show in every TV library (poster, title, episode count), alphabetical.
- FR-8: Owner toggles a star per show. Starred show rating keys persist locally.
- FR-9: Show a count of starred shows. Picker shows an empty state linking to Settings when none are starred.

**Selection**

- FR-10: "Surprise me" picks a starred show uniformly at random, excluding the show played last night when two or more are starred.
- FR-11: Within the chosen show, the next episode is a random pick from episodes the Night TV user has not watched (viewCount = 0), across all seasons, excluding specials (season 0).
- FR-12: When the show has no unwatched episodes left, pick randomly from all episodes of that show, avoiding any of the last 20 played this session.
- FR-13: Never play the same episode twice in one session.

**Playback**

- FR-14: Play full screen with AVPlayer. Pre-fetch the next episode's stream URL when the current one has 60 seconds left.
- FR-15: Skip intro: on reaching an intro marker's start, seek to its end.
- FR-16: Skip credits: on reaching a credits marker's start, advance to the next episode. With no credits marker, advance at end of file.
- FR-17: Continue indefinitely. Disable the idle timer while playing so the Apple TV does not sleep or show the screensaver.
- FR-18: Report progress to Plex every 10 seconds (timeline). Mark the episode watched for Night TV when it is skipped to credits or finishes.
- FR-19: Playback errors on one episode log it and move to the next pick; stop with an error screen after 3 consecutive failures.

**Dimming**

- FR-20: A black overlay above the video with opacity 0 to 80% in 10% steps, default 40%.
- FR-21: Adjust with up/down swipes during playback. Show a small level indicator for 2 seconds, then hide it.
- FR-22: Persist the dim level between sessions.

**Now playing info**

- FR-23: On episode start, show show title, SxxEyy, and episode title in the lower corner for 5 seconds, drawn under the dim overlay so it dims with the picture.

## Screens and UX

Four screens, dark theme throughout (near-black backgrounds, muted text) because the app runs in a dark bedroom. No bright white surfaces anywhere.

| Screen | Contents | Remote behavior |
| --- | --- | --- |
| Sign in | Large PIN code, "plex.tv/link" instruction, spinner while polling | Back exits app |
| Picker (home) | Large "Surprise me" tile, then a poster grid of starred shows; gear icon top right | Focus lands on "Surprise me"; Select plays; gear opens Settings |
| Player | Full-screen video, dim overlay, transient now-playing label, transient dim level | Swipe up/down = dim level; Play/Pause toggles; Menu returns to Picker |
| Settings | Plex user, server URL, "Sleep shows" list with star toggles and counts, sign out | Select toggles star; Menu returns to Picker |

- Use native SwiftUI tvOS focus effects; no custom focus engine.
- Do not use the AVPlayerViewController transport bar overlay by default; it is bright. Use a custom player view (AVPlayerLayer) with the overlays above it.
- Posters load from Plex /photo/:/transcode at 300x450 and cache in memory.

## Plex API integration

Use plain URLSession against the Plex HTTP API with `Accept: application/json`; no third-party Plex SDK. Every request carries the standard client headers below. Endpoints are from the community-documented Plex API; Claude Code should verify each one against a live server during build and adjust.

**Required headers on every request**

- `X-Plex-Client-Identifier`: a UUID generated once and stored in UserDefaults
- `X-Plex-Product`: Night TV
- `X-Plex-Version`: app version
- `X-Plex-Platform`: tvOS, `X-Plex-Device-Name`: Apple TV name
- `X-Plex-Token`: the relevant token (account, home user, or server access token)

**Endpoints**

| Purpose | Request | Notes |
| --- | --- | --- |
| Create PIN | POST https://plex.tv/api/v2/pins | Returns `id` and 4-character `code`; show the code |
| Poll PIN | GET https://plex.tv/api/v2/pins/{id} | Poll every 2 s up to 10 min until `authToken` is set |
| List home users | GET https://plex.tv/api/v2/home/users | Account token; returns `uuid`, `title`, `protected` |
| Switch user | POST https://plex.tv/api/v2/home/users/{uuid}/switch | Optional `pin`; returns that user's `authToken` |
| Find servers | GET https://plex.tv/api/v2/resources?includeHttps=1&includeRelay=0 | Home user token; take the server's `accessToken` and `connections` (prefer `local: true`) |
| TV libraries | GET {server}/library/sections | Filter `type == "show"` |
| All shows | GET {server}/library/sections/{id}/all?type=2 | Title, `ratingKey`, `thumb`, `leafCount` |
| All episodes of a show | GET {server}/library/metadata/{showKey}/allLeaves | Each has `ratingKey`, `parentIndex` (season), `index`, `viewCount`, `Media/Part` |
| Episode with markers | GET {server}/library/metadata/{episodeKey}?includeMarkers=1 | `Marker` items with `type` intro or credits, `startTimeOffset`, `endTimeOffset` in ms |
| Stream (HLS) | GET {server}/video/:/transcode/universal/start.m3u8 | See Stream URL below |
| Progress | GET {server}/:/timeline?ratingKey=&key=/library/metadata/{key}&state=playing&time=&duration= | Every 10 s; state paused/stopped on change |
| Mark watched | GET {server}/:/scrobble?identifier=com.plexapp.plugins.library&key={ratingKey} | On credits skip or end of file |
| Poster | GET {server}/photo/:/transcode?url={thumb}&width=300&height=450 | Cache in memory |

**Stream URL (important)**

AVPlayer cannot play MKV files directly, and most Plex TV libraries contain MKV. Do not direct-play the file part. Request an HLS stream from Plex's universal transcoder with direct stream enabled, so Plex remuxes the container to HLS and copies the video untouched (low CPU on the server):

`{server}/video/:/transcode/universal/start.m3u8?path=/library/metadata/{key}&protocol=hls&directPlay=0&directStream=1&directStreamAudio=1&videoResolution=1920x1080&maxVideoBitrate=20000&session={uuid}&X-Plex-Token={token}` plus the client headers as query parameters.

- Generate a new `session` UUID per episode. Call `{server}/video/:/transcode/universal/stop?session={uuid}` when leaving an episode.
- Send a tvOS client profile (`X-Plex-Client-Profile-Extra`) declaring H.264 and HEVC video and AAC, AC3, EAC3 audio support so Plex copies rather than transcodes. Claude Code should test and tune this against real files.

## Technical architecture

SwiftUI app, tvOS 18 minimum, Swift 6 with strict concurrency, Xcode 16 or later. No third-party dependencies.

**Project structure**

```
NightTV/
  App/NightTVApp.swift            app entry, routes Sign in / Picker
  Plex/PlexClient.swift           URLSession wrapper, headers, JSON decoding
  Plex/PlexAuth.swift             PIN flow, home user switch, resources
  Plex/PlexModels.swift           Codable: Show, Episode, Marker, Resource
  Core/EpisodePicker.swift        pure selection logic (FR-10 to FR-13)
  Core/SessionState.swift         played-this-session set, last show
  Core/Settings.swift             starred shows, dim level, server URL
  Core/Keychain.swift             token storage
  Player/PlayerController.swift   AVPlayer, marker observers, prefetch, reporting
  Player/PlayerView.swift         AVPlayerLayer + dim + labels + gestures
  UI/SignInView.swift
  UI/PickerView.swift
  UI/SettingsView.swift
NightTVTests/
  EpisodePickerTests.swift
  PlexModelsDecodingTests.swift   decode saved JSON fixtures
```

**Key decisions**

- `EpisodePicker` is pure (input: episodes, played set, last show; output: next episode) with an injectable random generator, so it is fully unit tested.
- `PlayerController` uses `addBoundaryTimeObserver` at marker start times for intro and credits skips, and `addPeriodicTimeObserver` every 10 s for timeline reporting.
- Next episode is resolved and its AVPlayerItem built 60 s before the switch point, then swapped in with `replaceCurrentItem`.
- `UIApplication.shared.isIdleTimerDisabled = true` while the Player screen is visible.
- Persistence: tokens in Keychain; starred rating keys, dim level, server URI, last-played show key, client identifier in UserDefaults.
- Allow local HTTP: add `NSAppTransportSecurity` with `NSAllowsLocalNetworking = true` so http://192.168.x.x works.

## Edge cases and error handling

| Situation | Behavior |
| --- | --- |
| No shows starred | Picker shows "Pick your sleep shows" and a button to Settings |
| Server unreachable at launch | Retry 3 times over 15 s, then show the error with Retry and Settings |
| Server drops mid-episode | Pause, retry the stream every 30 s for 10 min, then show a dim error screen (never a bright one) |
| Episode fails to load | Skip it, add it to the played set, pick the next (FR-19) |
| Show has 1 episode or all were played this session | Pick a different starred show and continue |
| Only one show starred | "Exclude last night's show" rule is ignored |
| No intro or credits markers | Play the full episode; advance at end of file |
| Credits marker is the last few seconds only | Still honored; no special case |
| Night TV token revoked or user removed | Return to user selection, keep starred shows |
| Night TV user is PIN protected | Ask for the PIN at switch time; store the resulting token, do not store the PIN |
| Apple TV wakes after being off | App resumes on the Picker, not mid-episode |

## Acceptance criteria

- [ ] Fresh install to first episode playing in under 3 minutes, including PIN sign-in and starring shows
- [ ] Nightly path: app open to video in 2 presses or fewer, video starting within 5 s on the LAN
- [ ] Plays at least 8 hours unattended without stopping, the screensaver, or Apple TV sleep
- [ ] No episode repeats within one session; unwatched episodes play before watched ones
- [ ] Owner's own Plex account shows no change in watch state after a night of use; Night TV's does
- [ ] Intros skipped and credits trigger the next episode on episodes that have Plex markers
- [ ] MKV episodes play through the HLS direct-stream path without full video transcoding (check Plex dashboard)
- [ ] Dim level changes with a swipe and is restored the next night
- [ ] No bright full-screen UI appears during playback, errors included
- [ ] EpisodePicker unit tests pass, covering empty, all-watched, single-show, and no-repeat cases

## Build plan and install

**Build order for Claude Code** (each phase runs on the Apple TV simulator before moving on)

1. Project scaffold, PlexClient with headers, PIN sign-in, user switch, server discovery. Save real JSON responses as test fixtures.
2. Settings screen: TV library list with stars, persistence.
3. EpisodePicker with unit tests.
4. Player: HLS stream URL, AVPlayerLayer playback, continuous next-episode, idle timer off.
5. Markers (intro and credits skip), timeline and scrobble reporting.
6. Dim overlay, now-playing label, Picker polish, error screens.
7. Install on the real Apple TV and run one full night.

**Install with a free Apple ID**

1. Mac and Apple TV on the same network. On the Apple TV: Settings > Remotes and Devices > Remote App and Devices.
2. In Xcode: Window > Devices and Simulators, pair the Apple TV with the code shown.
3. Set Signing Team to your Personal Team, use a unique bundle ID (e.g. com.vollmer.nighttv).
4. Run to the Apple TV. The install expires after 7 days; re-run from Xcode to renew.

**Open questions**

- Does the Plex account have Plex Home with a "Night TV" managed user created yet, and does the current Plex plan allow it?
- Do the sleep shows have intro and credits markers generated? (Plex server setting: Generate intro and credits markers.)
- Should the Night TV user be restricted to only the TV library in Plex sharing settings?
