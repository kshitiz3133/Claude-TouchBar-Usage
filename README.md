# Claude Usage TouchBar

Two-bar Control-Strip indicator for Claude Code rate-limit utilization.

- **Left bar**: current 5-hour session window
- **Right bar**: rolling 7-day window

Both fetched live from `https://api.anthropic.com/api/oauth/usage` using the OAuth bearer token already stored in your macOS keychain by Claude Code (read silently through the system `security` CLI — no password prompt).

The bars dim to a `—` placeholder whenever no `claude` process is running in any terminal, so the indicator only lights up while you're actively coding with Claude.

## Requirements

- macOS 13+ on a Mac with a TouchBar (Intel MBP 2016–2021 or 13" M1 MBP 2020–2022).
- Swift 6.x toolchain (Apple's Command Line Tools is enough — full Xcode is not required).
- An active Claude Code login (so `Claude Code-credentials` exists in your keychain).

## Build

```sh
Scripts/bundle-app.sh
```

Produces `./ClaudeUsageTouchBar.app`, ad-hoc signed.

## Run

```sh
open ClaudeUsageTouchBar.app
```

A 📊 menu-bar icon appears. The Control Strip slot persists across app switches. Click a bar to toggle the percent label between e.g. `7%` and `4h12m` (time until reset). Logs go to `~/Library/Logs/ClaudeUsageTouchBar.log`.

## Behavior

| Condition | Display |
|-----------|---------|
| `claude` running, fetch OK | Two coloured bars (green < 60%, yellow < 85%, red ≥ 85%) with percent labels |
| `claude` running, fetch failed | Bars dimmed to 50% alpha, last-good values retained |
| No `claude` process running | Bars greyed, labels show `—` |
| Not signed in to Claude Code | Bars greyed, labels show `?` |

The poll interval is 60 seconds. Waking from sleep triggers an immediate refresh.

## Caveats

- Uses the private `DFRFoundation` SPI for always-visible Control Strip placement. macOS updates may break this; the binary still loads on machines without the framework (the SPI is bound at runtime via `dlsym`) — only the persistent slot fails.
- OAuth token refresh is not implemented in v1 — if you see `?` placeholders, run `claude` once to refresh the keychain entry.
- TouchBar was removed from MacBook Pros after 2023; this app is by design only useful on Macs that still have the bar.

## Tests

```sh
swift test
```

11 unit tests covering JSON decoding, threshold colouring, keychain blob parsing, and the fetcher's 401 → refresh → retry path with a `URLProtocol` stub.

## Uninstall

```sh
rm -rf /Applications/ClaudeUsageTouchBar.app
# and remove from Login Items in System Settings if you enabled launch-at-login
```
