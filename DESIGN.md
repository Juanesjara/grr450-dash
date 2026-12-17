# 40NM40BHP — Visual Design System

Display name **40NM40BHP** (internal project: Cairn). Concise visual language for the
iPhone companion app and the 526×300 dash TFT projection. This document covers
visual design only — navigation structure and flows are a separate pending decision.

## 1. Brand direction

**Concept:** A roadster instrument cluster translated to a phone: machined,
mechanical, and legible at a glance. The identity is the bike's own spec —
40 Nm / ~40 bhp — set like a gauge badge, with one gold band borrowed from the
Tripper dash as the single signature accent.

**Mood:** Instrument-cluster-inspired. Dark-first on the dash, restrained on the
phone, no decorative gradients, no skeuomorphism beyond the gold band motif.

**Keywords:** `mechanical` · `glanceable` · `signal gold` · `parked setup /
riding at a glance` · `glove-friendly`.

**Voice in UI:** Short, factual, workshop-plain. State is always worded
("Connected", "Expired in 3d"), never shown as a bare raw enum or color alone.

## 2. Colour tokens

One accent. Semantic status colours are always paired with an icon or words —
**never encode meaning by colour alone** (colour-vision deficiency, sunlight,
night). All text colours below pass WCAG AA (≥4.5:1) for small text on their
intended surface in their intended mode; accent is used at large/icon sizes and
as a tint, and its light value also passes AA for small text on white.

| Token | Light | Dark | Contrast (small text) | Usage |
|---|---|---|---|---|
| `accent` (signal gold) | `#8F5D00` | `#FFB224` | 5.6:1 on white / 9.4:1 on `#1C1C1E` | Tab tint, selected segmented control, slider/progress tint, primary transport glyph, focus/selection. The **only** brand colour. Do not use as a card fill behind body text. |
| `success` | `#137333` | `#81C995` | 6.0:1 on white / 8.7:1 on `#1C1C1E` | Connected/valid states — always with `checkmark.circle.fill` or the word. |
| `warning` (burnt orange) | `#B45309` | `#FB923C` | 5.0:1 on white / 7.5:1 on `#1C1C1E` | Due-soon, unconfigured, recoverable problems — always with `exclamationmark.triangle.fill` or explicit words. Deliberately more orange than gold so the two never read as the same token. |
| `error` | `#B42318` | `#FF8A7A` | 6.6:1 on white / 7.4:1 on `#1C1C1E` | Failures needing action — always with an icon or words. (System `.red` destructive button roles are unchanged.) |
| `background` (grouped) | `#F2F2F7` | `#000000` | — | Screen/grouped background. Prefer system grouped backgrounds (Form/List) over painting this manually. |
| `surface` (card) | `#FFFFFF` | `#1C1C1E` | — | Card/row-container fill on grouped background. |
| `surfaceSecondary` | `#E5E5EA` | `#2C2C2E` | — | Sunken fills, tracks, placeholders (replaces ad-hoc grays). |
| `stroke` | `#D8D8DE` | `#38383A` | — | Hairline separators on custom surfaces (system separators preferred). |
| `textPrimary` / `textSecondary` | `#1C1C1E` / `#3C3C43` @60%* | `#F5F5F7` / `#A1A1A6` | AA on `surface` | Prefer semantic `.primary` / `.secondary` in SwiftUI (they are these values, correctly adapted); tokens exist for custom-drawn surfaces. |

\* `.secondary` label colour; the hex is its light-mode approximation.

Rules:

- Status text: **`.footnote` minimum** (13 pt), never `.caption2` (11 pt) —
  `.caption2` is reserved for decorative timestamps only, never warnings.
- Every status colour ships with an SF Symbol and/or a word ("Expired",
  "Not configured"). Colour is reinforcement, never the message.
- No raw `.orange`/`.green`/`.gray.opacity(...)` in new code — use a token.

## 3. Typography

All Dynamic Type styles; **no fixed `.system(size:)`** except hero glyphs
scaled with `@ScaledMetric` (e.g. the Now Playing play glyph, dash-projection
figures are canvas-drawn and out of scope).

| Role | Style | Weight | Use |
|---|---|---|---|
| Screen title | `.title3` | semibold | Navigation titles / sheet titles (inline) |
| Section / hero number | `.title2` / `.largeTitle` | bold | Mileage, next-turn distance on phone |
| Row title | `.headline` | — | List row primary text |
| Body | `.body` | — | Form body, descriptions |
| Secondary | `.subheadline` | — | Artist, row subtitles |
| Status / helper | `.footnote` | medium for status | **Minimum size for any status or warning text** |
| Caption | `.caption` | — | Non-essential metadata only (timestamps, hints) |
| Micro | `.caption2` | — | Decorative only; never essential information |

## 4. Spacing, radius, targets

Spacing scale (use tokens, don't invent values): **8** (tight) · **12** (row
inset) · **16** (screen/card padding) · **20** (section gap) · 24 · 32.

Corner radii: **8** small chips · **12** cards/buttons · **16** artwork & large
cards · pill/full for segmented-style pills.

Touch targets: **44 pt minimum everywhere; 52–64 pt for glove-operated
controls** (transport buttons 56 pt, play/pause 64 pt). Every icon-only button
gets an `accessibilityLabel`; toggles of state (play/pause) also get an
`accessibilityValue`.

## 5. Component specs

- **Primary button** (`PrimaryButtonStyle`): accent fill, white label,
  52 pt min height, 12 pt radius, 16 pt horizontal padding. One per screen max.
- **Secondary button**: plain/bordered with accent tint, 44 pt min height.
  Destructive actions keep the system `.destructive` role styling.
- **Cards/sections**: system grouped `Form`/`List` sections are the default
  container. Custom cards: `surface` fill, 12 pt radius, 16 pt padding,
  `stroke` hairline. Don't build Bespoke stacks that fight the Form chrome.
- **Segmented controls**: system `.segmented` picker with accent tint
  (selected segment = accent). Labels always textual (System/Light/Dark).
- **Slider**: accent tint, end icons decorative (`accessibilityHidden`),
  `accessibilityLabel("Volume")` on the slider itself — not its container.
- **Now Playing sheet**: artwork 200 pt, 16 pt radius, placeholder glyph at
  `.largeTitle`; title `.title3` semibold (2 lines), artist `.subheadline`
  secondary, album `.caption`; progress times `.caption` secondary; transport
  row accent-tinted, prev/next 56 pt, play/pause 64 pt, labels
  "Previous track" / "Next track" / "Play"/"Pause" (+ Playing/Paused value);
  content scrolls instead of clipping at AX sizes; hidden volume view is
  `accessibilityHidden(true)`.

## 6. Dash TFT frame (526×300, `NavRenderer` — guidance only)

Dark-first, glanceable, gold used sparingly. (Values documented here for the
next renderer pass; the renderer itself is not changed by this design pass.
Its current fallback background `#12171A` and route blue `#33B3FF` already
match the `dash*` tokens in `DesignTokens.swift`.)

| Token | Value | Use |
|---|---|---|
| `dashBackground` | `#12181B` | Frame background (fallback/offline) |
| `dashRoute` | `#33B3FF` | Route polyline (blue, distinct from gold) |
| `dashMarker` | `#FFB224` | Position chevron — the one gold element, echoing the dash gold band |
| `dashTextPrimary` | `#FFFFFF` | Next-turn instruction |
| `dashTextSecondary` | `#C7CDD1` | Distance + ETA line |

Hierarchy (top → bottom, by size and weight):

1. **Next turn** — largest text (≥22 pt semibold white), top edge. The rider's
   first read.
2. **Distance to turn + ETA** — secondary line (≥17 pt, `#C7CDD1`), bottom edge.
3. **Route + marker** — the picture in the middle; gold reserved for the
   marker/brand band only, never for text or the route.

Never put essential information in gold on the dash (low contrast against a
sunlit TFT and it fights the marker). No new colours without updating this table.

## 7. App icon concept

Glanceable at 48 px on a home screen full of app icons: a near-black
(`#12181B`) rounded square, a single gold (`#FFB224`) horizontal band across
the upper third echoing the Tripper dash band, and below it a bold white
gauge-needle arc or an upward chevron suggesting heading-up navigation. No
text in the icon (the "40NM40BHP" wordmark is illegible at icon sizes);
the gold band is the recognisable mark. No assets produced in this pass.

## 8. Implementation map

- Tokens: `Cairn/Cairn/App/DesignTokens.swift` (`DesignTokens.Colour`,
  `.Typography`, `.Spacing`, `.Radius`, `.TouchTarget`, `.Dash`,
  `PrimaryButtonStyle`) — semantic/adaptive via `UIColor` dynamic provider.
- Applied (visual only, no logic/flow changes): `NowPlayingSheet`,
  Settings ▸ Appearance section, `RootView` tab-bar tint and the Dash-tab
  status/error captions.
- Not touched by design pass: tab structure (10 tabs), all Dash/Nav/Media
  logic, `NavRenderer`/projection code, other screens' status captions
  (candidate follow-up: `ComplianceLabel`, overdue-service row).
