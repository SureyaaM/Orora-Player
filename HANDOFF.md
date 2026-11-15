# Aurora Player — Handoff (as of 2026-11-15)

A native macOS music player (SwiftUI + AVFoundation + vDSP) at this folder, bundle
`com.aurora.player`. **Everything below is committed and verified.** The user ran the
app manually and reported 10 issues ("W4"); five were fixed + verified this session,
five remain (the big ones — see LEFTOVERS). Resume by reading this file; the todo
list is in §4.

## 1. Build / run / test

```bash
cd "/Users/aurora/Software/Aurora player"      # always QUOTE the space
./build.sh release                             # ~7 s → build/Aurora.app (ad-hoc signed)
open build/Aurora.app                          # how the user launches (Spotlight works too)
bash tools/quicktest.sh                        # full unattended UI test (~2 min)
```

- **quicktest.sh** = the one-call verification harness. Short quiet test tones in a
  `mktemp` root pinned via `AURORA_MUSIC_ROOT`; drives REAL clicks on the app's own
  reported geometry; asserts on the app's gated debug output; **ends paused + quits**
  (user goes to bed — never leave audio playing). Exit 0 = ALL PASS.
  Captures: `/tmp/aurora_led.png` (mid-play), `/tmp/aurora_idle.png` (idle floor),
  `/tmp/aurora_pop.png` (settings popover) — review with vision after every run.
- **Dev run:** `AURORA_IMPORT="<path per line>" AURORA_DEBUG=1 AURORA_DEBUG_FILE=/tmp/x.log ./aurora-dev.sh`
  (imports + auto-plays first file; the debug FILE mirror is required — `open` detaches
  stderr, and unified-log redacts NSLog).
- **Geometry-driven testing protocol:** the `macos-gui-verification` skill (load it).
  The app emits `AURORA geom <name> x= y= w= h=` every 2 s for named controls
  (`btn-settings`, `btn-play/prev/next`, `seek`, `row0..3`) and a 1 Hz
  `AURORA clock t= dur= playing= song=` line; `tools/aurora_winid` prints the window
  origin + CGWindowList id (`id=` — parse that, not `wid=`). Clicks land on reported
  centers + the window's CURRENT origin (re-query; state restoration moves windows).
- Debug lines (AURORA_DEBUG): `play/advance/seek/ramp/pause/resume/clock/diag/geom/scan/union/space-key/init/panel/tap/push`.

## 2. Environment facts (do NOT re-derive)

- 16″ MacBook Pro **M1 Max**, ProMotion display: **currently 120 Hz** (modes 48/50/60/120;
  probe: `~/.hermes/cache/scratch/aurora_hzprobe.swift` — CGDisplayCopyDisplayMode).
  The user's standing condition for 120 Hz work: "only if my M1 Max screen could support
  it" → it does.
- **SDK gotchas (macOS 26/27, Swift 6.4 CLT):** `@State` is a macro that won't load →
  back local view state with `final class X: ObservableObject` + `@StateObject`;
  `NSWindow.showsBaseline` is REMOVED; `UTType(importedAs:)` is non-optional; no
  `kCGImagePropertyICCProfileName`; `CGPath(roundedRect:)` → use `Path.addRoundedRect`.
- AVAudioEngine: install the spectrum tap only AFTER `engine.start()` (0-rate-format
  hazard); the engine can stop itself → `ensureEngineRunning()` re-arms; main-mixer
  format is 44.1 kHz pre-start / 48 kHz post — connect channels to mainMixer ONCE.
- TCC: enumerating ~/Music prompts ("Music folder"); Apple Music prompt likewise.
  The import panel is the fallback path. The user's real library: ~308 songs in
  `~/Downloads` + `~/Software/mp3-downloader/downloads` (`musicRoots.v1` defaults key).
- Terminal rejects `&` in inline commands (backgrounded probes go in script files).
- `write_file` refuses to overwrite files not read in-task (read first, or patch).

## 3. Done — fixed and verified (do not redo)

- **Wave 1** (commits `3360651`…`ed28d0e`): project bootstrap, app icon, build.sh,
  launch-via-`open` fix, GUI end-to-end.
- **Wave 2** (`036f4d5`, `6981ef8`, `7c7c8f6`): full 307-song multi-root scan; 25-col
  full-width LED grid with adaptive rows (8–120); 60 Hz gravity peaks (later 120);
  wall-clock seek; stable per-path song IDs + conservative `resyncQueue()`; idempotent
  `endSegment`; chrome (black transparent titlebar, no grey strip, quit-on-close,
  min-size enforcement); space-key pause via app-level NSEvent monitor + search-field
  focus release; symlink canonicalization (`resolvingSymlinksInPath` at every URL site);
  `resolvingSymlinksInPath` dedupe of /tmp roots.
- **Wave 3** (`af78c5c`): settings button visible on launch (toolbar no longer hidden);
  peak cap ALWAYS drawn at max(peak, lit) clamped to panel; **120 Hz** viz
  (`TimelineView(.animation)` = display rate, physics dt-scaled so 60/120 give identical
  fall speed; timeline pauses when idle, 4 Hz wake check); seek + time readout target the
  **active** channel (mid-blend the louder old song was re-ignited = "seek broken after
  auto-advance"); deterministic sort with path tiebreaker + conservative rescan re-sync
  (= "click row 5, plays 7"); 1 Hz `AURORA clock` debug line; quicktest v3.
- **W4 quick wins (this session — the visual batch):**
  - **W4-1** Peak cap FLOOR: the idle canvas draws a static row of peak caps on the
    bottom row (one per column) — caps fall all the way down and STAY visible with no
    music; pushed up again when audio returns. (VisualizerView `drawFloor`; the idle
    branch no longer blanks the panel.)
  - **W4-3** Settings colors: exactly ONE color well per band color (the duplicate
    well + rectangle pairs were the "two icons" complaint).
  - **W4-6** The "AURORA · 25-BAND SPECTRUM" label is gone (clean display).
  - **W4-8** Sidebar footer (song count + source folders) removed; the toolbar refresh
    button now shows a spinner while a scan runs.
  - **W4-10** Visualizer has no background/bounding box — it IS the app's deep black.
    Bar scaling is derived from canvas size, so nothing about the bars changed.
  - All five verified: quicktest v4 **ALL PASS** + screenshot review (idle floor
    visible, no box, no label, no footer, one well per color in the popover).

## 4. LEFTOVERS — the W4 queue (resume order)

The user's verbatim 10 issues; items 1, 3, 6, 8, 10 are the quick wins above (done).
The five below, in suggested order of attack:

### W4-2 Scan overhaul — next/prev reliability + no prompts at launch (BIGGEST)
User: "playback selection to next/previous still doesn't work reliably … only scan when
I click refresh, only in folders added in settings … save this list so I don't have to
allow access to my music folder and Apple Music every launch."
Current state: `Library.allRoots` = hardcoded ~/Music + settings roots; AppModel init
calls `rescanAsync` at LAUNCH (that's the prompt); refresh button (toolbar) + Library
menu + settings folder add/remove all rescan.
Plan:
- `Library`: persist the FULL song list — new `library.v1` defaults key, DTO
  {id, path, title, artist, album, duration, isImported} (mirror `ImportedDTO`);
  save after every scan completes + after import.
- AppModel init: replace the launch `rescanAsync` with a synchronous
  `library.loadLibrary()` (no folder enumeration → **no TCC prompt at launch**).
- `allRoots`: drop the hardcoded ~/Music; roots = the persisted settings list only.
  First launch (no saved roots, no saved list) → the existing empty-library import
  panel still fires. The settings popover's "built-in ~/Music" line becomes a normal
  addable folder (user opts in; prompt only then).
- Refresh semantics with TCC in mind: per root — accessible → scan is authoritative;
  NOT accessible → KEEP that root's saved entries (`fileExists` can't tell "deleted"
  from "no permission"; dropping them would silently eat the user's library).
- `importURLs`: drop the follow-up `rescanAsync` — update the list in-memory, re-sort,
  `saveLibrary()` (a folder walk after an import re-triggers prompts).
- **Test-harness change (required):** quicktest v3/4 currently relies on the launch
  scan finding the 5 tones. After this change the test must seed `library.v1` with the
  5 tones (or keep a launch scan ONLY when `AURORA_MUSIC_ROOT` is set — simpler, and
  also assert no `AURORA scan finished` line appears before the test clicks refresh).
- Re-verify next/prev after: quicktest row-click + btn-next/btn-prev geometry clicks
  (the queue now never rebuilds under playback, so skips should be gone).

### W4-7 Playlists (half-built — finish it)
Model layer EXISTS (Library: add/remove/rename/delete/persist `playlists.v1`; AppModel:
create/addTo/remove/rename/delete; Sidebar rows + context menus; SongListView resolves
songIDs→songs). Gaps:
- "New Playlist" button is inside `if !playlists.isEmpty` → **hidden until the first
  playlist exists** — the user can never create one. Always show it.
- The playlist-row context menu "Add to…" action is an empty `{}` — wire it
  (needs a song to add; Spotify pattern: song-row context menu already has
  "Add to <name>" per playlist — verify that works, then make the playlist-row
  button a rename shortcut or remove it).
- Verify: create → add songs → relaunch → persisted; select playlist → list shows
  its songs; Play All on a playlist; next/prev inside a short playlist.

### W4-9 Turntable thumbnail + needle animation (biggest visual piece)
Replace the 52×52 rounded-rect placeholder in `TransportStrip` (the
`music.note`/`waveform`/`pause.fill` icon box) with a mini record player:
- Record = disc (concentric groove rings, center label in accent color) that SPINS
  while playing (rotation driven by `engine.currentTime` via the existing 0.1 s timer
  or a small TimelineView; paused = frozen mid-rotation; nothing playing = at rest).
- Tonearm = a capsule pivoting from a point at the disc's upper-right; at rest it sits
  off the disc, playing it rests on the grooves.
- Song-change sequence (a phase state machine in a local `@StateObject` class;
  trigger = `currentSong` changing — manual click, next/prev, AND auto-advance;
  ~1.2 s total): needle lifts (0.3) → old record slides OUT left (0.3) → new record
  slides IN from right (0.3) → needle drops (0.3) → spin resumes.
- The user's words: "anytime I change songs, it should move the needle, remove the
  current one and new record should slide in and then put the needle back and start
  playing."

### W4-4 Color packs (named custom themes, savable/importable)
SettingsPopover new section: name field + "Save" → stores {accentHex, mainHex,
peakHex, hangMs, accel, blendSecs} (colors + physics = a full look) in defaults
`colorPacks.v1` (JSON array); list of packs with one-click APPLY + x to delete;
packs are applied to the live settings (which already persist individually).

### W4-5 Hex-code input for colors
Next to each well (Accent / Bar / Peak): a text field two-way bound to the
`hexString`; accepts `#RGB` and `#RRGGBB` (extend the `Color(hex:)` init to parse
both — check Models/extension file); invalid input keeps the last valid value (dim the
field). Existing pickers stay.

## 5. Standing user preferences (apply to everything)

- Test playback must be SHORT and quiet; unattended runs end **paused + quit**;
  keep the display awake with `caffeinate -u -t N`.
- **Install to /Applications only with explicit approval** (not yet given). The user
  asked "installed vs launching from the project dir?" — answer given: a copy, not a
  registration; recommend the project-folder build while iterating (always current);
  copy to /Applications once stable.
- Spotify behavior as the reference: single-click plays from the left pane; space =
  play/pause; transport = play/pause, prev, next, seek, shuffle, repeat one/all/off
  ONLY; search + queue-position readout ("5/215").
- Colors: theme = accent for icons/buttons only; **background is always OLED black**;
  main = bars, peak = caps — independent controls; never tint the background.
- Do NOT install Spotify for research — mimic from web research.
- Aurora deletes NOTHING without explicit approval (that's for files; the app itself
  must never silently drop library entries — see W4-2 refresh semantics).

## 6. File map (Sources/Aurora/)

- `AuroraApp.swift` — entry, chrome (black transparent titlebar, toolbar visible),
  quit-on-close, min-size enforcement, Library/transport menus.
- `ContentView.swift` — layout: sidebar (240) + [VisualizerView, TransportStrip];
  toolbar: sidebar toggle, settings popover button (`GeoReporter btn-settings`),
  refresh button (spinner while scanning).
- `Sidebar.swift` — Library / Recently Played / Playlists rows, search, Play All,
  SongListView (single-click rows, `GeoReporter row0..3`, context menus).
- `TransportStrip.swift` — now-playing card (the turntable goes HERE), transport
  buttons, Spotify-style scrubber.
- `VisualizerView.swift` — TimelineView (display rate, paused when idle) + Canvas:
  dt-scaled gravity peaks, always-drawn caps, idle FLOOR row, no background.
- `SettingsPopover.swift` — theme presets, accent, bar/peak wells, physics sliders,
  music folders, reset. (W4-4/5 land here.)
- `Settings.swift` — `VisualizerSettings` (@AppStorage: theme, accentHex, mainHex,
  peakHex, hangMs, accel, blend, blendSecs, shuffle, repeatMode, panelColor,
  panelBorder) + presets + `Color(hex:)`/hexString extension.
- `AppModel.swift` — queue/nav (shuffle, repeat, advance, next/prev, blend handoff,
  resyncQueue), space-key monitor, import panel, playlist wiring, 0.1 s timer
  (refreshTime + handoff + objectWillChange + debug clock).
- `Library.swift` — roots, rescan (UTType + extension match, path tiebreaker sort),
  tag/duration probe, stable IDs, imported/recent/playlists persistence.
- `PlaybackEngine.swift` — two AVAudioPlayerNode channels, per-channel ramps,
  wall-clock `Channel.time` (with `pausedAt` exclusion), segment-ID guards,
  `active`-channel seek/time, `ensureEngineRunning`.
- `Spectrum.swift` — vDSP FFT → 25 log bands, instant-attack/release, dt-driven
  peak physics (`step(height:hangMs:accel:dt:)`), `displayBands`/`peaks` under lock,
  `liveLevel`/`maxPeak` for the wake check, `debugLog` (the AURORA_DEBUG file mirror).
- `GeoReporter.swift`, `Models.swift` (Song/Playlist, SourceKind lives in AppModel).

## 7. Git

```
3360651 → ed28d0e → 036f4d5 → 6981ef8 → 7c7c8f6 → af78c5c
```
Next commit (this session's W4 visual batch) lands right after this doc.
Convention: `git -c user.name="aurora" -c user.email="aurora@local" commit`.
`.gitignore` covers build/, .build/, .DS_Store, tools/.aurora_click, tools/.aurora_winid.

## 8. Verification protocol (after ANY change)

1. `./build.sh release` — must be clean.
2. `bash tools/quicktest.sh` — exit 0, review the ok/FAIL lines.
3. Vision-review the three captures (mid-play: caps ride column tops; idle: floor
   row, no box/label/footer; popover: one well per color).
4. Commit with a message naming the issues fixed.

If a quicktest check flakes, fix the TEST's timing model (0.8–0.9 s per click, 1 Hz
clock granularity, async log flush — need ≥1.2 s settle before reading counts), not
the app, unless the log lines prove the app wrong.
