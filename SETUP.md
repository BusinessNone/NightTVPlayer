# Run Night TV on your Apple TV (or iPhone)

All the code is in this repo. The Mac only builds it and installs it. Plan on about 10 minutes the first time.

## What you need

- A Mac with **Xcode 16 or later** (free from the Mac App Store)
- Your **Apple ID** (a free account works)
- The Apple TV and the Mac on the **same network**
- In Plex: a Plex Home with a managed user named **Night TV**, and intro/credits markers turned on
  (Plex server Settings > Library > "Generate intro video markers" and "Generate credits video markers")

## 1. Get the code

```sh
git clone https://github.com/BusinessNone/NightTVPlayer.git
open NightTVPlayer/NightTV.xcodeproj
```

Or, in GitHub Desktop, clone the repo and double-click `NightTV.xcodeproj`.

## 2. Sign with your Apple ID (one time)

1. Xcode > Settings > Accounts > **+** > Apple ID, and sign in.
2. In the project navigator, click **NightTV** (blue icon) > target **NightTV** > **Signing & Capabilities**.
3. Set **Team** to "Your Name (Personal Team)".
4. If Xcode reports that the bundle ID is taken, change `com.vollmer.nighttv` to something unique, for example `com.vollmer.nighttv2`.

## 3. Pair the Apple TV (one time)

1. On the Apple TV, open Settings > Remotes and Devices > **Remote App and Devices**.
2. On the Mac, open Xcode > Window > **Devices and Simulators**. The Apple TV appears under Discovered. Click **Pair** and type the code shown on the TV.

## 4. Run

1. In the Xcode toolbar, choose the scheme **NightTV** and your **Apple TV** as the destination.
2. Press **Run** (⌘R). The first install takes a minute or two.

To try it without the TV, choose an **Apple TV simulator** as the destination instead.

## First launch on the TV

1. A 4-character code appears. On your phone, go to **plex.tv/link** and enter it.
2. Pick the **Night TV** user (enter its PIN if it has one).
3. Settings opens with your TV libraries. Star your sleep shows, then press **Menu**.
4. From then on: open the app and press **Select**.

## Every 7 days

Apps installed with a free Apple ID expire after 7 days. Plug in (or wake) the Mac, open the project and press **Run** again. Your sign-in and starred shows are kept.

## Remote controls during playback

| Remote | Action |
| --- | --- |
| Swipe down / up | Darker / brighter (shows the level for 2 s) |
| Play/Pause | Pause or resume |
| Menu (Back) | Return to the show picker |

## iPhone and iPad

The same project also builds for iPhone and iPad.

1. On the phone: Settings > Privacy & Security > **Developer Mode** > on (the phone restarts). Connect it to the Mac with a cable the first time and tap **Trust**.
2. In Xcode, choose your **iPhone** as the destination and press **Run**. Signing uses the same Personal Team as above, and the install also expires after 7 days.
3. The first time it connects to Plex, allow **Local Network** access when asked.
4. Sign in the same way. On the phone you can tap **Open plex.tv/link** or **Copy code**.

| Touch | Action |
| --- | --- |
| Drag down / up | Darker / brighter (shows the level for 2 s) |
| Tap | Shows dim back and play/pause buttons for 4 s |
| Lock the phone or leave the app | Playback stops; the app reopens on the show picker |

The screen stays on while a show is playing. Sound plays even with the silent switch on.

## If something goes wrong

| Symptom | Fix |
| --- | --- |
| "Can't reach Gallifrey" | Check that Gallifrey is running and shared with the Night TV user. Leave the server URL in Settings blank, or set it to `http://192.168.10.10:32400` |
| No Night TV user listed | Create it in Plex (Settings > Plex Home > Add managed user), then choose Switch user |
| Intros not skipped | Turn on marker generation in Plex and let it finish analyzing |
| Plex dashboard shows "Transcode (video)" | Note the file's codec and tell Claude, so the client profile can be tuned |
| Build fails with a signing error | Repeat step 2 and make sure a Team is selected |
