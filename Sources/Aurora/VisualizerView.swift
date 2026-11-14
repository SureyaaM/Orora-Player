// VisualizerView.swift — 25-band VFD spectrum with gravity-peak physics
import SwiftUI
import Combine

/// Local per-view state (backed by @StateObject; @State is a macro in this SDK).
final class VizLocalState: ObservableObject {
    @Published var size: CGSize = .zero
    var clock: AnyCancellable?
}

struct VisualizerView: View {
    @EnvironmentObject var app: AppModel
    @StateObject private var local = VizLocalState()

    var body: some View {
        TimelineView(.animation) { _ in
            Canvas { ctx, size in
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
        .background(GeometryReader { g in
            Color.clear.onAppear { local.size = g.size }
                .onChange(of: g.size) { local.size = $0 }
        })
        .onAppear { startClock() }
        .onDisappear { local.clock?.cancel() }
    }

    /// 60 Hz physics clock — advances the gravity/hang peaks.
    private func startClock() {
        local.clock = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common)
            .autoconnect()
            .sink { [weak app = self.app, weak local] _ in
                guard let app, let local else { return }
                app.spectrum.step(height: max(1, local.size.height),
                                  hangMs: app.settings.hangMs,
                                  accel: app.settings.accel)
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
        // 25 columns of small rectangles, aspect 4:1 (wider than tall), all
        // the SAME size. The column count is fixed at 25; the number of
        // SEGMENT ROWS adapts to the panel so the display fills the space:
        // wide panels get more (shorter) rows, tall panels fewer. Everything
        // is derived from one segment height, so the 4:1 ratio and the
        // "identical segments" rule hold at every window size.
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
            let peakRow = min(rows - 1, Int((pv * CGFloat(rows)).rounded()))

            for r in 0..<lit {
                let y = baseY - CGFloat(r + 1) * segH - CGFloat(max(0, r)) * rGap
                litPath.addRoundedRect(in: CGRect(x: x, y: y, width: bw, height: segH),
                                        cornerSize: CGSize(width: radius, height: radius))
            }
            if peakRow > lit {
                let y = baseY - CGFloat(peakRow + 1) * segH - CGFloat(max(0, peakRow)) * rGap
                tailPath.addRoundedRect(in: CGRect(x: x, y: y, width: bw, height: segH),
                                         cornerSize: CGSize(width: radius, height: radius))
            }
        }

        if !litPath.isEmpty { ctx.fill(litPath, with: .color(main)) }
        if !tailPath.isEmpty { ctx.fill(tailPath, with: .color(peak)) }
    }
}
