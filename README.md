# OpenRouterSpend

A native macOS menu bar app that shows your current month's OpenRouter spend as
text next to the battery and Bluetooth icons: `OR $12.34`.

- No Dock icon, no Settings window — just a menu bar item and a dropdown.
- Month total is the sum of `usage_monthly` across **all** keys in **all**
  workspaces (including disabled and expired keys).
- Reads from the OpenRouter API only (`https://openrouter.ai`). No analytics.
- Your key is stored in the login **Keychain** only. It is never written to a
  file, `UserDefaults`, logs, or command-line arguments.

## Requirements

- macOS 14 or later (built and tested on macOS 26).
- Swift toolchain (Command Line Tools are enough; no Xcode required).
- An OpenRouter **management key** (recommended) or a normal API key.

A management key lets the app see spend for every key in every workspace. A
normal API key can only report its own usage, so the app labels the scope
"this key only".

## Install

```bash
scripts/install.sh
```

This builds a release binary, assembles `~/Applications/OpenRouterSpend.app`,
signs it ad hoc, writes the LaunchAgent plist, and starts it with `launchctl`.

## Store your key

The app needs your OpenRouter key. Store it with (the key is read from stdin
with echo off and saved to the Keychain; it is never printed):

```bash
~/Applications/OpenRouterSpend.app/Contents/MacOS/OpenRouterSpend --set-key
```

Paste your key and press Enter. The menu bar updates on the next refresh.

You can also enter or update the key from the dropdown ("Update key…").

## Usage

- **Menu bar label:** `OR $12.34` (monospaced digits so the width does not
  jitter). Shows `OR --` when no key is stored, and a warning glyph when the
  key is rejected (401/403).
- **Dropdown:** month total with scope line, today, this week, all time,
  credits remaining, last-updated time with "Refresh now", a link to
  https://openrouter.ai/activity, "Update key…", and "Quit".
- **Refresh:** every 60 seconds, when the menu opens, and on wake from sleep.
  Backs off exponentially (up to 15 minutes) on 429/5xx.

### CLI modes

Neither mode shows a menu bar icon.

```bash
# Fetch once, print a summary, exit non-zero on failure.
~/Applications/OpenRouterSpend.app/Contents/MacOS/OpenRouterSpend --once

# Store the key from stdin (echo off). Never prints the key.
~/Applications/OpenRouterSpend.app/Contents/MacOS/OpenRouterSpend --set-key
```

## Uninstall

```bash
launchctl bootout gui/$(id -u)/com.tonyrodriguez.openrouter-spend
rm -f ~/Library/LaunchAgents/com.tonyrodriguez.openrouter-spend.plist
rm -rf ~/Applications/OpenRouterSpend.app
```

To also remove the stored key, delete the "com.tonyrodriguez.openrouter-spend"
generic-password item from Keychain Access (or run the app's `--set-key` with an
empty value is **not** supported — use Keychain Access).

## Notes

- Single instance: a second copy exits immediately if one is already running.
- The LaunchAgent uses `KeepAlive { SuccessfulExit: false }`, so a crash
  restarts the app but a normal Quit (exit 0) sticks.
- All network requests go only to `https://openrouter.ai`.