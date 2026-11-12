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

        let pad: CGFloat = 16
        let w = size.width - pad * 2
        let h = size.height - pad * 2
        guard w > 20, h > 20 else { return }

        let main = settings.mainColor
        let peak = settings.peakColor

        // Faint horizontal gridlines (VFD phosphor segments)
        for i in 1..<8 {
            let y = pad + h * CGFloat(i) / 8
            var line = Path()
            line.move(to: CGPoint(x: pad, y: y))
            line.addLine(to: CGPoint(x: pad + w, y: y))
            ctx.stroke(line, with: .color(settings.panelBorder.opacity(0.45)), lineWidth: 1)
        }

        let n = spec.displayBands.count
        let gap: CGFloat = min(5, max(2, w * 0.006))
        let bw = (w - gap * CGFloat(n - 1)) / CGFloat(n)
        let peakGap: CGFloat = 3                 // gap between column top and peak block
        let peakH = max(3, min(14, h * 0.05))   // peak block height

        for i in 0..<n {
            let v = spec.displayBands[i]
            let pv = spec.peaks[i]
            let x = pad + CGFloat(i) * (bw + gap)

            // --- main column (instant snap to raw FFT) ---
            let colH = h * CGFloat(v)
            if colH > 0.5 {
                let colRect = CGRect(x: x, y: pad + h - colH, width: bw, height: colH)
                var glow = ctx
                glow.addFilter(.blur(radius: max(4, bw * 0.35)))
                glow.fill(Path(colRect), with: .color(main.opacity(0.4)))
                ctx.fill(Path(colRect), with: .color(main.opacity(0.95)))
                // VFD segment dividers
                let segs = 10
                for s in 1..<segs {
                    let sy = pad + h - colH + colH * CGFloat(s) / CGFloat(segs)
                    var seg = Path()
                    seg.move(to: CGPoint(x: x, y: sy))
                    seg.addLine(to: CGPoint(x: x + bw, y: sy))
                    ctx.stroke(seg, with: .color(settings.panelColor.opacity(0.6)), lineWidth: 1)
                }
            }

            // --- peak block: hangs, then falls until it collides with the column ---
            let colTop = pad + h - colH
            let blockTop = min(pad + h * (1 - CGFloat(pv)) - peakH, colTop - peakGap)
            let blockRect = CGRect(x: x, y: max(pad, blockTop), width: bw, height: peakH)
            var pg = ctx
            pg.addFilter(.blur(radius: max(3, bw * 0.3)))
            pg.fill(Path(blockRect), with: .color(peak.opacity(0.5)))
            ctx.fill(Path(blockRect), with: .color(peak.opacity(0.95)))
        }
    }
}
