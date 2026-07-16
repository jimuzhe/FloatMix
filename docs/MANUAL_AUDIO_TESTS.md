# FloatMix Manual Audio Tests

These tests validate **real** per-app volume behavior. Unit tests cannot prove loudness.

Environment: macOS 14.2+, headphones or speakers, at least two audio-capable apps.

## Prep

1. Build & run `FloatMix` (`open build/DerivedData/Build/Products/Debug/FloatMix.app`).
2. Click the menubar **slider** icon (or use the FloatMix window).
3. Complete onboarding; grant any privacy prompts.
4. Note system output volume; leave it fixed during tests.
5. Start playback in App A and App B.

## T1 — Discovery & helper merge

| Step | Expected | Result | Notes |
|------|----------|--------|-------|
| Open mixer panel | Lists producing apps | | |
| Play Chrome/Edge media | One logical browser row (not many helpers) | | |
| Stop App A | Row eventually leaves (unless Show inactive) | | |

## T2 — Single-app gain

| Step | Expected | Result | Notes |
|------|----------|--------|-------|
| Enable Control on App A | Status shows active session | | |
| App volume 100% | Audible; meter moves | | |
| App volume 30% | Clearly quieter; system volume unchanged | | |
| App volume 0% / mute | Silent for App A | | |

## T3 — Multi-app isolation

| Step | Expected | Result | Notes |
|------|----------|--------|-------|
| Control A at 0%, B uncontrolled | B normal | | |
| Also control B at 50% | Only B quieter among the two | | |
| Master 50% | Both controlled apps scale down | | |

## T4 — Not system volume

| Step | Expected | Result | Notes |
|------|----------|--------|-------|
| Move FloatMix sliders | macOS volume menu indicator does not track them | | |
| Move system volume | Overall hardware level changes (expected) | | |

## T5 — Teardown

| Step | Expected | Result | Notes |
|------|----------|--------|-------|
| Stop Control / Stop All | Audio restores | | |
| Quit FloatMix while controlling | Paths restore | | |

## T6 — Device change & wake

| Step | Expected | Result | Notes |
|------|----------|--------|-------|
| Switch speakers ↔ headphones while controlling | Sessions rebuild; control continues | | |
| Sleep/wake with active control | Rebuild; audio returns | | |

## T7 — Persistence

| Step | Expected | Result | Notes |
|------|----------|--------|-------|
| Set volume, enable Auto, quit, relaunch, play again | Volume restored; auto-control resumes | | |

## T8 — Permission denial

| Step | Expected | Result | Notes |
|------|----------|--------|-------|
| Deny audio capture | Explicit error + Privacy button | | |

## Sign-off

| Tester | macOS | Hardware | Date | Overall |
|--------|-------|----------|------|---------|
| | | | | |
