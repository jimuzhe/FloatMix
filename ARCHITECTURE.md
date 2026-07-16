# FloatMix Architecture

## Goal

Per-application volume control on macOS 14.2+ using **public Core Audio Process Tap APIs**, without virtual drivers, private APIs, or faking control via system master volume.

## Audio graph (v0.2 multi-app)

```
App A (+ helpers)  →  Process Tap A (mutedWhenTapped)  →  Aggregate A + IOProc (gain A × master)  ─┐
App B              →  Process Tap B (mutedWhenTapped)  →  Aggregate B + IOProc (gain B × master)  ─┼→ HAL mixes to physical output
App C              →  Process Tap C (mutedWhenTapped)  →  Aggregate C + IOProc (gain C × master)  ─┘
```

Each logical app owns an independent private aggregate writing to the current default output device. The system HAL continues to mix untapped apps normally.

### Why this graph

1. **Process Tap** captures PCM from Core Audio process object(s).
2. **`mutedWhenTapped`** prevents dry+wet doubling.
3. **Private Aggregate Device** joins the tap (input) and real output under one clock domain.
4. **IOProc** applies smoothed gain + hard clip + peak metering (real-time safe).
5. Destroying tap + aggregate restores the original path for that app.
6. **Multi-app** = multiple independent sessions (simpler & more robust than multi-tap channel mapping in v1).

### Helper merging

`HelperProcessMerger` collapses Chrome/Edge/Brave/Arc/WebKit/Electron-style helpers under a canonical bundle ID. The session’s `CATapDescription(stereoMixdownOfProcesses:)` includes all member process object IDs so helper audio is controlled together.

## Module boundaries

| Module | Responsibility |
|--------|----------------|
| `Audio/*` | Core Audio, taps, aggregates, IOProc, discovery, device/sleep monitors |
| `Models/*` | Value types (`LogicalAudioApp`, `MixerAppRow`, prefs) |
| `Support/*` | OSStatus, property helpers, privacy deep-links |
| `UI/*` | SwiftUI mixer panel, onboarding, settings — never called from IOProc |
| `App/*` | Composition root / `AppModel` |

## Real-time rules

Inside `processTapIOProc`:

- No heap allocation / free
- No locks
- No logging
- No SwiftUI / AppKit
- No disk / network
- Gains via plain aligned `Float` stores
- Peak via plain aligned `Float`

## Recovery

| Event | Behavior |
|-------|----------|
| Default output change | Debounced rebuild of all active sessions |
| System wake | Debounced rebuild |
| Quit / Stop All | Destroy IOProc → aggregate → tap for every session |
| Helper membership change | Restart that session with updated object ID list |

## Permissions & privacy

- Info.plist: `NSAudioCaptureUsageDescription`
- Onboarding + Privacy Settings deep-link
- No microphone product path; no disk recording; no upload

## What this is not

- Not Electron/Tauri
- Not system-volume automation
- Not AppleScript key simulation
- Not a virtual audio driver
