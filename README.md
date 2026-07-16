# FloatMix

macOS **per-app volume mixer** powered by public **Core Audio Process Taps** (macOS 14.2+).

FloatMix is a real process-tap based controller — it does **not** fake per-app volume by driving the system master volume.

![Platform](https://img.shields.io/badge/macOS-14.2%2B-blue)
![Swift](https://img.shields.io/badge/Swift-6-orange)
![License](https://img.shields.io/badge/License-MIT-green)

## Features (v0.3.1)

- **System volume** = real macOS hardware/system volume
- **Per-app volume** via Core Audio Process Tap (mute / gain / peak meter)
- Multi-app simultaneous control
- Pin + auto-control preferences (by bundle ID)
- Helper-process merge for browsers / multi-process apps
- Control Center–style menu bar panel (custom rounded glass shell)
- Independent main mixer window (traffic lights + frosted glass)
- Output-device change & sleep/wake session rebuild
- Chinese UI + first-run privacy guidance
- Optional **hide Dock icon** (menu-bar accessory mode)

## Requirements

- macOS **14.2+**
- Xcode 15+ (tested with Xcode 26.x)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)

## Permission

FloatMix needs **Screen & System Audio Recording** (system audio capture) so Process Taps can capture per-app audio.

Path example:

`System Settings → Privacy & Security → Screen & System Audio Recording`

Audio is processed **only on this Mac** to adjust loudness in real time. FloatMix does **not** record, save, or upload audio.

## Build

```bash
# Generate Xcode project
xcodegen generate

# Debug build
xcodebuild -scheme FloatMix -configuration Debug -destination 'platform=macOS' -derivedDataPath build/DerivedData build

# Unit tests
xcodebuild -scheme FloatMix -destination 'platform=macOS' -derivedDataPath build/DerivedData test

# Run
open build/DerivedData/Build/Products/Debug/FloatMix.app
```

## Usage

1. Launch FloatMix
2. Grant system audio capture permission when prompted / in System Settings
3. Click the menu bar speaker icon for the compact mixer
4. Or use the main window for a fuller layout
5. Toggle **控制** on an app, then adjust its slider / mute

## Architecture

- `ProcessDiscoveryService` — enumerate audio processes
- `HelperProcessMerger` — merge multi-process apps
- `ProcessTapSession` + `AudioEngineController` — tap + render path
- `SystemVolumeController` — real system/master volume
- `MenuBarPanelController` — custom status-item panel
- `MainWindowController` — glass main window

More detail: [ARCHITECTURE.md](./ARCHITECTURE.md), [IMPLEMENTATION_PLAN.md](./IMPLEMENTATION_PLAN.md), [docs/MANUAL_AUDIO_TESTS.md](./docs/MANUAL_AUDIO_TESTS.md), [docs/KNOWN_ISSUES.md](./docs/KNOWN_ISSUES.md).

## Honesty table

| Claim | State |
|-------|--------|
| Builds & unit tests | Verified |
| Real system volume | Verified via Core Audio virtual main volume |
| Real per-app Process Tap path | Implemented (manual listening recommended) |
| App Store sandbox packaging | Not done |
| Notarization | Not done in this open-source release |

## License

MIT — see [LICENSE](./LICENSE).
