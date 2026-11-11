# Aurora Player — Handoff (as of 2026-10-02)

Task: complete the native macOS music player in this folder. AVFoundation playback,
Accelerate/vDSP FFT, SwiftUI UI, deliverable = a working `.app` the user can copy to
/Applications. Standing directive from the user: do all file work without asking;
defer approval-needing actions (build/run/install) to a final numbered plan.
NOTE: the Bash permission classifier that was failing in earlier sessions has
RECOVERED (a `find` ran successfully this session), so build/run steps may now just
prompt for approval instead of failing.

## Project state

All sources live in `Sources/Aurora/` (12 files). Package.swift builds
`Sources/Aurora` as executable `Aurora` (swift-tools 5.9, macOS 13+).

### DONE this session (files on disk are the NEW versions)
1. `Sources/Aurora/Spectrum.swift` — REWRITTEN. vDSP pipeline:
   `vDSP_create_fftsetup(2048, FFT_FORWARD)` stored as `fft_complex_setup_t?`;
   periodic Hann (coherent gain 0.5) via `vDSP_vmul` into `fftRe`, `vDSP_vclr` on
   `fftIm`; `runFFT()` prefers `vDSP_fft_zrop(s, real: &fftRe, imag: &fftIm,
   splitout: &fftC, 2048)` + `vDSP_zvabs(fftC, 1, &mags, 1, 1024)` + correction
   `mags[0] = abs(fftC[0].real)` (zrop slot 0 packs DC+Nyquist); hand-rolled
   iterative radix-2 Cooley–Tukey (`static func fft`) is the nil-setup fallback.
   `bands` is now fully private; `step()` (main-thread) snapshots it into
   `private(set) displayBands` under NSLock. `installTap` does mono downmix on the
   audio thread, hops to `analysisQueue`, re-derives sample rate per buffer (the old
   0-rate-format hazard is fixed there). 25 log bands 20 Hz–20 kHz, dB mapping
   norm = 0.5·N·0.8, 60 dB range, instant attack, 0.18 release, gravity-peak
   physics (rise instant, hang, accel fall, collision). AURORA_DEBUG NSLogs band
   min/max/distinct per push.
2. `Sources/Aurora/PlaybackEngine.swift` — REWRITTEN. Two `Channel`s, each
   AVAudioPlayerNode → per-channel AVAudioMixerNode → mainMixerNode (wired ONCE
   with engine-standard format so connect() resamples; no rewiring). Fixes vs the
   old single-shared-fadeTimer version:
   - per-channel 60 Hz `ramp(to:over:)` timers (crossfade = new ramps in + old
     ramps out, both sides move together); `play(url:fade:)` — fade==0 explicitly
     mutes the old channel (old version double-played);
   - `dataEnded` flag: set only in `endSegment()` when a segment's DATA fully
     played back (completion callback `.dataPlayedBack`); `player.stop()` during
     reload can fire a stale completion → rejected via monotonically increasing
     `segmentID` captured in the closure; `endSegment()` hops to main queue;
   - `pause()`/`resume()` iterate BOTH channels (file != nil && !dataEnded) so a
     channel mid-fade survives pause/resume;
   - engine `start()` BEFORE installing the spectrum tap (0-rate-format fix),
     then `spectrum?.installTap(on: engine.mainMixerNode)`; `onFinished` guarded
     by `active === ch && isPlaying`.
   API surface the rest of the app expects: `play(url:fade:)`, `pause()`,
   `resume()`, `seek(to:)`, `setVolume(_:)`, `refreshTime()`, `attachSpectrum(_:)`,
   `onTrackFinished`, `@Published isPlaying/currentTime/duration`.

### STILL OLD — exact remaining edits
(Each file was fully read in an earlier session; RE-READ before editing to match
text, then apply exactly these changes.)

3. `Sources/Aurora/AppModel.swift`:
   a. After `@Published var shuffleOrder: [Int] = []` add:
      `private var blendArmed = false` (reset by any manual play/seek; set true
      after a handoff fires — play() resets it at its top).
   b. Timer 0.25 s → 0.1 s, and inside it call `self?.checkBlendHandoff()` after
      `engine.refreshTime()`.
   c. Add:
      ```swift
      private func resolveNext(after song: Song) -> Song? {
          if settings.repeatMode == .one { return song }
          let next = currentPosition + 1
          if next < queue.count { return songAt(next) }
          return settings.repeatMode == .all ? songAt(0) : nil
      }
      private func checkBlendHandoff() {
          guard settings.blend, engine.isPlaying, !blendArmed,
                engine.duration > 0, let song = currentSong else { return }
          let remaining = engine.duration - engine.currentTime
          guard remaining > 0, remaining <= settings.blendSecs + 0.2,
                let next = resolveNext(after: song) else { return }
          play(song: next, fade: min(settings.blendSecs, max(0.1, remaining)))
          blendArmed = true
      }
      func seek(to t: Double) { engine.seek(to: t); blendArmed = false }
      ```
   d. Rewrite `advance()` to use `resolveNext(after: currentSong)` (queueIndex =
      firstIndex by id; nil → currentSong = nil, engine.setVolume(1)).
   e. `play(song:)` → `play(song: Song, fade: Double? = nil)`: set
      `blendArmed = false` first; `engine.play(url: song.url, fade: f)` where
      `f = fade ?? (settings.blend ? min(settings.blendSecs, 0.5) : 0)`.
   f. In `playPrevious()`: `engine.seek(to: 0)` → `seek(to: 0)`.
   (onTrackFinished wiring, import/panel, playlist code unchanged.)
4. `Sources/Aurora/Settings.swift`: add
   `@AppStorage("blendSecs") var blendSecs: Double = 1.2` after the `blend` line.
5. `Sources/Aurora/SettingsPopover.swift`: insert a "Blend Length" section
   (label + `String(format: "%.1f s", s.blendSecs)` + `Slider(value: Binding(get: { s.blendSecs }, set: { s.blendSecs = $0 }), in: 0...5, step: 0.1)`
   `.tint(s.mainColor)`) after the Fall Acceleration section; add
   `s.blendSecs = 1.2` to the reset-to-defaults action.
6. `Sources/Aurora/VisualizerView.swift`: `spec.bands` → `spec.displayBands`
   (two occurrences; replace_all works).
7. `Sources/Aurora/TransportStrip.swift`: in the scrubber `.onEnded`,
   `app.engine.seek(to: t)` → `app.seek(to: t)`.
8. `Sources/Aurora/Library.swift` (lines ~117–127, WILL NOT COMPILE as-is):
   `let mp3: UTType = UTType(importedAs: "audio/mpeg")` →
   `let mp3 = UTType(importedAs: "audio/mpeg") ?? UTType.audio`;
   filter `(try? url.resourceValues(forKeys: [.contentTypeKey]).contentType == mp3) != nil`
   is logically broken (`.some(false) != nil` is true) →
   `let contentType = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType`
   then `let ok = ext == "mp3" || contentType == mp3`.
   UNCHANGED (verified): Models.swift, ContentView.swift, AuroraApp.swift,
   Sidebar.swift.

### NEW files still to write
9. `build.sh` — bash, `set -euo pipefail`, `cd "$(dirname "$0")"`,
   `CONFIG="${1:-debug}"`, `swift build -c "$CONFIG"`, rebuild `build/Aurora.app`
   (Contents/MacOS + Contents/Resources), copy binary, copy `Resources/Info.plist`,
   `if [ -f Resources/AppIcon.icns ]; then cp …; fi` (IF, not `&&`, because of
   set -e), `codesign --force --deep --sign - build/Aurora.app`.
10. `Resources/Info.plist` — copy of `build/Aurora.app/Contents/Info.plist`
    (CFBundleIdentifier com.aurora.player, NSPrincipalClass NSApplication,
    LSApplicationCategoryType public.app-category.music, …) + add
    `<key>CFBundleIconFile</key><string>AppIcon</string>`.
11. `tools/make_icon.swift` — self-contained CoreGraphics: arg = iconset dir
    (default `Resources/AppIcon.iconset`); for each of the 10 iconutil sizes
    (16/32/64/128/256/512/1024 with the exact names icon_16x16.png …
    icon_512x512@2x.png): bitmap context, rounded-rect dark #0A0E16 background,
    12 cyan #00E5FF rounded bars from fixed heights [0.55,0.8,0.35,1.0,0.65,0.9,
    0.5,0.75,0.4,0.85,0.6,0.45]×0.44·size on baseline 0.82·size, slot = 80%·size/12,
    barW = slot·0.62, glow = 3 stacked passes (width ×2.2 α0.18, ×1.4 α0.4, ×1 α1.0),
    dark-blue #0B3B8C peak blocks over 4 bars; PNG via CGImageDestination.
12. `README.md` — build/run (`./build.sh release`, open build/Aurora.app, or
    `./aurora-dev.sh`), features, settings, layout, fft_test verification,
    ~/Music TCC note (first launch must allow access or use the import panel),
    AURORA_IMPORT/AURORA_DEBUG hooks.

### Verification chain (approval-needing — the plan to hand the user last)
The Bash classifier recovered, so these will prompt rather than fail:
1. `swift build` (debug) — surfaces remaining compile errors (Library.swift UTType
   is the known one; vDSP Swift signatures — esp. `vDSP_zvabs` arg conversion —
   verified by build).
2. `swiftc -O tools/fft_test.swift -o /tmp/fft_test && /tmp/fft_test` — differential
   test of vDSP ordering; expect 1000 Hz tone @ 48 kHz to peak at bin 42/43
   (natural) with max|Δ| ≈ 0. If it shows bit-reversed (168/424), adapt Spectrum's
   `runFFT` magnitude extraction accordingly.
3. `ffmpeg -f lavfi -i "sine=frequency=440:duration=8" -ar 48000 -ac 2 /tmp/aurora_440.aiff`
4. `AURORA_IMPORT=/tmp/aurora_440.aiff AURORA_DEBUG=1 ./aurora-dev.sh` (backgrounded)
   — expect `AURORA push` logs with distinct ≈ 2–3, max near band 11
   (440 Hz); distinct=1 = the old flat-visualizer bug.
5. `./build.sh release`; smoke test via aurora-dev.sh;
6. icon: `swift tools/make_icon.swift && iconutil -c icns Resources/AppIcon.iconset`
   → Resources/AppIcon.icns; rebuild app.
7. Copy `build/Aurora.app` to /Applications (explicit deliverable).
8. Final report: usage, ~/Music permission note, features.

### Key gotchas (don't re-derive)
- vDSP is unnormalized → magnitudes compare 1:1 with the hand-rolled FFT (that's
  why the fft_test is a valid differential test).
- zrop is NATURAL order, slot 0 = DC+Niysquist pack (commented in Spectrum).
- Install the spectrum tap only AFTER `engine.start()` (0-rate format hazard,
  twice-removed: in engine configure and in installTap/push).
- `player.stop()` fires stale completions → segmentID guard is mandatory.
- AppModel `play()` must reset `blendArmed=false` at top, handoff re-sets true
  after the call (0.1 s timer would otherwise double-fire for short tracks).
- `@StateObject` boxing is deliberate ("@State is a macro in this SDK" — Swift
  6.4 CommandLineTools, macOS 26 SDK).
- Build tools all present: ffmpeg, afconvert, iconutil, codesign, sips.
- 23 MP3s in ~/Music; TCC will prompt on first access.
