// VisualizerView.swift — 25-band VFD spectrum with gravity-peak physics
//
// Drawn inside TimelineView(.animation(minimumInterval: nil, paused:)), so it
// redraws at the DISPLAY's refresh rate — 60 Hz, or 120 Hz on the M1 Max
// ProMotion panel. The peak physics is integrated with a real dt (seconds)
// and scaled by the canvas height, so the fall speed is identical at either
// rate: 120 Hz simply makes the peaks fall smoother. When the panel is idle
// the timeline PAUSES (zero CPU, a truly blank panel) and a 4 Hz wake check
// re-arms it the moment audio returns.
import SwiftUI
import Combine

/// Local per-view state (backed by @StateObject; @State is a macro in this SDK).
final class VizLocalState: ObservableObject {
    /// True when the panel is idle → the TimelineView pauses (blank + free).
    /// @Published because the `paused:` parameter is read in body.
    @Published var idle: Bool = true
    /// Wall-clock of the last physics tick. Plain var on purpose: written
    /// from the draw closure every frame, must not trigger re-renders.
    var lastTick: CFTimeInterval? = nil
}

struct VisualizerView: View {
    @EnvironmentObject var app: AppModel
    @StateObject private var local = VizLocalState()

    var body: some View {
        // `paused:` — while idle the timeline emits nothing: no redraws, zero
        // CPU, and the panel stays fully blank (OLED off). When audio starts,
        // the wake check below flips `idle` to false and the timeline resumes
        // at the display's native rate.
        TimelineView(.animation(minimumInterval: nil, paused: local.idle)) { context in
            Canvas { ctx, size in
                // Drive the peak physics from the display tick. dt-based, so
                // 60 Hz and 120 Hz ProMotion produce the same fall speed;
                // scaled by the CANVAS height (an earlier revision scaled by
                // a fixed row height, which made peaks fall ~100× too fast).
                let t = context.date.timeIntervalSinceReferenceDate
                let dt = t - (local.lastTick ?? t)
                local.lastTick = t
                if dt > 0 {
                    app.spectrum.step(height: max(1, size.height),
                                      hangMs: app.settings.hangMs,
                                      accel: app.settings.accel,
                                      dt: dt)
                }
                // Idle → pause the timeline and blank the panel. Only the
                // transition mutates the @Published flag, so a steady
                // playing/idle state never re-enters the render loop.
                let idleNow = !app.engine.isPlaying &&
                    (app.spectrum.peak < 0.003) && (app.spectrum.maxPeak < 0.003)
                if local.idle != idleNow {
                    local.idle = idleNow
                    if idleNow { local.lastTick = nil }   // fresh dt baseline on wake
                }
                // While idle: draw nothing at all (a fully blank panel is
                // exactly what an unlit OLED display is — no ghost segments).
                guard !local.idle else { return }
                draw(ctx: &ctx, size: size)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(app.settings.panelColor)
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .strokeBorder(app.settings.panelBorder, lineWidth: 1)
                )
        )
        .overlay(alignment: .topLeading) {
            Text("AURORA · 25-BAND SPECTRUM")
                .font(.system(size: 9, weight: .bold)).kerning(2)
                .foregroundStyle(Color(hex: "#39445C"))
                .padding(10)
        }
        // Wake check: while the timeline is paused the draw closure never
        // runs, so a 4 Hz timer has to notice audio returning. `liveLevel`
        // reads the analyzer's RAW bands (updated on the audio thread even
        // while the UI is asleep); isPlaying covers the gap before the first
        // analysis hop arrives. Negligible cost while playing (a no-op).
        .onReceive(Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()) { _ in
            if local.idle, app.engine.isPlaying || app.spectrum.liveLevel > 0.001 {
                local.idle = false
                local.lastTick = nil
            }
        }
    }

    private func draw(ctx: inout GraphicsContext, size: CGSize) {
        let settings = app.settings
        let spec = app.spectrum

        let pad: CGFloat = 12
        let w = size.width - pad * 2
        let h = size.height - pad * 2
        guard w > 60, h > 40 else { return }

        let main = settings.mainColor
        let peak = settings.peakColor

        // --- LED-segment geometry (Sony VX-555 / Vio look) -------------------
        // 25 columns of small rounded rectangles, aspect 4:1 (wider than
        // tall), all the SAME size. The column count is fixed at 25; the
        // number of SEGMENT ROWS adapts to the panel so the display fills
        // the space: wide panels get more (shorter) rows, tall panels fewer.
        // Everything is derived from one segment height, so the 4:1 ratio
        // and the "identical segments" rule hold at every window size.
        //
        // Nothing is drawn where the level is zero — a quiet track shows a
        // blank panel (no "LED off" grid); segments only appear as music
        // plays, from the bottom up.
        let n = spec.displayBands.count
        let gap: CGFloat = 0.5, rowGap: CGFloat = 0.5   // in segment-height units
        let widthUnits = CGFloat(n) * 4 + CGFloat(n - 1) * gap   // total width in segH units
        let segH_w = w / widthUnits                 // size that fills the WIDTH
        let segH_h8 = h / (8 * (1 + rowGap))       // size that fills the HEIGHT with 8 rows

        var segH: CGFloat
        var rows: Int
        if segH_w <= segH_h8 {
            // Wide/normal panel: width binds; choose rows that fill the height.
            // No tight cap here: segment size is set by the WIDTH, so adding
            // rows just fills vertical space (this is what made the old 48-cap
            // leave dead bands of black above/below on wide windows).
            segH = segH_w
            rows = min(max(Int(h / ((1 + rowGap) * segH)), 8), 120)
        } else {
            // Tall/narrow panel: height binds with the base 8-row look.
            segH = segH_h8
            rows = 8
        }

        let bw = segH * 4                          // 4:1
        let bandGap = segH * gap
        let rGap = segH * rowGap
        let colH = CGFloat(rows) * segH + CGFloat(rows - 1) * rGap
        let totalW = bw * CGFloat(n) + bandGap * CGFloat(n - 1)
        let originX = pad + max(0, (w - totalW) / 2)
        let originY = pad + max(0, (h - colH) / 2)
        let baseY = originY + colH

        // Two batched paths (one fill each) keep 1000+ segments cheap.
        var litPath = Path()
        var tailPath = Path()
        let radius = max(1, segH * 0.15)

        for i in 0..<n {
            let v = CGFloat(spec.displayBands[i])
            let pv = CGFloat(spec.peaks[i])
            let x = originX + CGFloat(i) * (bw + bandGap)
            let lit = min(rows, Int((v * CGFloat(rows)).rounded()))
            let peakRow = min(rows, Int((pv * CGFloat(rows)).rounded()))

            for r in 0..<lit {
                let y = baseY - CGFloat(r + 1) * segH - CGFloat(max(0, r)) * rGap
                litPath.addRoundedRect(in: CGRect(x: x, y: y, width: bw, height: segH),
                                        cornerSize: CGSize(width: radius, height: radius))
            }
            // Peak cap: drawn at max(peak, lit) — while a column is RISING
            // or steady it rides directly on top of the lit column (the
            // "pushed up" part), and when the level drops it separates and
            // falls under gravity (the "gravity" part). The old
            // `peakRow > lit` guard made the cap appear only AFTER the
            // drop, so the top of a rising column read as "only cyan".
            if lit > 0 || peakRow >= 1 {
                // Clamp to the topmost existing row: a fully-lit column
                // (lit == rows) would otherwise push the cap one row above
                // the column area — outside the panel on tall windows.
                let capRow = min(rows - 1, max(peakRow, lit))
                let y = baseY - CGFloat(capRow + 1) * segH - CGFloat(max(0, capRow)) * rGap
                tailPath.addRoundedRect(in: CGRect(x: x, y: y, width: bw, height: segH),
                                         cornerSize: CGSize(width: radius, height: radius))
            }
        }

        if !litPath.isEmpty { ctx.fill(litPath, with: .color(main)) }
        if !tailPath.isEmpty { ctx.fill(tailPath, with: .color(peak)) }
    }
}
