# Aurora

A music player for macOS, built from scratch in Swift. It plays the MP3s you already own, looks good doing it, and never phones home.

Aurora is a native app (SwiftUI + AVFoundation). No account, no subscription, no cloud: it plays the files on your Mac and stays out of your way.

## What you can do with it

- **Play your local music.** Point it at a folder of MP3s, or let it scan your Music folder, and you have a library.
- **Playlists.** Group your songs the way you like.
- **Transport, shuffle, and repeat.** Play, pause, next, previous, and a scrubber you can drag. Shuffle plus repeat (off / all / one).
- **Crossfade.** The current track fades out as the next fades in, so there is no dead air between songs.
- **A spectrum visualizer.** 25 frequency bands drawn like a vintage VFD tube meter, with "gravity peaks" that hold their height for a beat before falling.
- **It keeps your screen awake** while a song plays, so the Mac does not fall asleep mid-track, and it sleeps normally when nothing is playing.

## What you need

- **macOS 13 (Ventura) or later.**
- **Apple Silicon** (an M1, M2, M3, or M4 Mac). This is a native ARM build.
- Some MP3 files.

## Getting Aurora

### The easy way: download the app

1. Get the latest build from the **Releases** page of this repository. It is a `.zip` containing `Aurora.app`.
2. Unzip it and drag `Aurora.app` into your **Applications** folder.
3. **First launch (one time only):** Aurora is built on a Mac and signed for local use, so macOS does not yet know who to trust. Do not double-click it. Instead, **right-click (or Control-click) `Aurora.app` and choose Open**, then click **Open** in the dialog that appears. That is the whole dance. After that it opens normally, forever.

   It is safe to open: the code is all here under open source, the app makes no network connections, and it never uploads anything. Feel free to read through it before you open it, too.
4. When Aurora asks for your **Music folder** on first run, click **Allow**. If your music lives somewhere else, or you would rather not grant folder access, click **Import** and pick your files or folders directly.

### The tinkerer way: build it yourself

You will need Xcode 15 or newer (the Command Line Tools are enough), on macOS 13+.

```bash
# clone this repository, then:
cd aurora
./build.sh release        # or: ./build.sh debug
open build/Aurora.app
```

The build script compiles the Swift sources, assembles a proper `.app` bundle, and self-signs it for local use. The built app lands in `build/`.

## Using it

- **Add your music.** On first launch, allow the Music folder or use Import. From then on the library remembers your files, so you do not have to re-add them.
- **Playlists.** The **+** in the sidebar creates one. Drag songs in, or right-click a song and choose *Add to Playlist*.
- **The visualizer.** Three knobs live in Settings:
  - **Peak Hang Time** (default 150 ms): how long a peak holds before it falls.
  - **Fall Acceleration** (default 0.8): how fast the falling peaks drop.
  - **Blend Length** (default 1.2 s): how long the crossfade between songs lasts.
- **Keyboard.** **Space** is play/pause, anywhere in the app. Everything else works with the mouse.

## Settings

| Setting | Default | Range |
|---|---|---|
| Theme color | Aurora cyan | 6 presets, or a custom hex value |
| Peak color | Dark blue | 6 presets, or a custom hex value |
| Peak Hang Time | 150 ms | 0–500 ms |
| Fall Acceleration | 0.8 | 0.1–5.0 |
| Blend Length | 1.2 s | 0–5 s |

You can save a whole combination as a **color pack** and switch between packs from the settings popover. Everything is stored on your Mac and persists between launches.

## Privacy

Aurora is completely local.

- Your library (titles, artists, durations) is saved in `~/Library/Application Support/com.aurora.player/library.json`.
- Playlists and settings live in the normal per-app storage macOS gives each program.
- There is no analytics, no cloud sync, and no network access of any kind.

## Troubleshooting

- **"macOS can't open Aurora"** — that is the first-launch trust prompt, not a real problem. Right-click the app, choose **Open**, then **Open** again (see Getting Aurora above). Do it once and it is remembered.
- **"My music folder will not open"** — if macOS blocks the Music folder for privacy, use the **Import** panel to point straight at your files or folders.
- **"No sound"** — check your Mac's system volume and that the right output device is selected. Aurora plays through whatever the system uses.

## For developers

The app is a single Swift package. The layout:

```
Sources/Aurora/
  AuroraApp.swift            @main entry, commands, and the space-bar shortcut
  AppModel.swift             The orchestrator: wires the subsystems together
  QueueManager.swift         Play-queue + transport (queue, position, shuffle,
                             repeat/blend, advance, next/previous)
  PlaybackEngine.swift       AVAudioEngine: two crossfade channels, per-channel mixers
  Spectrum.swift             vDSP FFT pipeline: 25 bands + gravity-peak physics
  Library.swift              ~/Music scan, tag/duration probe, playlist persistence
  Settings.swift             Persisted theme + physics defaults
  SettingsPopover.swift      Settings UI (theme, hang time, acceleration, blend)
  VisualizerView.swift       TimelineView + Canvas VFD rendering
  TransportStrip.swift       Now-playing + transport controls + scrubber
  Models.swift               Song / Playlist / RepeatMode types
  Sidebar.swift              Sources, playlists, and the song list display
  SongTable.swift            AppKit NSTableView song list (SwiftUI rows, fast scroll)
  DisplaySleepGuard.swift    IOKit assertions: keep the display awake while playing
  GeoReporter.swift          Debug-only frame/geometry reporters

build.sh                     Build + bundle repackaging (debug or release)
aurora-dev.sh                Debug runner that injects the environment hooks
tools/                       Development helpers (quicktest, FFT check, icon gen)
Resources/                   App icon and bundle metadata
```

### Development tooling

- `./tools/quicktest.sh` runs an unattended UI regression suite: it builds a throwaway library of 24 sine tones, launches the app in a fixed window, and drives it with synthesized events (row taps, scroll, right-click menu, mid-blend seek, next/previous, space-pause, the sleep guard, rescan, settings, color packs, playlists), plus visual captures. It snapshots and restores your real defaults and quits the test instance when done. Note that it plays audio and wakes the display, so you will hear and see it.
- `swiftc -O tools/fft_test.swift -o /tmp/fft_test && /tmp/fft_test` cross-checks the hand-rolled FFT against vDSP on a known tone and deterministic noise.

Most development hooks are off by default and turn on with `AURORA_DEBUG=1`. `aurora-dev.sh` layers a few more around the built binary for local smoke tests.

### Roadmap

A few things I still want to do: a proper unit-test suite (which needs splitting the audio and spectrum engines into testable pieces), merging playlists into the library file, and replacing a couple of deprecated macOS 13 APIs with their newer counterparts. If one of these bugs you, an issue is welcome.

## License

Aurora is released under the [MIT License](LICENSE). Use it, modify it, distribute it.

---

Built for the love of it. Open an issue if something is off, or just to say hi.
