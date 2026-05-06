# Claude Usage TouchBar — Design

**Date:** 2026-05-06
**Status:** Approved (pending implementation)

## 1. Goal

A macOS background app that renders two side-by-side progress bars in the system Control Strip of the MacBook TouchBar, showing the user's current Claude Code rate-limit utilization:

- **Left bar:** current 5-hour session window (`five_hour.utilization`)
- **Right bar:** rolling 7-day window (`seven_day.utilization`)

Both values are percentages 0–100 fetched live from Anthropic's authenticated usage endpoint.

## 2. Non-goals

- Cross-platform support (TouchBar is Apple-only; macOS-only app)
- Mac App Store distribution (private SPI usage precludes notarization-gated distribution)
- Token-cost / dollar tracking — only the rate-limit percentages exposed by `/api/oauth/usage`
- Historical graphs / trend views — single point-in-time meter
- Touch-Bar–less Macs — the app is a no-op on machines without a TouchBar

## 3. Data source

**Endpoint:** `GET https://api.anthropic.com/api/oauth/usage`

**Required headers:**

- `Authorization: Bearer <oauth_access_token>`
- `anthropic-beta: oauth-2025-04-20`

**Response shape (verified live 2026-05-06):**

```json
{
  "five_hour":  { "utilization": 7.0,  "resets_at": "2026-05-06T16:00:00Z" },
  "seven_day":  { "utilization": 29.0, "resets_at": "2026-05-10T02:00:01Z" },
  "extra_usage": { "is_enabled": true, "monthly_limit": 100, "used_credits": 68.0, "utilization": 68.0, "currency": "USD" }
}
```

Only `five_hour.utilization` and `seven_day.utilization` are consumed. Other fields are ignored.

**Auth source:** macOS keychain entry `service = "Claude Code-credentials"`. The blob is JSON of shape `{"claudeAiOauth": {"accessToken": "...", "refreshToken": "...", "expiresAt": ..., ...}}`. The app reads the keychain item live on every fetch — the token is never copied into app preferences, the bundle, or logs.

## 4. Architecture

```
ClaudeUsageTouchBar.app  (LSUIElement, no Dock icon)

  PollScheduler (60s)  ──▶  UsageFetcher  ──▶  UsageStore  ──▶  BarsView
        │                       │                                 │
        │                       ▼                                 │
        │                 KeychainReader / TokenRefresher         │
        │                                                         │
        ▼                                                         ▼
  NSWorkspace wake events                          NSCustomTouchBarItem
                                                          │
                                                          ▼
                                              DFRElementSetControlStripPresenceForIdentifier
                                                  (private DFRFoundation SPI)
                                                          │
                                                          ▼
                                              [System Control Strip slot]

  MenuBarController (NSStatusItem) → Refresh now / Open console / Launch at login / Quit
```

- Swift 5.x, AppKit, macOS 12+ target.
- `LSUIElement = YES` in Info.plist (no Dock icon, no main menu).
- Custom Control Strip item registered globally via private SPI; visible regardless of frontmost app.

## 5. Components

| Module | Responsibility |
|--------|----------------|
| `AppDelegate.swift` | Wires modules, owns lifecycle, registers Control Strip item on `applicationDidFinishLaunching` |
| `KeychainReader.swift` | `SecItemCopyMatching` for `Claude Code-credentials`; decode JSON; expose `(accessToken, refreshToken)` |
| `TokenRefresher.swift` | On 401: exchange `refreshToken` for new tokens; write the updated JSON blob back to the same keychain entry; return refreshed access token |
| `UsageFetcher.swift` | `URLSession.shared.dataTask` GET to the endpoint with required headers; `Codable` decode into `Usage` struct; on 401 invoke `TokenRefresher` and retry once |
| `UsageStore.swift` | Holds last good `Usage`, last fetch timestamp, last error. Notifies observers via `NotificationCenter` (`.usageDidUpdate`) |
| `TouchBarController.swift` | Builds `NSCustomTouchBarItem(identifier: "com.kshitiz.claudeusage.bars")`; calls `DFRElementSetControlStripPresenceForIdentifier(id, true)` via private framework binding |
| `BarsView.swift` | `NSView` containing two `CALayer`-backed rounded rectangles (background + fill) and two `NSTextField` percent labels; redraws on `usageDidUpdate` |
| `MenuBarController.swift` | `NSStatusItem` with template icon; menu items: **Refresh now**, **Open Claude usage page** (`https://claude.ai/settings/billing`), **Launch at login** (toggle, persisted in `UserDefaults`), **Quit** |
| `PollScheduler.swift` | 60 s repeating `Timer`; subscribes to `NSWorkspace.didWakeNotification` to force an immediate fetch on wake |

## 6. Data flow

```
PollScheduler tick
   │
   ├─▶ KeychainReader.tokens()
   │       │
   │       ▼ (token)
   ├─▶ UsageFetcher.fetch(token)
   │       │
   │       ├─ 200 OK ─▶ Usage struct
   │       └─ 401 ────▶ TokenRefresher.refresh() ─▶ retry once
   │                                                     │
   │                                                     ▼
   ├─▶ UsageStore.update(result)
   │
   └─▶ NotificationCenter.post(.usageDidUpdate)
           │
           ▼
       BarsView re-renders on main queue
```

## 7. Error handling

| Condition | Behavior |
|-----------|----------|
| Keychain entry missing | Render gray placeholder bars with `?`; menu shows "Not signed in to Claude Code" |
| Keychain JSON malformed | Same as missing; log decode error |
| Network failure / timeout | Retain last good values; bars dimmed to 50 % alpha; tooltip surfaces error string |
| HTTP 401, refresh succeeds | Transparent retry; user sees no change |
| HTTP 401, refresh fails | Treat as keychain miss |
| Other 4xx / 5xx | Log; dim bars; keep last good values |
| Wake from sleep | Trigger immediate fetch outside the 60 s cadence |
| App launched on non-TouchBar Mac | Skip Control Strip registration, log a warning, menu-bar item still works |

All log output goes to `~/Library/Logs/ClaudeUsageTouchBar.log` via a small file logger; nothing is written to stdout/stderr.

## 8. Visual specification

Control Strip slot is roughly 250 pt wide × 30 pt tall on TouchBar Macs.

```
┌─────────────────────────────────────┐
│ [▓▓▓░░░░░░░] 7%   [▓▓▓▓░░░░] 29%   │
│   5h                7d              │
└─────────────────────────────────────┘
```

- Two horizontal bars: each ≈ 100 pt wide × 8 pt tall, 4 pt corner radius
- Color thresholds applied to the fill:
  - `utilization < 60` → green (`systemGreen`)
  - `60 ≤ utilization < 85` → yellow (`systemYellow`)
  - `utilization ≥ 85` → red (`systemRed`)
- Percent label to the right of each bar, `NSFont.systemFont(ofSize: 11, weight: .medium)`, monospaced digits
- Small caption labels `5h` and `7d` below or inline, depending on width budget
- **Click on bar** (`NSClickGestureRecognizer` attached to `BarsView`): toggles the percent labels with "resets in Xh Ym" (computed from `resets_at`) for 3 s, then reverts
- Browser navigation to the usage dashboard is handled via the **menu-bar item**, not the TouchBar (TouchBar gestures are limited and a click already drives the toggle)

## 9. Configuration & defaults

- Poll interval: **60 s** (constant; not user-configurable in v1)
- Click-on-bar action: **toggle label to "resets in Xh Ym" for 3 s**
- Menu-bar **Open Claude usage page** target: `https://claude.ai/settings/billing`
- Launch at login: **off by default**, toggleable via menu using `SMAppService.mainApp.register()` on macOS 13+
- No remote config, no telemetry

## 10. Security considerations

- OAuth bearer token is read from keychain on every fetch; never persisted by this app outside the keychain
- The keychain entry belongs to the user and is already protected by the system; the app inherits ACL from the existing `Claude Code-credentials` item (read access available without prompt for the user that owns the keychain)
- Logs MUST redact bearer tokens — only HTTP status, error type, and timestamps are logged
- Network calls go directly to `api.anthropic.com` over HTTPS; no third-party servers
- Code signing: ad-hoc signed for personal use; private-SPI usage precludes notarization

## 11. Testing

- **Unit tests (XCTest):**
  - `UsageFetcherTests`: decode the captured live JSON fixture; verify 401-then-retry path with mocked `URLProtocol`
  - `KeychainReaderTests`: parse a synthetic JSON blob, fail gracefully on malformed input
  - `BarsViewTests`: threshold → color mapping, percent → fill-fraction
- **Manual verification:**
  - Run on a TouchBar-equipped MBP; confirm slot appears in Control Strip and updates within 60 s of `claude` activity
  - Force-error path by temporarily renaming the keychain entry; confirm `?` placeholder
- **Out of scope:** XCUITest (Control Strip SPI is not driveable from UI tests)

## 12. Build & distribution

- Xcode project layout: `App/ClaudeUsageTouchBar.xcodeproj`, sources under `App/Sources/`, tests under `App/Tests/`
- Private framework linkage: weak-link `/System/Library/PrivateFrameworks/DFRFoundation.framework` via `OTHER_LDFLAGS` and a bridging header that declares `DFRElementSetControlStripPresenceForIdentifier`
- README documents:
  - Requirement for a TouchBar Mac
  - That the user must already be logged in to Claude Code (so the keychain entry exists)
  - Ad-hoc signing instructions
  - Uninstall: drop from Login Items, `rm -rf /Applications/ClaudeUsageTouchBar.app`

## 13. Risks & open questions

- **macOS update breakage:** `DFRElementSetControlStripPresenceForIdentifier` is private SPI; Apple may change or remove it. Mitigation: weak-link, fall back to frontmost-only `NSTouchBar` if the symbol is unavailable at runtime.
- **TouchBar deprecation:** Apple removed TouchBar from MBPs after 2023. The app's audience is fixed and shrinking; this is acknowledged.
- **OAuth refresh endpoint shape unknown:** the precise URL and request body for refreshing `claudeAiOauth` tokens is not yet captured. Implementation phase will need to inspect a `claude --debug=api` session to capture the refresh request, OR fall back to "treat 401 as not-signed-in and require user to re-run `claude` to refresh the keychain entry."
- **Keychain ACL prompts:** if reading the existing `Claude Code-credentials` item triggers an ACL prompt for a different binary identity, the user will see "ClaudeUsageTouchBar wants to access ‘Claude Code-credentials’" once and must Allow. Document this in README.
