<div align="center">
  <img src="docs/icon.png" width="112" alt="Conveyor app icon">
  <h1>Conveyor</h1>
  <p><strong>A scrolling window manager for macOS.</strong><br>
  Windows keep the size you gave them. They sit side by side on a strip wider than the screen,<br>
  and you scroll along it instead of shrinking everything to fit.</p>

  <p>
    <a href="https://github.com/mteguhfh/conveyor/releases/latest"><img alt="Download" src="https://img.shields.io/badge/download-.dmg-22d3ee?style=flat-square"></a>
    <img alt="License" src="https://img.shields.io/badge/licence-MIT-6366f1?style=flat-square">
    <img alt="macOS" src="https://img.shields.io/badge/macOS-13%2B-111827?style=flat-square">
    <img alt="Architectures" src="https://img.shields.io/badge/Intel%20%2B%20Apple%20silicon-universal-111827?style=flat-square">
    <a href="https://github.com/mteguhfh/conveyor/actions/workflows/build.yml"><img alt="Build" src="https://github.com/mteguhfh/conveyor/actions/workflows/build.yml/badge.svg"></a>
    <a href="https://www.patreon.com/cw/waladhoolin"><img alt="Support on Patreon" src="https://img.shields.io/badge/Patreon-support-f96854?style=flat-square&logo=patreon&logoColor=white"></a>
  </p>
</div>

![Three full-height windows on a strip, with the next one starting past the right edge](docs/preview.svg)

Conveyor turns each display into one long row of windows. A new window opens next to the
one you are using instead of on top of it, nothing gets squashed to fit, and moving
between apps is a scroll rather than a hunt through a stack.

It is **free, MIT licensed, and runs natively on Intel Macs as well as Apple silicon** —
including the Intel Macs most window managers quietly dropped.

---

## Install

**Download** the latest universal `.dmg` from [Releases](https://github.com/mteguhfh/conveyor/releases/latest),
drag **Conveyor** to *Applications*, and open it.

The build is ad-hoc signed rather than notarised, so on first launch macOS will block it.
Either right-click the app and choose **Open**, or clear the quarantine flag once:

```sh
xattr -dr com.apple.quarantine /Applications/Conveyor.app
```

**First run:** Conveyor asks for the Accessibility permission, which is the only way macOS
lets an app move another app's windows. Enable it in
*System Settings → Privacy & Security → Accessibility*, then use Conveyor from the menu bar.

No SIP changes, no kernel extension, no injected libraries, nothing installed in `/Library`.

## Using it

Windows join the strip of the display they are on. Each one keeps its own width. Scroll the
strip with **⌃ + two fingers**, swipe with **three fingers**, or use the keyboard.

| Action | Shortcut |
| --- | --- |
| Next / previous window | `⌃⌥→` · `⌃⌥←` |
| Wider / narrower | `⌃⌥↑` · `⌃⌥↓` |
| Full width | `⌃⌥F` |
| Quarter / third / half / two thirds | `⌃⌥1` `⌃⌥2` `⌃⌥3` `⌃⌥4` |
| Centre the focused window | `⌃⌥0` |
| Scan windows again | `⌃⌥R` |
| Put every window back | `⇧⌃⌥R` |
| Settings | `⌘,` from the menu |

The scroll modifier, the gap between windows, the default width and auto-focus are all
adjustable in **Settings**. Window widths are remembered per app, as a fraction of the
display, so a layout survives moving between a laptop screen and a monitor.

**Quitting puts everything back.** Every window returns to the frame it had before Conveyor
first saw it. Nothing is closed.

## How it works

Conveyor is a menu bar app with no dock icon, about 1,200 lines of Swift, no dependencies.

| Path | What lives there |
| --- | --- |
| `Sources/ConveyorCore/StripLayout.swift` | Pure strip maths: widths, gaps, offsets, clamping, which slot is centred |
| `Sources/ConveyorCore/Settings.swift` | Settings and per-app width memory, stored as JSON in user defaults |
| `Sources/ConveyorCore/DisplayGeometry.swift` | AppKit ↔ Quartz coordinate conversion, display lookup |
| `Sources/Conveyor/Accessibility.swift` | `AXUIElement` reads and writes, standard-window filter |
| `Sources/Conveyor/AppCore.swift` | The engine: adopt windows, order the strip, apply frames, focus, restore |
| `Sources/Conveyor/InputMonitor.swift` | One `CGEventTap` for scroll and keys, plus the swipe monitor |
| `Sources/Conveyor/MenuBar.swift` | Status item and menu |
| `Sources/Conveyor/SettingsWindow.swift` | SwiftUI settings window |
| `Tests/ConveyorCoreTests` | 28 tests over the layout maths, geometry and settings |

The layout engine is deliberately AppKit-free, so the rules that decide where a window
belongs are unit tested without needing a single permission prompt.

Windows are positioned with the Accessibility API and observed through `AXObserver`
notifications, with a five-second reconciliation pass as a safety net. The strip is not a
window: it is arithmetic. Each window simply gets an x position that may be off-screen.

**Why Intel works here:** the technique needs nothing newer than the Accessibility API, so
there was never a reason to ship one architecture. Conveyor builds `arm64` and `x86_64` into
one binary, and CI runs the test suite on both an Intel and an Apple silicon runner.

## Build from source

Requires Xcode command line tools and macOS 13 or later.

```sh
git clone https://github.com/mteguhfh/conveyor.git
cd conveyor

swift test                      # 28 tests
swift run                       # run from the terminal
./scripts/package.sh            # universal Conveyor.app + DMG in dist/
```

### Stable local signing

An ad-hoc signed app gets a new code identity on every build, and macOS treats
it as a different app, so the Accessibility grant resets after each rebuild.
Create a local self-signed identity once:

```sh
./scripts/dev-signing.sh          # prints a certificate hash
SIGN_ID="<that hash>" ./scripts/package.sh
```

Rebuilds then keep the permission. Nothing is notarised and nothing leaves the
machine; delete the certificate in Keychain Access to undo it.

For a public release, sign with a Developer ID instead:

```sh
SIGN_ID="Developer ID Application: Your Name (TEAMID)" ./scripts/package.sh
```

The app icon is generated from code, not a binary asset:

```sh
swift scripts/make-icon.swift   # writes Resources/AppIcon.icns
```

## Known limits

- **A scrolled-past window leaves a thin edge on screen.** macOS keeps at least 40
  points of every window on the display, so a window pushed past the edge shows a 40 point
  sliver. Nothing short of disabling SIP lifts that rule, and Conveyor does not
  disable SIP. In practice the sliver reads as the neighbouring window peeking, which is
  the effect the strip is going for anyway.
- Windows on another Space join the strip when you switch to that Space. Conveyor does not
  move windows between Spaces.
- A few apps clamp their own window size (some Electron apps and anything with a fixed
  aspect ratio). Those windows stay where their app insists.
- Full-screen windows are left alone; Space switching is macOS's job.
- Ad-hoc signed builds reset the Accessibility grant whenever the binary changes. Use
  `scripts/dev-signing.sh` or a Developer ID if you rebuild often.

## Roadmap

- [ ] Drag the seam between two windows to resize both
- [ ] Per-app strip rules (always left, always quarter width)
- [ ] Named layouts you can recall with one shortcut
- [ ] Smooth animated scroll instead of instant frames
- [ ] Homebrew cask
- [ ] Real notarised release

## Contributing

Issues and pull requests are welcome. Keep the layout maths in `ConveyorCore` and covered by
a test, and keep the UI out of the engine. Run `swift test` before opening a PR.

## Support

Conveyor is free and stays MIT licensed. If it saves you time, you can support its
development on [Patreon](https://www.patreon.com/cw/waladhoolin).

## Licence

MIT — see [LICENSE](LICENSE).

Conveyor is an independent project, not affiliated with Apple or with any other window
manager. The name is used here for a free, open-source tool.
