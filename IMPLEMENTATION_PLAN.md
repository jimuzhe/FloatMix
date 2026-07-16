# FloatMix Implementation Plan

## Status legend

- [x] done (code present + build attempted)
- [~] partial
- [ ] not started

---

## Phase 0 — Repository & architecture

- [x] Inspect environment (macOS 15.7.4, Xcode 26.2, Swift 6.2)
- [x] Read Core Audio headers: `CATapDescription`, `AudioHardwareTapping`, aggregate/tap keys, process properties
- [x] Write `ARCHITECTURE.md`
- [x] Create XcodeGen project + targets
- [x] Minimal app shell (evolved into product mixer UI)

## Phase 1 — Single-app real volume proof

- [x] Process object enumeration (`kAudioHardwarePropertyProcessObjectList`)
- [x] Create process tap with `mutedWhenTapped`
- [x] Create private aggregate (output device + tap)
- [x] IOProc gain path: `input × appGain × masterGain` with smoothing + clip
- [x] Safe teardown of tap / aggregate / IOProc
- [x] Validation UI (superseded by multi-app mixer UI)
- [x] Unit tests for gain/mute/prefs/OSStatus/clip
- [x] `docs/MANUAL_AUDIO_TESTS.md`
- [ ] **Real-device manual verification** (must be run by human with playing apps)

## Phase 2 — Multi-app mixer

- [x] Multiple simultaneous taps (one `ProcessTapSession` per logical app)
- [x] Shared master gain applied to all sessions
- [x] Per-app peak meters
- [x] Auto-discover new audio producers while running (1s discovery poll)
- [x] Per-app control toggle + auto-control resume

## Phase 3 — App identity & helpers

- [x] Merge Chrome/Electron/WebKit helper processes under main bundle
- [x] Persist volume / mute / pin / autoControl by bundle ID
- [x] Hide self + internal Core Audio clients

## Phase 4 — Menubar product UI

- [x] `MenuBarExtra` window-style panel (primary UI)
- [x] Optional standalone `Window` + Settings scene
- [x] Polished list UI, inactive toggle, pin, peak meters

## Phase 5 — Permissions & onboarding

- [x] Usage description present
- [x] First-launch onboarding overlay
- [x] Deep-link helper for Privacy & Security panes

## Phase 6 — Persistence & recovery

- [x] Preferences store by bundle ID (+ master volume, show inactive, onboarding)
- [x] Sleep/wake observers → debounced session rebuild
- [x] Default-output device listener → debounced session rebuild
- [x] Quit path stops all sessions / destroys taps & aggregates

## Tests

- [x] Gain / mute / clamp / clip / OSStatus / prefs unit tests
- [x] Helper merge + logical app collapse tests
- [x] Discovery smoke tests (raw + logical)
- [x] State-machine lifecycle tests
- [ ] Manual matrix in `docs/MANUAL_AUDIO_TESTS.md` (human)

## Changelog of progress

### 2026-07-15 (Phases 2–6)

- Multi-session `AudioEngineController` with per-app gains/peaks and shared master
- Helper-process merge wired into discovery/UI; multi-process mixdown per logical app
- Menubar product UI + Settings + onboarding
- Output device change + sleep/wake rebuild
- **BUILD SUCCEEDED** / **TEST SUCCEEDED** — 32 unit tests, 0 failures
- Version bump to **0.2.0**

### 2026-07-15 (Phase 1)

- Scaffolded project, architecture, Phase 1 audio path implementation
- Process discovery smoke tests, terminate cleanup
