# Our Guerrilla 450 iPhone Dash App — Build & Validation Notes

Fork of [Cairn](https://github.com/ashifkhn/Cairn) (Apache-2.0), itself a Swift port of the
Android OpenDash/NorthStar projects. Protocol byte-layouts cross-checked against
[kolaCZek/better-dash](https://github.com/kolaCZek/better-dash) (Python reference).

**Decisions (2026-12-17):** keep the full Cairn feature set (navigation, idle wallpapers,
garage/fuel/expenses, rides); sign with a **free Personal Team** Apple ID — no paid
Developer Program. Bundle ID: `com.adwaiy.guerrilladash`.

## Why this isn't "Android Dash Nav on iOS"

Android's Dash Nav uses Shizuku to put Google Maps on a hidden virtual display and captures it.
iOS has no equivalent API and no public way to mirror another app. The iOS approach instead
**renders its own map off-screen** (MapLibre + CoreGraphics into a 526×300 frame), hardware-encodes
it with VideoToolbox (H.264 baseline), packetizes it as RTP (FU-A), and sends it over UDP to the
dash — while the K1G control plane (RSA-1024 + AES-256 auth, heartbeats, joystick events) runs
over UDP :2000/:2002. Routing via OSRM, search via MapKit. CoreLocation "Always" background mode
keeps the stream alive with the screen off.

```
Destination (MapKit) -> OSRM route -> off-screen render 526x300 (MapLibre/CoreGraphics)
  -> VideoToolbox H.264 -> RTP/UDP :5000 -> 192.168.1.1 (Tripper dash)
K1G control: UDP :2000 (send) / :2002 (receive), RSA-1024 + AES-256 handshake
```

## Free-account constraints (by design — already handled in Cairn)

- **No Hotspot Configuration entitlement:** join the bike's `RE_…` Wi-Fi manually in
  iOS Settings (password `12345678`), then type the exact SSID in the app's Dash tab.
- **No Multicast entitlement:** control uses **unicast** to `192.168.1.1:2000` instead of broadcast.
- Personal Team signing: 7-day provisioning expiry — reinstall from Xcode weekly, or enroll
  in the paid program later for auto-join + broadcast.

## Build (verified 2026-12-17: Xcode 26.4, BUILD SUCCEEDED, 16 unit tests pass)

```sh
brew install xcodegen           # already installed here
xcodegen generate               # regenerates Cairn.xcodeproj from project.yml
open Cairn.xcodeproj
# Target Cairn -> Signing & Capabilities -> Automatically manage signing,
# Team = your Personal Team. Run on a real iPhone (simulator has no dash link).
```

Simulator quick-check without a device:

```sh
xcodebuild -project Cairn.xcodeproj -scheme Cairn \
  -destination 'generic/platform=iOS Simulator' build CODE_SIGNING_ALLOWED=NO
```

## On-bike validation gates (in order — do not skip)

1. **Static frame first:** Dash tab -> Connect + authenticate (SSID must match exactly; it is
   inside the encrypted session key). Confirm auth OK and a test pattern appears on the TFT.
2. **Screen-off test:** lock the phone, confirm the stream survives 10+ minutes (Phase 1 risk #1).
3. **Joystick + maneuver glyphs:** README notes these still need on-bike capture on fw 11.63 —
   exercise LEFT/RIGHT/DOWN/CLICK and every turn type, check `DiagnosticsLog` output.
4. **Full ride:** route -> live dash map -> voice guidance -> reroute when off-route.

Dash must be in **Digital** screen mode (Appearance -> Screen Type -> Digital) with Tripper
Wi-Fi enabled; the dash shows the SSID on its pairing screen.

## Safety / scope

Display-only link: streams video to the dash and reads joystick input. It never touches the
ECU, engine, or brakes. Unofficial and not affiliated with Royal Enfield. Use at your own risk;
firmware updates may change the protocol (baseline validated on fw 11.63).

Plan your route stopped; glance at the dash, not the phone, while riding.
