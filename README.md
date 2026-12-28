# Switch

A keyboard-driven window switcher for macOS. Like it? [Buy me a coffee →](https://www.paypal.com/paypalme/sanyamg0)

→ [switch-dev.sanyamgarg.com](https://switch-dev.sanyamgarg.com)

## Install

```
brew install --cask Sanyam-G/switch/switch
```

Or [download the latest .dmg](https://switch-dev.sanyamgarg.com).

Notarized by Apple. macOS 14+. Free.

## Build and reinstall locally

Install full Xcode and XcodeGen (`brew install xcodegen`), then run:

```bash
bash scripts/install-local.sh
```

The script builds and verifies Release before stopping Switch and replacing `/Applications/Switch.app`. It restores the previous app if replacement fails, preserves preferences, and launches the new build. The full build log, including the build-success marker and warnings, is saved in `build/local-install/build.log`.

After a verified replacement, it resets Accessibility and Screen Recording approvals for the replaced bundle ID and attempts cleanup for the known local, original, and debug Switch bundle IDs. Add `--reset-bundle-id YOUR.PREVIOUS.ID` for older custom builds. Use `--keep-permissions` to skip cleanup. Failed resets report retry commands; a failure for the replaced app or an explicitly requested ID returns an error while leaving the verified new app installed. Missing legacy IDs are reported without failing installation. Administrator access is requested only if the destination requires it.

`tccutil` resets approval decisions; it does not guarantee removal of every stale row shown in System Settings. Launching the new app may immediately create a new “Switch” entry. Use `--no-launch` to inspect cleanup before launching. If stale rows remain after reopening Privacy & Security, select the old entry and use the remove (−) button where available. Grant the new app's permissions when prompted.

Local builds use ad-hoc signing and remove quarantine metadata only from the rebuilt app. Gatekeeper remains enabled. The stable local bundle ID is `com.sanyamgarg.switch.local`, so macOS tracks its permission grants separately from the downloaded app. Accessibility and Screen Recording permissions may need to be re-enabled after ad-hoc rebuilds.

For Developer ID signing and Apple notarization, use your own certificate and stored `notarytool` credentials:

```bash
bash scripts/install-local.sh \
  --sign-identity "Developer ID Application: Your Name (TEAMID)" \
  --team-id TEAMID \
  --notary-profile switch-notary
```

Run `bash scripts/install-local.sh --help` for installation directory, bundle ID, and launch options. Replacing the app bundle does not remove Homebrew's cask registration; a later Homebrew upgrade can replace the local build.

## Configuration

Switch stores customized shortcuts, appearance, app ordering, exclusions, and other preferences in `~/.config/switch/preferences.plist`. The first launch creates the file from the current build’s macOS preferences. Subsequent builds load the same file at startup and save changes as you make them. Settings without an override use the app defaults. To restore a backup, quit Switch, replace the file, and reopen the app.

## Star History

[![Star History Chart](https://api.star-history.com/svg?repos=Sanyam-G/switch&type=Date)](https://www.star-history.com/#Sanyam-G/switch&Date)

## Uninstall

```
brew uninstall --cask Sanyam-G/switch/switch
```

Or quit Switch and drag `Switch.app` from `/Applications` to the Trash.

## Shortcuts

- ⌘-Tab cycles windows on the current display and desktop
- ⌥⌘-Tab cycles onscreen windows across every display
- Right Shift steps backward in either all-windows picker; Shift-Tab also cycles backward
- ⌥-` cycles within the current app
- type to filter inline
- 1-9 (or numpad) picks a tile
- ⌘W close window, ⌘Q quit app, ⌘H hide app
- ↵ commits, Esc cancels
- MRU ordering, picker pre-warms in the background

## Cross-Space

All Windows summon is limited to the desktop on the display under your pointer. Global All Windows cycles through windows macOS reports as onscreen across all displays. Minimized windows, hidden windows, and windows on inactive desktops are excluded.

Settings → Picker → Cross-Space → Current app: other Spaces controls cross-Space inclusion for Current app summon. The recency setting controls whether Current app results are grouped by desktop or mixed by recent use.

## Current display only

All Windows always uses the display under your pointer, including windows that overlap that display. Global All Windows always uses every display. Settings → Picker → Behavior → Current app: current display only optionally applies display filtering to Current app summon. Apps without windows have no desktop/display assignment and appear only in Global All Windows when explicitly enabled.

## Vertical list

Settings → Behavior → Vertical list. Single-column layout with app icon, name, window title, and thumbnail.

## Excluded apps

Settings → General → Excluded apps. Hide windows from specific apps.

## Sticky mode

Typing to filter automatically keeps the picker open when you release the shortcut modifier. Press ↵ to switch or Esc to cancel, even if you erase the filter. This lasts for the current picker session.

Settings → Behavior → Sticky picker keeps the picker open without typing. Settings → Hotkeys → Sticky toggle binds a separate hotkey that flips sticky on or off at runtime.

## Roadmap

[switch-dev.sanyamgarg.com/development](https://switch-dev.sanyamgarg.com/development/).

## Development checks

Run `bash Tests/run-regressions.sh` on macOS with Swift installed. The checks exercise picker selection, navigation, close handling, MRU retention, exclusions, display filtering, sticky typing, and thumbnail scheduling. Add `--benchmark` to compare repeated cached filter reads with rebuilding the search results. Window enumeration, screenshots, and actions use test fixtures; the checks do not activate or close real windows. Build and test the full app with Xcode to verify Accessibility and UI integration.

## License

[FSL-1.1-MIT](LICENSE.md). Source-available. Free for any non-competing use. Converts to MIT on May 6, 2028.

---

© 2026 Sanyam Garg
