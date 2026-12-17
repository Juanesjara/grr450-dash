# Guerrilla 450 CarPlay-style Dash — Idea (PARKED)

**Status: resumed 2026-12-17.** Active code lives in `Cairn/` (promoted from the parked
reference clone). Music/Now Playing work: see `MUSIC.md`.

Goal: an iPhone app that projects a CarPlay-style navigation UI onto the
Royal Enfield Guerrilla 450's stock 4" Tripper TFT dash — no extra bolt-on screen.

## Why not port the Android app directly?

Android's Dash Nav works by putting Google Maps on a hidden virtual display
(Shizuku) and capturing it. iOS has no such API and cannot mirror another app.
The iOS approach renders its **own** map off-screen instead:

```
Destination (MapKit search) -> OSRM route
  -> off-screen render 526x300 (MapLibre / CoreGraphics)
  -> VideoToolbox H.264 hardware encode
  -> RTP packetizer -> UDP :5000 -> dash (192.168.1.1)

Control plane in parallel:
  UDP :2000 send / :2002 receive
  RSA-1024 + AES-256 handshake (exact dash SSID inside encrypted session key)
  -> nav mode, heartbeats, joystick events back to phone

Keep-alive with screen off: CoreLocation "Always" background mode
```

## Decisions made

- **Base/reference:** Cairn (Apache-2.0 Swift iOS port of Android OpenDash/NorthStar),
  parked pristine at `reference/Cairn/`. Protocol cross-checked against
  kolaCZek/better-dash (Python reference implementation).
- **Not** based on TripperDash++ — its license is PolyForm Noncommercial,
  so no copying it into a product/App Store build.
- **Scope:** keep the full Cairn feature set (nav, voice guidance, idle wallpapers,
  garage/fuel/expenses, ride history) — trim/rebrand later if wanted.
- **Signing:** free Personal Team Apple ID for now.
  - No Hotspot entitlement -> join bike `RE_...` Wi-Fi manually in iOS Settings
    (password `12345678`), type SSID in-app.
  - No Multicast entitlement -> unicast control to `192.168.1.1:2000`.
  - Caveat: free provisioning expires every 7 days.
- Bundle ID placeholder used earlier: `com.adwaiy.guerrilladash` (not applied to parked reference).

## Intended project structure (this folder)

```
guerrilla450-carplay/
├── IDEA.md            <- this file
├── OWN_BUILD_NOTES.md <- earlier build/validation notes from the Cairn clone
├── App/               <- SwiftUI screens (Dash, Nav, Garage, Wallpaper, Settings)
├── Dash/
│   ├── Protocol/      <- K1G packets, commands, auth handshake
│   ├── Video/         <- VideoToolbox encoder, NAL processing, RTP packetizer
│   └── WiFi/          <- join RE_ network, interface binding
├── Nav/               <- routing (OSRM), nav engine, voice, location
├── Graphics/          <- 526x300 off-screen frame rendering
├── Background/        <- screen-off keep-alive
├── Media/             <- call / now-playing observation
├── Data/              <- garage, fuel, expenses, rides, reminders
├── Wallpaper/         <- idle dash wallpaper projection
├── Resources/         <- Info.plist, entitlements, assets
├── Tests/
└── reference/         <- (empty; the Cairn clone was promoted to ../Cairn when work resumed)
```

## Validation gates when resumed (in order)

1. Static test pattern appears on the TFT after auth.
2. Stream survives phone locked/screen-off for 10+ minutes.
3. Joystick buttons + maneuver glyphs captured on a real bike (fw 11.63 baseline).
4. Full guided ride: live map, voice, reroute.

## Safety

Display-only link (video to dash, joystick input back). Never touches ECU/engine/brakes.
Unofficial, not affiliated with Royal Enfield. Firmware updates may change the protocol.
