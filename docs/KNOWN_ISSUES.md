# Known Issues

## Current limitations

1. **Manual loudness validation** still required by a human (unit tests cannot prove perceived volume).
1b. **Must enable「控制」** before per-app or master gain affects that app. Master slider never changes system-wide volume.
1c. **Mute path**: sessions use `CATapMuteBehavior.muted` so original hardware playback is silenced while the tap exists; only the gain-controlled wet path should be audible. If sound continues after volume 0 with control ON, check Audio Capture permission and process membership (browsers/helpers).
2. **App Sandbox disabled** — Process Tap + aggregate path is non-sandboxed for reliability; App Store packaging TBD.
3. **Permission pane wording** varies by macOS version; deep-links are best-effort.
4. **Format edge cases** — IOProc assumes float32 buffers from the aggregate; unusual layouts may need mapping.
5. **Tap auto-start** may delay first audio until the target process produces samples.
6. **No >100% gain** by design in v0.2.
7. **Multiple private aggregates** each holding the default output can stress some devices; if glitches appear under many simultaneous controls, consider a shared mixer redesign later.
8. **Force-quit** still relies on HAL releasing private taps/aggregates; normal quit path is explicit and preferred.

## Risks / system constraints

- Process Tap APIs require macOS **14.2+**.
- Some apps/protected audio paths may not be tappable.
- TCC / system audio recording permission may block tap creation; failure surfaces in the row and footer.
- System master volume still scales the hardware stage for everyone — FloatMix only changes relative pre-mix gain for controlled apps.

## Not bugs

- Unit tests do not play audio.
- Untapped apps are unaffected (expected).
- System volume HUD is not driven by FloatMix sliders (expected — we do not fake per-app control that way).
