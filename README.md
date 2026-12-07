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

The script builds and verifies Release before stopping Switch and replacing `/Applications/Switch.app`. It restores the previous app if replacement fails, preserves preferences, and launches the new build. It requests administrator access only if the destination requires it. Build output is saved in `build/local-install/build.log`.

Local builds use ad-hoc signing and remove quarantine metadata only from the rebuilt app. Gatekeeper remains enabled. The stable local bundle ID is `com.sanyamgarg.switch.local`, so the first local build has separate preferences and permission grants from the downloaded app. Accessibility and Screen Recording permissions may need to be re-enabled after ad-hoc rebuilds.

For Developer ID signing and Apple notarization, use your own certificate and stored `notarytool` credentials:

```bash
bash scripts/install-local.sh \
  --sign-identity "Developer ID Application: Your Name (TEAMID)" \
  --team-id TEAMID \
  --notary-profile switch-notary
```

Run `bash scripts/install-local.sh --help` for installation directory, bundle ID, and launch options. Replacing the app bundle does not remove Homebrew's cask registration; a later Homebrew upgrade can replace the local build.

## Star History

[![Star History Chart](https://api.star-history.com/svg?repos=Sanyam-G/switch&type=Date)](https://www.star-history.com/#Sanyam-G/switch&Date)

## Uninstall

```
brew uninstall --cask Sanyam-G/switch/switch
```

Or quit Switch and drag `Switch.app` from `/Applications` to the Trash.

## Shortcuts

- ⌘-Tab cycles all windows
- ⌥⌘-Tab cycles windows across all Spaces, even when Cross-Space is off
- ⌥-` cycles within the current app
- type to filter inline
- 1-9 (or numpad) picks a tile
- ⌘W close window, ⌘Q quit app, ⌘H hide app
- ↵ commits, Esc cancels
- MRU ordering, picker pre-warms in the background

## Cross-Space

Windows on other Spaces show up in the picker, badged OTHER SPACE. Pick one and it moves to your current Space, no Mission Control animation. Toggle off, and choose whether to mix Spaces by recency, in Settings → Cross-Space.

## Current display only

Settings → Picker → Behavior → Current display only. Show windows on the monitor under your pointer, including windows that overlap that monitor. This applies to ordinary, current-app, and global window switching. Apps without windows are omitted while this setting is on. Disabled by default.

## Vertical list

Settings → Behavior → Vertical list. Single-column layout with app icon, name, window title, and thumbnail.

## Excluded apps

Settings → General → Excluded apps. Hide windows from specific apps.

## Sticky mode

Typing to filter automatically keeps the picker open when you release the shortcut modifier. Press ↵ to switch or Esc to cancel, even if you erase the filter. This lasts for the current picker session.

Settings → Behavior → Sticky picker keeps the picker open without typing. Settings → Hotkeys → Sticky toggle binds a separate hotkey that flips sticky on or off at runtime.

## Updates

Built-in. Daily background check. Settings → About → Check for Updates for manual. EdDSA-signed appcast via Sparkle.

## Roadmap

[switch-dev.sanyamgarg.com/development](https://switch-dev.sanyamgarg.com/development/).

## Development checks

Run `bash Tests/run-regressions.sh` on macOS with Swift installed. The checks exercise picker selection, navigation, close handling, MRU retention, exclusions, display filtering, sticky typing, and thumbnail scheduling. Add `--benchmark` to compare repeated cached filter reads with rebuilding the search results. Window enumeration, screenshots, and actions use test fixtures; the checks do not activate or close real windows. Build and test the full app with Xcode to verify Accessibility and UI integration.

## License

[FSL-1.1-MIT](LICENSE.md). Source-available. Free for any non-competing use. Converts to MIT on May 6, 2028.

---

© 2026 Sanyam Garg
