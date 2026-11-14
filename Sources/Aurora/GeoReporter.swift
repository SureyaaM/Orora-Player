// GeoReporter.swift — reports a view's frame to the debug file
import SwiftUI
import Combine

/// Reports this view's frame (in the window's `.global` space) to the debug
/// file so scripted tests can click the exact reported center — no pixel
/// guessing, and it stays correct across any window size.
///
/// This app uses a hidden title bar, so the SwiftUI content view fills the
/// whole window and the `.global` origin coincides with the CGWindow bounds
/// top-left corner (what the `aurora_winid` helper reports).
///
/// The window is state-restored shortly after launch (a late resize), and the
/// layout reflows with it — so the frame is also re-reported on a 2 s clock
/// (`report` is a no-op unless AURORA_DEBUG is set). Tests read the LATEST
/// `AURORA geom <name>` line, which always reflects the current layout, no
/// matter how the window was restored.
struct GeoReporter: View {
    let name: String

    init(_ name: String) { self.name = name }

    var body: some View {
        GeometryReader { g in
            Color.clear
                .onAppear { report(g) }
                .onChange(of: g.size) { _ in report(g) }
                .onReceive(Self.clock) { _ in report(g) }
        }
    }

    /// One shared 2 s tick for all reporters.
    static let clock = Timer.publish(every: 2.0, on: .main, in: .common).autoconnect()

    private func report(_ g: GeometryProxy) {
        guard ProcessInfo.processInfo.environment["AURORA_DEBUG"] != nil else { return }
        let f = g.frame(in: .global)
        SpectrumAnalyzer.debugLog(String(
            format: "AURORA geom %@ x=%.1f y=%.1f w=%.1f h=%.1f",
            name, f.minX, f.minY, f.width, f.height))
    }
}
