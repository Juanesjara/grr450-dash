# Music control + Now Playing — research & design

Question: can the dash joystick control music, and can we show what's playing
(title/artist/album) on the dash and in a phone sheet, like CarPlay's Now Playing?

## Short answer

- **Show on dash: yes (Apple Music / own library).** The K1G protocol already has a
  media card (`05 0D`: `title\0album\0artist`, 20 chars/field) and Cairn's
  `DashSession` already sends it at 1 Hz — but **nothing was feeding it**.
  The missing piece is a provider that reads the system player.
- **Control from dash joystick: yes for Apple Music.** Button events arrive over
  UDP :2002 (`09 00 0001 XX`); the app translates them into
  `MPMusicPlayerController.systemMusicPlayer` play/pause/skip/volume calls.
  This is exactly what TripperDash++ does in production on the same dash.
- **Spotify: supported via Spotify's official iOS App Remote SDK** (implemented,
  see below). The user authorizes once inside our app; we then subscribe to player
  state and send transport commands to the Spotify app. No public system API can
  do this — the SDK is the documented path.
- **YouTube Music: not supported.** Google publishes no iOS SDK/API for reading or
  controlling playback in the official YTM app. Unofficial InnerTube clients exist
  (they scrape the web client's private endpoints/cookies) — fragile and against
  YouTube's terms for a shipped app, so we don't integrate them. YTM audio still
  plays via headset; it just can't be shown/driven on the dash.

## iOS API facts

| API | What it can do here | Limits |
|---|---|---|
| `MPMusicPlayerController.systemMusicPlayer` | Read Music-app now-playing item (title/album/artist/artwork/duration), playback state; play/pause/next/previous/volume | Apple Music + user's own library only. Does not see Spotify etc. |
| `MPNowPlayingInfoCenter.default()` | Publish *our own* app's playback | Read returns our own (empty) info, never other apps' |
| `MPRemoteCommandCenter.shared()` | Receive lock-screen/accessory commands | Only fires when our app is the Now Playing app — not a way to send commands to other apps |

## Dash-side protocol facts

- Media card: TLV `05 0D`, value = `title NUL album NUL artist`, each field
  truncated to 20 chars (`DashCommands.nowPlaying` in Cairn, already implemented).
- Flags around the card (0x55 yes / 0xAA no): `05 17` music on, `05 19` playing,
  `05 58` has cover. The initial burst sends `05 17 = AA`, so without the flag the
  dash's music menu stays empty. Cover: `05 40`, 75x75 JPEG in 1000-byte slices
  (`DashCommands.albumArt`). Text is Latin-1. Layouts learned from REau. Text and
  cover show on our Guerrilla 450 (2026-12-19).
- `DashSession.updateNowPlaying(_:)` + the 1 Hz loop send all of it; a nil card
  sends `05 17 = AA`.
- Joystick: `09 00 0001 XX` on UDP :2002, echoed back with a `06 80` ack.
  - better-dash (Python, on-bike captures): `0x13`=RIGHT, `0x14`=LEFT,
    `0x15`=DOWN, `0x18`=CLICK. Sent over the projected video.
  - Inside the dash's music menu: `0x05` click, `0x06` up, `0x07` down, `0x09` right,
    `0x0A` left (codes seen on our Guerrilla 450, 2026-12-19; meanings from REau).
  - Cairn/OpenDash (Android port): zoom codes `0x05/0x09` in, `0x06/0x0A` out — **unverified on iOS/bike**.
  - Stock RE app on its own music screen: LEFT/RIGHT = prev/next track,
    UP/DOWN = volume (per owner reviews). Exact UP/DOWN/CLICK codes still need
    an on-bike capture — every code is logged (`DiagnosticsLog`) so we can map them.

## Spotify setup (one-time, user side)

1. Install Spotify, log in, start playing something (App Remote needs music
   playing to connect — iOS suspends the idle Spotify app).
2. Register an app at developer.spotify.com/dashboard → get **Client ID** →
   put it in Info.plist `SpotifyClientID`. Whitelist Redirect URI:
   `guerrilladash://callback` (already the URL scheme in our Info.plist).
3. In our app → Now Playing sheet → **Connect Spotify** → authorize.
   Premium is required by Spotify to play tracks on demand by URI; reading state
   and controlling current playback is the App Remote path used here.

Implementation: `SpotifyNowPlayingProvider` (SPTAppRemote + SPTSessionManager,
SDK 1.2.5 via SPM; subscribe to player state, `getPlayerState`, play/pause/
skip via `playerAPI`). `MusicNowPlayingController` merges Spotify + Apple
providers (Spotify wins when it has a track) and is what the dash session and
sheet consume. Volume remains system-volume only (Spotify exposes no volume API).

## Design (implemented)

```
MPMusicPlayerController.systemMusicPlayer
  └─ NowPlayingProvider (ObservableObject, notifications: item/playback/volume)
       ├─ @Published track ──> DashController ──> session.updateNowPlaying() ──> dash 05 0D card
       ├─ transport/volume APIs ── new player calls
       └─ NowPlayingSheet (SwiftUI) — phone-side sheet: artwork, title/artist/album,
                                      progress, play/pause/next/prev, volume slider

Dash joystick ──> DashSession.onButton ──> DashController.handleButton
  ├─ navigating: zoom in/out (existing behaviour)
  └─ otherwise:  MediaCommandRouter.buttonCode -> .next/.previous/.togglePlayPause/.volumeUp/.volumeDown
                 -> NowPlayingProvider transport calls
```

Mode rule is a first approximation: while navigating the joystick zooms the map;
when idle (dash's own music screen) it drives transport. Refine after on-bike capture.

## Known gaps / next on-bike captures

1. Confirm btn codes for UP/DOWN/CLICK *on the dash music screen* (log + press each).
2. Confirm volume steps are audible through the headset. Implementation note:
   `MPMusicPlayerController.volume` is unavailable on iOS, so volume writes go
   through the `MPVolumeView` system slider (`NowPlayingProvider.setSystemVolume`),
   which needs an `MPVolumeView` in the hierarchy — the sheet embeds a hidden one.
   Dash-button volume while the sheet is closed may therefore no-op until verified.
3. Spotify on-bike: verify connect requires music already playing, and that
   player-state subscription keeps updating with the screen off (App Remote
   disconnects on background by Spotify's guidance — we rely on the location
   background mode; verify on device).
4. YouTube Music: accepted limitation (no official API).
