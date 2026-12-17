# UI/UX Audit — 40NM40BHP (internal project: Cairn)

**Scope:** `Cairn/Cairn/App/` — `CairnApp.swift` (23 lines), `AppAppearance.swift` (26),
`RootView.swift` (146), `NavView.swift` (90), `NowPlayingSheet.swift` (136),
`WallpaperView.swift` (130), `ExpensesView.swift` (94), `StandaloneScreens.swift` (298).
943 lines total. Audit only — no source was modified.

**Method:** full read of every view; grep sweeps for hardcoded colors, fixed font sizes,
`accessibility*` modifiers, destructive actions, timers, and empty/error states across
`Cairn/Cairn/App/`. Cross-checked against Apple HIG essentials (Tab Bars, Accessibility,
60-pt glove/riding adaptations are app-specific inference, not HIG — flagged as such).
Severity reflects the actual primary use case: **rider glances at the bike TFT while riding;
phone pocketed/locked; phone UI is used parked, with gloves, often in bright sun or at night.**

---

## Executive summary — top 5 issues

1. **10 tabs overflow the tab bar, and two of them are developer tools.**
   `RootView.swift:5-26` declares ten `TabView` children. iOS displays five tabs and
   pushes the rest into "More". `KeepAliveView` (a "Phase 1a spike", `RootView.swift:103`)
   and `LogsView` (`RootView.swift:133-146`) occupy prime navigation space, while the
   rider-facing **Settings** (where the new appearance picker lives,
   `StandaloneScreens.swift:255-298`) sits 9th — effectively buried. Violates HIG:
   *"A tab bar should contain no more than five items"* and top-level screens must not
   expose internal/debug destinations to users.

2. **First-run connection is a 4-step manual procedure with no state feedback, and the
   automated join code already in the repo is never wired into the UI.**
   `DashControlView` (`RootView.swift:43-72`) tells the rider to leave the app, join
   `RE_` Wi-Fi in Settings (password `12345678`), come back, and *type the exact SSID by
   hand* — then shows the raw enum string (`controller.connState.rawValue`,
   `RootView.swift:67`). All four "Step" sections are always visible simultaneously;
   Step 1 never becomes a checkmark when connected. Meanwhile
   `Dash/DashWiFiManager.swift` implements `NEHotspotConfiguration` prefix-join
   (`DashWiFiManager.swift:19-40`) but has **zero call sites** in the app (grep: the only
   match for `DashWiFiManager` is its own declaration). The user does manually what the
   code could do in one tap.

3. **No riding-safety gating anywhere.** While `controller.nav.isNavigating` is true,
   `NavView` still presents a text-search form (`NavView.swift:16-35`), a segmented
   voice-mode picker (`NavView.swift:44-48`), and full `Form` chrome. Tapping any search
   result starts guidance immediately with no route preview or confirmation
   (`NavView.swift:23-33, 79-82`). There is no parked/moving distinction, no large-type
   "riding" presentation, and no confirmation on Stop navigation
   (`NavView.swift:50`, destructive role but no dialog). On a motorcycle this is the
   single highest-risk UX pattern in the app: the most complex, text-heavy screen is
   fully interactive at exactly the moment attention is scarcest.

4. **Destructive actions are immediate and irreversible; invalid input silently saves as 0.**
   Every delete path fires instantly with no confirmation and no Undo:
   expenses `ExpensesView.swift:48-51`, maintenance `StandaloneScreens.swift:47-50`,
   fuel `StandaloneScreens.swift:188-191`, wallpaper `WallpaperView.swift:27-29`.
   Conversely, every add-form saves `Double(text) ?? 0` on parse failure
   (`ExpensesView.swift:87`, `StandaloneScreens.swift:152, 220-222`) and only disables
   Save for the *empty* case (`ExpensesView.swift:89`, `StandaloneScreens.swift:224`) —
   so "abc" or a locale decimal comma becomes a ₹0 / 0 km record that then corrupts
   mileage and service-due calculations downstream.

5. **Accessibility is effectively absent: exactly one `accessibilityLabel` in 943 lines.**
   Grep finds a single hit — `NowPlayingSheet.swift:128`, and it is applied to the
   containing `HStack`, not the `Slider`, so VoiceOver behaviour is undefined at best.
   Transport controls have no labels (`NowPlayingSheet.swift:106-120`), icon-only `+`
   toolbar buttons in three screens have no labels (`ExpensesView.swift:55`,
   `StandaloneScreens.swift:54, 195`), essential warnings are `.caption2` in
   orange/red only (`StandaloneScreens.swift:42, 67-70`), and two glyphs are pinned at
   fixed sizes that ignore Dynamic Type (`NowPlayingSheet.swift:92, 113`).
   HIG minimum: 44×44 pt targets, Dynamic Type support, non-color-only status,
   meaningful labels for every control.

### What is already right (keep)

- **Dark mode mechanism is correct.** `@AppStorage("appAppearance")` +
  `.preferredColorScheme(AppAppearance(... )?.colorScheme)` (`CairnApp.swift:5, 20`);
  `system` maps to `nil` (`AppAppearance.swift:19-25`) — exactly the Apple-recommended
  pattern. Most surfaces use semantic colors (`.secondary`, `.primary`, system
  `Form`/`List` backgrounds), so light/dark mostly "just works". The flaws are in
  *status* colors only (see P1-6).
- Numbered steps in `DashControlView` are a good onboarding *concept* — they just need
  real state progression.
- `NowPlayingSheet.swift:42-44` honestly explains why YouTube Music can't appear —
  good expectation-setting copy, rare in this codebase.
- Segmented pickers for Appearance (`StandaloneScreens.swift:262-267`), expense range
  (`ExpensesView.swift:12-15`), wallpaper fit (`WallpaperView.swift:34-36`) are idiomatic.

---

## Prioritised fix list

### P0 — Safety / blockers

**P0-1 · Tab bar overflow; dev screens shipped as top-level tabs**
`RootView.swift:5-26`. Evidence: 10 tabs; iOS truncates at 5 + More; `KeepAliveView`
self-describes as a spike (`RootView.swift:110`); `LogsView` is a raw log dump
(`RootView.swift:139-141`).
Remedy: reduce to ≤5 rider tabs (see proposed structure below). Move `LogsView` and
`KeepAliveView` under Settings ▸ Diagnostics, gated `#if DEBUG` or behind a
"Developer diagnostics" disclosure. Add `.badge` to Dash tab when disconnected/error
so the primary state is visible from any tab.

**P0-2 · Wi-Fi onboarding: manual, unverified, jargon-rendered**
`RootView.swift:35, 43-55, 66-72`. Steps never collapse/complete; the SSID field
(`RootView.swift:50`) accepts anything and the dash only rejects it inside the encrypted
handshake (caption at `:53`); state is shown as the raw enum (`:67`); errors are a red
`.caption` (`:68`) and the *same* `lastError` channel is reused for "Waiting for GPS
fix…"/"Routing failed" from `DashController.swift:125, 138`, so GPS problems surface
on the Dash tab as if they were connection errors. "Disconnect" (`:71`) is enabled even
when never connected; "Connect" has no spinner for `.authenticating`.
Remedy:
- Wire the existing `DashWiFiManager.connect(ssidPrefix:)` (`DashWiFiManager.swift:19`)
  as the primary Step 1 action ("Join dash Wi-Fi — RE_…"), falling back to manual
  instructions only on failure. This deletes the exit-to-Settings round trip.
- Show live verification: read back the current SSID
  (`DashWiFiManager.currentSSID()`, `DashWiFiManager.swift:51-60`) and render
  Step 1 → checkmark + actual SSID when it matches `ssid`.
- Replace `connState.rawValue` with a human status row (icon + label + color) and a
  `ProgressView` while `.connecting`/`.authenticating`; disable Disconnect unless
  connected; split `lastError` into connection vs navigation errors, each with its own
  guidance text and Retry button on the screen that owns it.

**P0-3 · No parked-vs-riding distinction; navigation starts on a single stray tap**
`NavView.swift:16-52, 79-82`. Search field, results list, voice segmented picker, and
guidance all coexist while navigating. `start(_:)` fires on row tap with no preview of
distance/ETA/route and no confirm. Stop navigation (`:50`) is one-tap destructive with
no confirmation — a glove brush ends guidance mid-ride.
Remedy:
- When `nav.isNavigating`, swap the whole `Form` for a riding presentation: one giant
  next-turn glyph + distance (`.system(size:)` is wrong here — use `@ScaledMetric` or
  a Dynamic-Type text style at `.largeTitle`+ so it scales), remaining + ETA, and a
  single ≥60 pt Stop button at the bottom (thumb/glove zone). Move the voice picker to
  a parked-only "Navigation settings" section shown when not navigating.
- Insert a route-preview step: tapping a result pushes a confirmation screen
  (name, distance, ETA, "Start" / "Back") instead of calling `startNavigation`
  directly (`NavView.swift:81`).
- Gate Stop behind `.confirmationDialog` ("Stop navigation? Guidance will end on the
  dash.") — cheap insurance against a glove slip.
- Apply the same treatment to `DashControlView`'s SSID keyboard entry: acceptable
  parked, but never reachable in one tap from a riding screen.

**P0-4 · Irreversible deletes everywhere; silent zero-value saves**
Deletes: `ExpensesView.swift:48-51`, `StandaloneScreens.swift:47-50` (maintenance),
`StandaloneScreens.swift:188-191` (fuel), `WallpaperView.swift:27-29` (wallpaper).
Saves-with-`?? 0`: `ExpensesView.swift:87`, `StandaloneScreens.swift:113` (odometer
falls back to old value — the one safe case), `:152`, `:220-222`.
Remedy:
- Deletes: wrap in `.confirmationDialog` naming the item ("Delete ₹450 fuel entry?
  This can't be undone.") *or* implement Undo (store the removed item, show a
  transient banner with Undo for ~5 s). Confirmation is the smaller change.
- Parsing: use `Double(amount.replacingOccurrences(of: ",", with: "."))` at minimum;
  better, bind amounts to a `Double` via a `NumberFormatter`/`FormatStyle` field with
  `.keyboardType(.decimalPad)`, validate `> 0`, disable Save until valid, and show an
  inline caption for invalid input instead of persisting 0. Odometer fields likewise
  (`StandaloneScreens.swift:94, 139, 206, 213`).

**P0-5 · Now Playing transport is too small for gloves and unlabeled for VoiceOver**
`NowPlayingSheet.swift:106-120`. Previous/next use `.font(.title)` (≈28 pt glyph) with
`.buttonStyle(.plain)` — hit area ≈ glyph bounds, well under the 44 pt HIG minimum,
and the sheet is the *only* phone-side music control while parked. No
`accessibilityLabel` on any of the three buttons; the play/pause glyph toggles
`:112` but VoiceOver gets no "Pause"/"Play" state change announcement.
Remedy: give each button `.frame(minWidth: 64, minHeight: 64)` (glove-appropriate,
exceeds HIG 44), add `.accessibilityLabel("Next track")` etc., and make play/pause
`.accessibilityValue(provider.isPlaying ? "Playing" : "Paused")`. Bump prev/next
glyphs to match the 52-pt play button visually.

### P1 — Important

**P1-1 · Empty / error / loading states are placeholder text or silently swallowed**
- Plain `Text("No … yet.").foregroundStyle(.secondary)` is the entire empty state in
  `ExpensesView.swift:35`, `StandaloneScreens.swift:31, 176`,
  `WallpaperView.swift:20`, `RootView.swift:61`. `RidesView` explains itself with dev
  copy: "Rides are recorded automatically during navigation (Phase 3)"
  (`StandaloneScreens.swift:238-239`).
- `NavView.search()` discards errors entirely — `MKLocalSearch.start { response, _ in`
  (`NavView.swift:73-76`) — so "no network", "no results", and "still searching" are
  indistinguishable; searching shows a bare `ProgressView()` with no label
  (`NavView.swift:22`).
- `LogsView` at zero entries is a blank screen (`RootView.swift:139-143`).
Remedy: adopt `ContentUnavailableView` (iOS 17+) with a symbol, plain-language message,
and a CTA ("Add fill-up") for each list; add an explicit
`if results.isEmpty && !searching && searchedOnce { ContentUnavailableView.search }`
branch in `NavView`; use `ProgressView("Searching…")` / `.accessibilityLabel`.
Note: `ContentUnavailableView` requires iOS 17 — confirm the deployment target, else
build the equivalent with `VStack` + `Label`.

**P1-2 · Now Playing sheet doesn't scroll, doesn't scale, leaks developer copy**
`NowPlayingSheet.swift:25-51, 87-95`. A non-scrolling `VStack` with fixed 200×200
artwork (`:90, 93`) and `Spacer()` (`:48`) will clip on iPhone SE heights and at
AX4–AX5 Dynamic Type. `.font(.system(size: 72/52))` (`:92, 113`) ignores Dynamic Type
(HIG violation). The Spotify block (`:64-85`) shows riders "set SpotifyClientID in
Info.plist" (`:80-82`) — build-configuration instructions in a consumer sheet.
Remedy: wrap content in `ScrollView`, size artwork with
`.frame(maxWidth: 220).aspectRatio(1, contentMode: .fit)` inside a `GeometryReader`-free
responsive container, replace fixed fonts with `@ScaledMetric` or text styles, hide the
unconfigured-SDK message behind `#if DEBUG` (riders should see "Spotify isn't set up in
this build yet"), and add `.presentationDetents([.medium, .large])` so the sheet can
open half-height over the Dash tab. The 1×1 `HiddenVolumeView` hack (`:51`) also
needs `.accessibilityHidden(true)` so VoiceOver doesn't encounter a phantom slider.

**P1-3 · Icon-only `+` buttons: no label, worst possible placement for thumbs**
`ExpensesView.swift:55`, `StandaloneScreens.swift:54, 195`. VoiceOver reads at best
"plus"; there is no "Add expense / fuel fill-up / maintenance log" label, and the
top-right toolbar corner is the farthest reach point on large phones — the opposite of
the HIG-adjacent "primary action in thumb zone" guidance for one-handed use.
Remedy: `.accessibilityLabel("Add expense")` (etc.) on each; consider a bottom-anchored
primary action (`safeAreaInset(edge: .bottom)`) with a ≥56 pt labeled button on the
three list screens — this doubles as the glove-friendly target P0-5 needs. Keep the
toolbar `+` as a secondary affordance if desired.

**P1-4 · Text entry that traps gloved/parked users**
`decimalPad` without a Done accessory (no return key exists) in
`ExpensesView.swift:77`, `StandaloneScreens.swift:211-213`; no `@FocusState` chaining
between fields in any add sheet (`ExpensesView.swift:63-94`,
`StandaloneScreens.swift:201-229`); `NavView` search has no clear button and no
`onSubmit` dismiss affordance beyond the adjacent Search button (`NavView.swift:17-21`).
Remedy: add a shared `.toolbar` keyboard accessory ("Done" + Next) to numeric sheets,
`@FocusState` to advance field-to-field, and native searchable behaviour
(`.searchable(text:)` on the `Form`, which provides clear/cancel for free) for
`NavView` instead of the hand-rolled `HStack`.

**P1-5 · Wallpaper selection is a raw gesture; status is color-only**
`WallpaperView.swift:24-29`: `.onTapGesture { store.setActive(...) }` on a list row —
invisible to VoiceOver, no `.accessibilityAddTraits(.isSelected)`, no rotor/action
equivalent, and it competes with list swipe/selection gestures. Active state is a green
checkmark only (`:90`); delete is an unconfirmed swipe (`:28`).
Remedy: make the row a `Button` (or `List(selection:)`), add
`.accessibilityLabel("Slot 3, image, active")` / `.accessibilityAddTraits(isActive ?
[.isSelected] : [])`, and apply the P0-4 delete confirmation. The Fit `Picker`
(`:34-36`) and `BiasSlider`s (`:66-75`) also lack a live preview on the phone — the
rider must project to the dash to see fit; a small phone-side preview thumbnail with
the bias applied would close the loop.

**P1-6 · Dark-mode correctness: mechanism good, status colors fail in Light mode**
`CairnApp.swift:20` and `AppAppearance.swift:19-25` are correct, and body text uses
semantic colors throughout. The exceptions are all *status* text at tiny sizes:
`.red` error caption `RootView.swift:68`; `.orange` diagnostics hint `:89`;
`.orange`/`.green` `.caption2` in `NowPlayingSheet.swift:69, 82`;
`ComplianceLabel` `.red`/`.orange`/`.secondary` at `.caption2`
(`StandaloneScreens.swift:67-70`); overdue-service `.orange` at `.caption2` (`:42`);
active-wallpaper `.green` (`WallpaperView.swift:90`); placeholder `Color.gray.opacity(0.3)`
(`WallpaperView.swift:99`, the only non-semantic fill — tolerable but should be
`Color.secondary.opacity(0.2)`).
System `.orange`/`.green` at caption sizes on a white (forced-Light) background fall
below WCAG AA 4.5:1 for small text, and *all* of these encode meaning by color alone
(expired vs due-soon; overdue vs upcoming; connected vs not-configured) — a
color-vision-deficient rider in sunlight gets nothing. Note `ComplianceLabel` does
append "(expired)"/"(Xd)" text (`StandaloneScreens.swift:68-69`) — good — but the
service-due row (`:41-42`) relies on the ⚠️ emoji + orange, and the Spotify/wallpaper
states are color-only.
Remedy: pair every status color with an SF Symbol or explicit word
(`Label("Expired", systemImage: "exclamationmark.triangle.fill")`), bump status text to
`.caption` minimum (`.caption2` = 11 pt at default size — unsuited to sun glare),
and prefer `Color.orange`→ semantic alternatives only where contrast passes; test the
forced-Light appearance (Settings ▸ Appearance, `StandaloneScreens.swift:262-267`)
outdoors — that is the real-world worst case for this palette.

**P1-7 · Diagnostics and dev copy in rider-facing surfaces**
- Dash tab shows "Stream diagnostics" with frames/RTP counters (`RootView.swift:83-92`)
  and a test-pattern projector (`:76`) — engineering instrumentation on the home screen.
- `NavView.swift:54-59` footer narrates the roadmap ("Map tiles … in a later phase").
- Settings ▸ About shows the bundle ID (`StandaloneScreens.swift:281`); Connectivity
  and Roadmap sections (`:284-293`) are internal notes, including a stale promise that
  navigation/Firebase "are the next phases" while both already exist elsewhere.
- `RidesView` copy references "Phase 3" (`StandaloneScreens.swift:238`).
Remedy: move diagnostics + test pattern behind the Settings ▸ Diagnostics gate from
P0-1 (or `#if DEBUG`); rewrite footers as rider guidance ("Guidance appears on your
dash…"); delete bundle ID and roadmap sections; version the About section with the
marketing version instead.

**P1-8 · Inconsistent containers: Form vs List vs bespoke stacks with no pattern**
Dash/Nav/Settings/add-sheets use `Form`; Fuel/Garage/Expenses/Rides/Wallpaper use
`List` with hand-built sections; Now Playing is a bespoke `VStack`
(`NowPlayingSheet.swift:25`); Logs is a `List` of monospaced captions
(`RootView.swift:140`). Row heights, section spacing, and delete affordances therefore
differ screen-to-screen, and `List` screens lack the grouped-card affordance `Form`
gives for free. `LogsView` additionally reassigns the whole `entries` array every
second via `Timer.publish(...).autoconnect()` (`RootView.swift:135, 143`) — scroll
position churn and no copy/share/clear actions for the one screen whose job is sharing
diagnostics.
Remedy: pick one pattern — `Form` for every data-entry/settings screen (already the
majority), `List` only for the three ledgers — and document it in a comment at the top
of `RootView.swift`. For Logs: freeze polling while the user is scrolled back, add
Share (via `ShareLink`) and Clear actions, and stable row identity (currently
`id: \.offset` on a reversed array, `RootView.swift:139`).

**P1-9 · Polling timers run unconditionally**
Every screen that displays uses `Timer.publish(every: 1).autoconnect()`
(`RootView.swift:38, 135`, `NowPlayingSheet.swift:21`) regardless of visibility,
tab selection, or app state — battery cost on a phone that is simultaneously streaming
video to the dash, and `NowPlayingSheet` calls `provider.refresh()` every second even
when no change is possible. Remedy: drive these from the existing `@Published` state
(`controller` is an `ObservableObject`); where polling is genuinely needed, gate with
`.onChange(of: scenePhase)` / tab visibility and lengthen the interval.

### P2 — Polish

- **P2-1 · Hardcoded currency/format strings.** `"₹%.0f"` (`ExpensesView.swift:60`,
  `StandaloneScreens.swift:185`) drops paise and ignores locale; use
  `amount.formatted(.currency(code: "INR"))`. Distance formatting is duplicated
  (`NavView.swift:84`) vs inline `Int(...)` conversions everywhere else
  (`StandaloneScreens.swift:21, 36`) — centralise.
- **P2-2 · Missing disclosure affordances.** `GarageView` vehicle rows are `Button`s
  opening an edit sheet (`StandaloneScreens.swift:16-26`) with no chevron — they read
  as static labels. Add `.accessory`/chevron or `NavigationLink` so the tap target is
  discoverable. `RidesView` rows (`:241-247`) are dead ends: no detail, no route, no
  delete — either make them navigable or state that explicitly.
- **P2-3 · Appearance picker is buried.** The just-added theme control lives at
  `StandaloneScreens.swift:261-270`, Settings tab #9 of 10. Surface a quick
  System/Light/Dark toggle on the Dash tab (riders switch this at night, gloves on) and
  keep the full picker in Settings. Also honour Reduce Motion / Differentiate legibility
  is automatic via semantic fonts — but the fixed `.system(size:)` spots (P1-2) defeat it.
- **P2-4 · Wallpaper add flow gives no count feedback.** Button disables at `maxSlots`
  (`WallpaperView.swift:13`) without saying how many slots remain; the caption (`:14-16`)
  is the only explanation and scrolls away. Show "2 of 5 slots used" in the section
  header and disable with a reason when full.
- **P2-5 · `ComplianceLabel` vanishes silently.** If `pucExpiry`/`insuranceExpiry` is
  `nil` the label renders nothing (`StandaloneScreens.swift:65-72`) — a vehicle with
  untracked compliance looks identical to a fully compliant one. Render "PUC: not set"
  in secondary so the Garage screen's primary job (expiry vigilance) is legible at a glance.
- **P2-6 · Branding residue.** Navigation title is "40NM40BHP" (`RootView.swift:94`)
  while Settings shows bundle `com.cairn.dash` (`StandaloneScreens.swift:281`) and the
  Spotify redirect is `guerrilladash://callback` (`NowPlayingSheet.swift:81`). Not a
  layout issue, but users will see all three strings; align them.
- **P2-7 · Sheet chrome.** Add-sheets present Cancel/Save correctly
  (`ExpensesView.swift:82-91` etc.) but have no `.presentationDetents` or drag-dismiss
  guard — a half-filled amount field is lost on an accidental swipe-down. Add
  `.interactiveDismissDisabled` when the form is dirty, or a discard confirmation.
- **P2-8 · No iPad / landscape / split-view consideration.** Nothing keys off
  `horizontalSizeClass`; `Form`s will stretch full-width on iPad and the logs list
  wastes the width. Low priority for a phone-on-bike app, but a
  `NavigationSplitView` on regular width is the HIG-expected pattern if iPad is ever
  a target.

---

## Proposed revised navigation structure

Replace the 10-tab `TabView` (`RootView.swift:5-26`) with **four rider tabs**, each
answering one parked-or-riding question, thumb zone first:

```
Dash          Navigate        Garage                     More (Settings)
────────────  ──────────────  ─────────────────────────  ─────────────────────
Connection    Search (parked) Vehicles + compliance  Appearance (System/Light/Dark)
  status card Recents / Home  Fuel ledger              Reminders status + enable
Now Playing   Route preview   Expenses ledger          Navigation preferences (voice)
  mini-player Active guidance Rides history            About
  (tap → sheet)  (riding UI)     └ one stack,           Diagnostics (gated):
Project       Stop (≥60pt)       segmented or            Logs, Keep-Alive spike,
  wallpaper /                    section links            stream diagnostics
  idle cycle
```

Rationale, mapped to evidence:

- **Dash** absorbs today's Step 3/4, the Music section (`RootView.swift:57-64`), and the
  diagnostics (moved out). Its first screenful answers "am I connected, what's playing,
  tap to project wallpaper" — the 80% case. A persistent Now Playing mini-player card
  (artwork 44 pt, title/artist, play/pause) replaces burying music behind a button
  (`RootView.swift:63`) inside a form; tapping opens `NowPlayingSheet` with detents.
- **Navigate** keeps search parked-only and becomes the riding screen when active
  (P0-3). No other tab's content is reachable mid-guidance.
- **Garage** merges the four standalone ledgers (Garage/Fuel/Expenses/Rides) as sections
  or a segmented header inside one `NavigationStack`. They share one data model, one
  add-sheet pattern, and one user intent ("my bike's paperwork"); four tabs for them is
  what forced the overflow to 10. A segmented `Picker` (Vehicles / Fuel / Money / Rides)
  at the top preserves the current screens almost unchanged.
- **More** (system-provided, automatic once tabs ≤5 are declared honestly — or an
  explicit Settings tab as the 4th) holds Appearance — now reachable in one tap, fixing
  P2-3 — reminders, and the gated Diagnostics group that swallows `LogsView`,
  `KeepAliveView`, stream stats, and the test-pattern projector.
- **Badge** the Dash tab (`.badge(controller.connState != .ready && …)`), and when
  navigating, badge Navigate with remaining distance — the two states a rider checks
  before pocketing the phone.

Minimum viable version of this change (if a restructure is too large for one pass):
delete `KeepAliveView` from the tab bar and demote `LogsView` into Settings, merge
Fuel + Expenses + Rides under Garage as pushed links, leaving exactly
Dash / Navigate / Wallpaper / Garage / Settings — five honest tabs, zero functional
loss, and the dev surfaces gated as P0-1 requires.

---

## HIG cross-check summary

| HIG area | Verdict | Key evidence |
|---|---|---|
| Tab bars (≤5, top-level only) | ✗ Fail | 10 tabs, 2 dev screens (`RootView.swift:5-26`) |
| Alerts / destructive confirmation | ✗ Fail | 4 immediate deletes; 0 confirmation dialogs in app |
| Keyboard / text entry | △ Partial | decimalPad with no Done; no FocusState; saves 0 on bad input |
| Sheets | △ Partial | Correct Cancel/Save chrome; no detents, no dirty-dismiss guard, non-scrolling sheet |
| Color / Dark Mode | △ Partial | Mechanism correct (`CairnApp.swift:20`); status orange/green at `.caption2` fail contrast in forced Light |
| Typography / Dynamic Type | ✗ Fail | Fixed `.system(size: 52/72)` (`NowPlayingSheet.swift:92,113`); pervasive `.caption2` for essential warnings |
| Touch targets (44 pt) | ✗ Fail | Now Playing prev/next ≈28 pt plain buttons (`NowPlayingSheet.swift:106-119`) |
| Accessibility labels | ✗ Fail | 1 label in 943 lines, on the wrong view (`NowPlayingSheet.swift:128`) |
| Empty/error/loading states | ✗ Fail | Placeholder text; `NavView` swallows search errors (`NavView.swift:73`) |
| Consistency | △ Partial | Form/List/custom mixed per screen with no stated pattern |
| Glanceability (app-specific) | ✗ Fail | No riding presentation; guidance is `.headline` text in a Form (`NavView.swift:39`) |

*No files other than this report were created or modified. No builds were run.*
