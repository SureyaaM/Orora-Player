// PlaybackEngine.swift — AVAudioEngine with two crossfade channels.
//
// Architecture (macOS): two AVAudioPlayerNodes, each into its own
// AVAudioMixerNode, both into the mainMixerNode. The spectrum taps the
// mainMixer, so it sees the mixed (crossfaded) signal. Per-channel mixers
// give independent volume for the crossfade ramp; the mainMixer is the master.
//
// AVPlayer cannot be an engine node (it routes straight to the system), so it
// is not usable here — AVAudioPlayerNode is what decodes audio into the graph.
//
// Crossfades ramp PER CHANNEL (each channel owns its ramp timer), so the two
// sides of a blend always move together. A segment is "ended" only when its
// data fully played back; a reschedule/stop fires stale completions that are
// rejected via a per-channel segment id.
import AVFoundation
import Foundation

/// One crossfade channel: an AVAudioPlayerNode into a per-channel mixer.
final class Channel {
    let player = AVAudioPlayerNode()
    let mixer  = AVAudioMixerNode()
    var file: AVAudioFile?
    var sampleRate: Double = 44100
    var onFinished: (() -> Void)?

    /// True once the currently-scheduled segment's data has fully played back.
    /// Lets the engine tell a natural track end from a channel being reloaded.
    private(set) var dataEnded = false

    /// Bumped on every (re)schedule. `player.stop()` may fire a completion for
    /// the superseded segment; that callback captures the OLD id and is rejected.
    private var segmentID = 0

    /// 60 Hz volume-ramp timer for this channel (ramps run per channel so a
    /// crossfade fades both sides independently).
    private var rampTimer: Timer?

    deinit { rampTimer?.invalidate() }

    /// The scheduled segment's data has fully played back. Main thread.
    private func endSegment() {
        cancelRamp()
        dataEnded = true
        onFinished?()
    }

    /// Schedule `file` from `seconds` and start playing it.
    private func schedule(_ file: AVAudioFile, from seconds: Double) {
        sampleRate = file.processingFormat.sampleRate
        let start = AVAudioFramePosition(max(0, seconds * sampleRate))
        let remaining = AVAudioFrameCount(max(0, file.length - start))
        cancelRamp()
        dataEnded = false
        segmentID += 1
        let id = segmentID
        player.stop()   // may fire a completion for the old segment → stale, rejected
        player.scheduleSegment(file, startingFrame: start, frameCount: remaining,
                               at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            guard let self, self.segmentID == id else { return }   // stale callback
            DispatchQueue.main.async { self.endSegment() }
        }
        player.play()
    }

    /// Load `file`, play from `seconds`.
    func load(_ file: AVAudioFile, from seconds: Double) {
        self.file = file
        schedule(file, from: seconds)
    }

    /// Reschedule from `seconds` (used for seek). Keeps playing.
    func seek(to seconds: Double) {
        guard let file else { return }
        schedule(file, from: seconds)
    }

    /// Linear volume ramp on this channel's mixer, at 60 Hz (main thread).
    func ramp(to target: Float, over secs: Double) {
        cancelRamp()
        if ProcessInfo.processInfo.environment["AURORA_DEBUG"] != nil {
            SpectrumAnalyzer.debugLog(String(format: "AURORA ramp start target=%.2f over=%.2f isMain=%d cur=%.2f",
                                       target, secs, Thread.isMainThread ? 1 : 0, mixer.volume))
        }
        guard secs > 0.01 else { mixer.volume = target; return }
        let steps = max(2, Int(secs * 60))
        let start = mixer.volume
        var i = 0
        rampTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            i += 1
            let f = min(1, Double(i) / Double(steps))
            self.mixer.volume = start + (target - start) * Float(f)
            if i == 1, ProcessInfo.processInfo.environment["AURORA_DEBUG"] != nil {
                SpectrumAnalyzer.debugLog(String(format: "AURORA ramp first step isMain=%d vol=%.3f", Thread.isMainThread ? 1 : 0, self.mixer.volume))
            }
            if f >= 1 { t.invalidate() }
        }
    }

    func cancelRamp() {
        rampTimer?.invalidate()
        rampTimer = nil
    }

    /// Current position in seconds (0 when not rendering).
    var time: Double {
        guard let last = player.lastRenderTime,
              let pt = player.playerTime(forNodeTime: last),
              pt.sampleRate > 0 else { return 0 }
        return max(0, Double(pt.sampleTime) / pt.sampleRate)
    }
}

final class PlaybackEngine: ObservableObject {
    @Published private(set) var isPlaying = false
    @Published private(set) var currentTime: Double = 0
    @Published private(set) var duration: Double = 0

    /// Fired on the main queue when the ACTIVE track's data ends.
    var onTrackFinished: (() -> Void)?

    private let engine = AVAudioEngine()
    private let channelA = Channel()
    private let channelB = Channel()
    private var active: Channel!
    private var spectrum: SpectrumAnalyzer?

    init(spectrum: SpectrumAnalyzer? = nil) {
        self.spectrum = spectrum
        active = channelA
        configure()
    }

    /// Wire the spectrum analyzer to the main-mixer tap (call after the analyzer exists).
    func attachSpectrum(_ s: SpectrumAnalyzer) {
        spectrum = s
        s.installTap(on: engine.mainMixerNode)
    }

    private func configure() {
        // Bootstrap wiring with the (placeholder) pre-start format: the engine
        // refuses to start an unconnected graph. These are re-connected below
        // with the REAL post-start format.
        let pre = engine.mainMixerNode.outputFormat(forBus: 0)
        for ch in [channelA, channelB] {
            engine.attach(ch.player)
            engine.attach(ch.mixer)
            engine.connect(ch.player, to: ch.mixer, format: pre)
            engine.connect(ch.mixer, to: engine.mainMixerNode, format: pre)
            ch.mixer.volume = (ch === channelA) ? 1 : 0
            ch.player.volume = 1
        }

        do { try engine.start() }
        catch { SpectrumAnalyzer.debugLog("Aurora: engine failed to start: \(error)") }

        // Start FIRST, then re-wire: before start the main-mixer output format
        // is a 44.1 kHz placeholder, but the device negotiates its real rate
        // at start time (often 48 kHz). Connections made with the pre-start
        // format leave the mixer inputs mismatched against the 48/96 kHz
        // output and Core Audio silently drops them — the engine runs but
        // renders total silence (and the post-start spectrum tap sees zeros).
        let fmt = engine.mainMixerNode.outputFormat(forBus: 0)
        for ch in [channelA, channelB] {
            engine.connect(ch.mixer, to: engine.mainMixerNode, format: fmt)
            // Placeholder: `play()` re-wires each channel's player with the
            // loaded file's own format (rate + channels) before scheduling.
            engine.connect(ch.player, to: ch.mixer, format: fmt)
        }
        spectrum?.installTap(on: engine.mainMixerNode)

        // End-of-track routing. `endSegment` already hops to main; the guard
        // makes a stale completion from a reloaded channel a no-op.
        for ch in [channelA, channelB] {
            ch.onFinished = { [weak self] in
                guard let self, self.active === ch, self.isPlaying else { return }
                self.onTrackFinished?()
            }
        }
    }

    /// Recompute the position readout from the active channel (AppModel's timer calls this).
    func refreshTime() {
        if isPlaying, let a = active { currentTime = a.time }
        objectWillChange.send()
    }

    // MARK: Public transport

    /// Play `url` on the inactive channel, fading it in over `fade` seconds and
    /// fading the current channel out over the same span (a crossfade). With
    /// `fade == 0` the current channel is muted immediately (a hard cut).
    /// `AVAudioEngine` can stop on its own (output-device changes, sample-rate
    /// renegotiation, a failed `start()` after an interruption). A `player.play()`
    /// on a stopped engine looks active but renders silence — so every transport
    /// entry point re-arms the engine first.
    private func ensureEngineRunning() {
        guard !engine.isRunning else { return }
        SpectrumAnalyzer.debugLog("AURORA engine not running — restarting")
        do {
            try engine.start()
            // Re-negotiate formats after a cold start (pre-start formats are
            // stale until the device commits its rate).
            let fmt = engine.mainMixerNode.outputFormat(forBus: 0)
            for ch in [channelA, channelB] {
                engine.connect(ch.mixer, to: engine.mainMixerNode, format: fmt)
            }
        } catch {
            SpectrumAnalyzer.debugLog("Aurora: engine restart failed: \(error)")
        }
    }

    func play(url: URL? = nil, fade: Double = 0) {
        guard let url else { ensureEngineRunning(); resume(); return }
        ensureEngineRunning()
        guard let file = try? AVAudioFile(forReading: url) else {
            SpectrumAnalyzer.debugLog("Aurora: could not read \(url.path)")
            return
        }
        let old = active
        let new = (old === channelA) ? channelB : channelA
        new.file = file
        // Re-wire with the FILE's own format (rate + channel count) so the
        // player always renders what it's scheduled; the channel mixer up- or
        // down-mixes and resamples to the device rate on the way to the main
        // mixer. (A player connected to a fixed 48 kHz stereo format and fed a
        // 44.1 kHz mono file renders silence — channel-count mismatch.)
        engine.connect(new.player, to: new.mixer, format: file.processingFormat)
        new.mixer.volume = 0
        new.load(file, from: 0)   // load() cancels any stale ramp, stops, reschedules
        duration = Double(file.length) / file.processingFormat.sampleRate

        if fade > 0.01 {
            new.ramp(to: 1, over: fade)
            if let old, old.file != nil, !old.dataEnded {
                old.ramp(to: 0, over: fade)
            }
        } else {
            new.mixer.volume = 1
            if let old, old.file != nil, !old.dataEnded {
                old.cancelRamp()
                old.mixer.volume = 0
            }
        }

        active = new
        isPlaying = true
        currentTime = 0
        objectWillChange.send()
    }

    func pause() {
        for ch in [channelA, channelB] {
            if ch.file != nil, !ch.dataEnded, ch.player.isPlaying {
                ch.player.pause()
            }
        }
        isPlaying = false
        objectWillChange.send()
    }

    func resume() {
        ensureEngineRunning()
        var resumed = false
        for ch in [channelA, channelB] {
            if ch.file != nil, !ch.dataEnded, !ch.player.isPlaying {
                ch.player.play()
                resumed = true
            }
        }
        guard resumed else { return }
        isPlaying = true
        objectWillChange.send()
    }

    func seek(to seconds: Double) {
        guard let a = active else { return }
        let target = max(0, min(duration, seconds))
        if a.player.isPlaying || isPlaying {
            a.seek(to: target)
        }
        currentTime = target
        objectWillChange.send()
    }

    func setVolume(_ v: Float) {
        engine.mainMixerNode.volume = min(1, max(0, v))
    }

    /// One-line graph state for AURORA_DEBUG silencing investigations.
    func diagString() -> String {
        func desc(_ ch: Channel, _ name: String) -> String {
            let pf = ch.player.outputFormat(forBus: 0)
            let mf = ch.mixer.outputFormat(forBus: 0)
            let last = ch.player.lastRenderTime
            let pt = last.flatMap { ch.player.playerTime(forNodeTime: $0) }
            let t = pt.map { Double($0.sampleTime) / max(1, $0.sampleRate) } ?? -1
            return "\(name): pFmt=\(Int(pf.sampleRate))/\(Int(pf.channelCount)) mFmt=\(Int(mf.sampleRate))/\(Int(mf.channelCount)) mVol=\(String(format: "%.2f", ch.mixer.volume)) playing=\(ch.player.isPlaying) t=\(String(format: "%.2f", t))"
        }
        let mf = engine.mainMixerNode.outputFormat(forBus: 0)
        return String(format: "MAIN rate=%.0f ch=%d vol=%.2f | %@ | %@ | running=%d",
                      mf.sampleRate, mf.channelCount, engine.mainMixerNode.volume,
                      desc(channelA, "A"), desc(channelB, "B"), engine.isRunning ? 1 : 0)
    }
}
