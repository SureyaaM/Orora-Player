# Aurora — macOS Music Player

A native macOS desktop music player built with SwiftUI and AVFoundation,
featuring a real-time 25-band FFT spectrum visualizer driven by the Accelerate
framework (`vDSP_fft_zrop`), with gravity-peak physics and crossfade blend.

**Requirements:** macOS 13+ (Swift 5 language mode via `swift-tools-version: 5.9`).
All build/run tools are bundled with Xcode Command Line Tools — no external SDKs.

## Build & run

```bash
# Debug (default) or release build + bundle repackaging:
./build.sh debug     # → opens build/Aurora.app
open build/Aurora.app

# Optimised release bundle (code-signed, icon optional):
./build.sh release
```

For quick local smoke testing (no rebuild needed):

```bash
./aurora-dev.sh
```

The debug runner injects the `AURORA_IMPORT` / `AURORA_DEBUG` environment hooks
(see below) around the already-built debug executable.

## Delivery

Copy `build/Aurora.app` into `/Applications`. The bundle is self-contained and
code-signed for local use (`codesign --force --deep --sign -`), with an
optional `AppIcon.icns` when the icon has been generated.

## Features

- **Library scan** of `~/Music` (recursive, `.mp3` + `audio/mpeg` content types)
  plus an import panel with fallback when `~/Music` is inaccessible. Playlists
  store references only — original files are never copied (cross-platform).
- **Transport**: Play / Pause / Next / Previous, scrubber with drag-to-seek,
  Shuffle and Repeat (off / all / one) toggles.
- **Blend songs (crossfade)**: on by default. The active track fades out while
  the next fades in, eliminating the silent gap between tracks. Repeat-one loops
  back onto itself with a seamless crossfade; manual Next/Previous use
  `min(blendSecs, 0.5)` crossfade and reset the blend arm state.
- **Spotify-style song list**: the song list is an AppKit `NSTableView` whose
  rows host SwiftUI content. The row container is the click target (a click
  plays by the row's own index and works even when the window is not the active
  one — one click is never swallowed into mere window activation); the visuals
  are a passive, hit-test-invisible layer. Right-click opens a per-row context
  menu. This sidesteps the stale-hit-box desync that lazy SwiftUI lists suffer
  after a scroll (click row 3, song 5 plays) and keeps real trackpad scroll
  fully functional.
- **Display stays awake while playing**: IOKit power assertions hold the
  display open for the duration of playback and are released on pause/stop, so
  an idle machine can still sleep normally when nothing plays (movie-style
  behavior; the screen-saver idle clock is kept reset while a track plays).
- **25-band VFD spectrum visualizer**: 2048-sample periodic-Hann real-signal FFT
  (real input → natural-order output), folded into 25 log-spaced bands from
  20 Hz to 20 kHz. Drawn as vintage VFD columns with 10 segment dividers per
  column and a glow pass.
- **Gravity Peak mode**: columns snap instantly to raw FFT; peak blocks track the
  maximum, hold for configurable Hang Time (0–500 ms), then accelerate down at
  configurable acceleration until they collide and rest on the column.
- **Settings**: Theme dropdown (Aurora, Amber, Green Phosphor, Plasma Purple,
  Ruby, Custom with exact `#RRGGBB` hex inputs), Peak Hang Time slider
  (default 150 ms), Fall Acceleration slider (default 0.8 px/frame²), and Blend
  Length slider (default 1.2 s).

## Settings & defaults

| Setting | Default | Range |
|---|---|---|
| Main Column Color | `#00E5FF` (cyan) | Theme presets or Custom hex |
| Peak Block Color | `#0B3B8C` (dark blue) | Theme presets or Custom hex |
| Peak Hang Time | 150 ms | 0–500 ms |
| Fall Acceleration | 0.8 px/frame² | 0.1–5.0 |
| Blend Length | 1.2 s | 0–5 s (crossfade) |

All settings persist via `@AppStorage`.

## Project layout

```
Sources/Aurora/
  AuroraApp.swift            @main entry, commands + shortcuts
  AppModel.swift             Shared state: playback + library + settings + spectrum
  PlaybackEngine.swift       AVAudioEngine, two crossfade channels (per-channel mixers)
  Spectrum.swift             vDSP_fft_zrop pipeline, 25 bands + gravity-peak physics
  Library.swift              ~/Music scan, probe tags/duration, playlist persistence
  Settings.swift             Persisted theme + physics defaults (AppStorage)
  SettingsPopover.swift      Theme, hang time, acceleration, blend length UI
  VisualizerView.swift       TimelineView + Canvas VFD rendering (60 Hz physics clock)
  TransportStrip.swift       Now-playing + transport controls + scrubber
  Models.swift               Song / Playlist / RepeatMode
  Sidebar.swift              Sources, playlists, SongListView, SongRow (display-only)
  SongTable.swift            NSTableView song list: row container = input target,
                             pooled SwiftUI rows, scroll + context menu + geometry
  DisplaySleepGuard.swift    IOKit assertions: display awake while playing
  GeoReporter.swift          Debug-only frame reporters (AURORA_DEBUG)
build.sh                     Build + bundle repackaging (debug/release)
aurora-dev.sh                Debug runner with AURORA_IMPORT/AURORA_DEBUG hooks
tools/fft_test.swift         Differential test: vDSP vs hand-rolled FFT (magnitudes)
tools/make_icon.swift        Generates 10 iconutil PNGs from CoreGraphics drawings
tools/quicktest.sh           One-call unattended UI regression suite (sine tones)
tools/aurora_*.swift         Dev probe helpers quicktest uses (click/scroll/key/…)
```

## Quick test (unattended UI regression)

```bash
./tools/quicktest.sh
```

Builds a throwaway 24-song library of short sine tones, launches the app with a
deterministic window frame, and exercises the UI with synthesized events —
single-click row play, scroll + what-you-see-is-what-you-click, right-click
menu, mid-blend seek, next/previous, space pause with frozen clock, the
display-sleep guard, refresh rescan, settings popover, color pack, playlist
creation — plus visual captures for review. It snapshots and restores the
app's defaults and saved window state, and quits the test instance at the end.

## Verification (vDSP pipeline)

`tools/fft_test.swift` compares the app's hand-rolled Cooley–Tukey FFT against
vDSP (`vDSP_fft_sp_forward` and `vDSP_fft_zrop`) on a 1000 Hz sine @ 48 kHz and
deterministic noise:

```bash
swiftc -O tools/fft_test.swift -o /tmp/fft_test && /tmp/fft_test
```

Expected: 1000 Hz tone peaks at natural bin 42/43 (N = 2048, 48 kHz) with
near-zero max|Δ magnitude — confirming the natural-order layout and that
`vDSP_fft_zrop` is used correctly (slot 0 = DC + Nyquist packaged; slot k holds
X[k], with `mags[0]` re-derived as DC alone).

## Environment hooks

- **AURORA_IMPORT** (space-separated paths) — imports those files and
  auto-plays the first on launch. Used by `aurora-dev.sh` for smoke testing:
  ```bash
  AURORA_IMPORT="/path/to/song.mp3 /another/path.mp3" ./aurora-dev.sh
  ```
- **AURORA_DEBUG** — enables the in-app debug log (the log above is the quiet
  per-push line); combined with **AURORA_DEBUG_FILE** it writes to that path
  instead of the console. The log is the regression oracle for the UI probes:
  row taps (`trigger=tableclick idx=N`), right-click menus, and 1 Hz row
  geometry reports for the song list.
- **AURORA_DATA_DIR** — relocate the app's data directory (library/playlist
  JSON + defaults are unaffected; used by the quick test to run against a
  throwaway library).
- **AURORA_WINDOW** (`x,y,w,h`) — launch the main window at an exact screen
  frame, for deterministic automated UI runs.
- **AURORA_MUSIC_ROOT** — scan this folder instead of `~/Music` on launch.
- **AURORA_SCROLL_TO** — scroll the song list so the given 0-based row is at
  the top (dev/oracle helper; the row geometry reporter confirms the result).
- **AURORA_POP_CONTROL** (`1`) — open the settings popover on launch.

## ~/Music access (TCC)

On first launch macOS will prompt for permission to read `~/Music`. If the
prompt is denied or the folder is inaccessible, the app offers an import panel
instead (files/folders of `.mp3` files), which persists imported paths across
launches without modifying the originals.
