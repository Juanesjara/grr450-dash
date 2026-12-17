# 40NM40BHP (GRR450 Dash)

**CarPlay-style navigation + music on the stock TFT dash of the Royal Enfield
Guerrilla 450 (and Himalayan 450 / Bear 650) — from your iPhone, screen off.**

The big round Tripper Dash (K1G) is a capable 526×300 H.264 display, but the
factory Royal Enfield app only pushes a low-fps arrow view and dies when you
lock the phone. This project renders a real turn-by-turn map **off-screen** on
the iPhone, hardware-encodes it (VideoToolbox H.264), and streams it to the
dash over the bike's own Wi-Fi (RTP/UDP), with the K1G control plane
(RSA-1024 + AES-256 handshake) over UDP — no extra hardware, phone stays in
your pocket with the screen off.

> Independent community project. Not affiliated with, endorsed by, or
> supported by Royal Enfield / Eicher Motors. Display-only link: it streams
> video to the dash and reads joystick input; it never touches the ECU,
> engine, or brakes. Use at your own risk; firmware updates may change the
> protocol (baseline: dash fw 11.63).

## Features

- **Live navigation on the stock dash** — MapLibre basemap rendered off-screen,
  OSRM routing, turn-by-turn with distance/ETA, off-route rerouting, voice
  guidance, joystick zoom.
- **Music: Now Playing on the dash + joystick transport** — title/artist/album
  shown on the dash media card; joystick play/pause/next/previous.
  - Apple Music: via `MPMusicPlayerController.systemMusicPlayer`.
  - **Spotify**: via the official Spotify iOS App Remote SDK (one-time
    authorization inside the app). See [MUSIC.md](MUSIC.md).
  - YouTube Music: not supported — Google publishes no iOS API for it; its
    audio still plays through your headset, it just can't be shown/controlled.
- **Phone-side Now Playing sheet** — artwork, progress, transport + volume.
- **Idle wallpapers** projected to the dash, **Garage / Fuel / Expenses /
  Rides** tracking, ride history.

## How it works

```
Destination (MapKit search) ─▶ route (OSRM) ─▶ off-screen render (MapLibre)
                                                    │
                                          VideoToolbox H.264
                                                    │
                                          RTP over UDP :5000 ─▶ Tripper Dash
K1G control plane: UDP :2000 / :2002 · RSA-1024 + AES-256 auth · 1 Hz heartbeats
Music: Spotify App Remote / system player ─▶ media card (05 0D) ─▶ dash
```

iOS has no equivalent of Android's hidden-virtual-display capture, so — unlike
Android mirrors — the map is rendered by us, off-screen, at 526×300. That's
also why it works with the phone locked (CoreLocation background mode).

## Build & run (free Apple ID works)

```sh
brew install xcodegen
cd Cairn
xcodegen generate
open Cairn.xcodeproj
```

1. Xcode → Settings → Accounts → add your Apple ID (free Personal Team).
2. Cairn target → Signing & Capabilities → Automatically manage signing, select your team.
3. Run on a real iPhone (the dash link needs real Wi-Fi; the simulator only
   runs the standalone features). Trust the developer profile on the phone
   after first install. Free-team apps expire after 7 days — just re-run ⌘R.

**On the bike:** dash to *Digital* screen mode, enable Tripper Wi-Fi
(SSID `RE_…`, password `12345678`), join it manually in iOS Settings (the
bike Wi-Fi has no internet — cellular runs in parallel for maps/routing),
then in the app enter the **exact SSID** and tap **Connect + authenticate**.

**Spotify (optional):** register an app at developer.spotify.com, put the
Client ID in `SpotifyClientID` (`Cairn/Cairn/Resources/Info.plist`), whitelist
redirect URI `guerrilladash://callback`, start playback in Spotify, then
Connect Spotify from the Now Playing sheet. Details in [MUSIC.md](MUSIC.md).

## Project layout

```
README.md / IDEA.md / MUSIC.md / OWN_BUILD_NOTES.md   (design docs)
Cairn/            the iOS app (Swift/SwiftUI, XcodeGen project.yml)
  Cairn/App       screens (Dash, Navigate, Now Playing sheet, Garage, ...)
  Cairn/Dash      K1G link layer: protocol, auth, VideoToolbox encoder, RTP
  Cairn/Nav       OSRM routing, nav engine, voice, location
  Cairn/Media     Apple Music + Spotify providers, joystick→transport router
  Cairn/Graphics, Background, Data, Wallpaper
  CairnTests      unit tests (protocol, RTP, media)
```

## Status

In development. Builds clean with **23 unit tests passing**; on-bike
validation is the next gate (test-pattern → screen-off stream → full ride →
joystick/music capture). See [IDEA.md](IDEA.md) and [MUSIC.md](MUSIC.md).

## Credits & license

Based on **[Cairn](https://github.com/ashifkhn/Cairn)** (Apache-2.0) by
ashifkhn, a Swift port of the Android OpenDash / NorthStar projects;
dash-protocol details cross-checked against
[kolaCZek/better-dash](https://github.com/kolaCZek/better-dash) (Apache-2.0).
Original upstream license/notice preserved in `Cairn/LICENSE` and
`Cairn/NOTICE`; this fork is distributed under Apache-2.0 (see `LICENSE`).
Map data © OpenStreetMap contributors. Spotify playback via the official
SpotifyiOS SDK; Spotify trademarks belong to Spotify AB.
