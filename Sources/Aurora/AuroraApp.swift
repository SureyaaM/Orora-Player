// AuroraApp.swift — app entry point
import SwiftUI
import AppKit

/// Closing the window (red button) QUITS the app — Spotify for macOS keeps
/// running with a working dock-restore; a broken restore (headless playback +
/// no way back to the window) is strictly worse, so we terminate on last
/// window close: the music stops and the app is gone.
final class AppDelegate: NSObject, NSApplicationDelegate {
    static let contentMin = NSSize(width: 720, height: 400)

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    /// macOS state restoration can re-open the window at a frame smaller than
    /// the content floor — SwiftUI's `.frame(min:)` does not clamp a *restored*
    /// frame, which re-introduces the "everything crops at small sizes" bug.
    /// Enforce a hard minimum on the real `NSWindow` instead (polled a few times
    /// because WindowGroup windows may not exist yet at launch).
    func applicationDidFinishLaunching(_ notification: Notification) {
        enforceMinSize(tries: 12)
        observeWindowChrome()
    }

    private func enforceMinSize(tries: Int) {
        let min = Self.contentMin
        var found = false
        for w in NSApp.windows where w.styleMask.contains(.resizable) && w.contentView != nil {
            w.minSize = min
            applyChrome(to: w)
            if w.frame.size.width < min.width || w.frame.size.height < min.height {
                var f = w.frame
                f.size = NSSize(width: max(f.size.width, min.width),
                                height: max(f.size.height, min.height))
                w.setFrame(f, display: true)
            }
            found = true
        }
        if !found, tries > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.enforceMinSize(tries: tries - 1)
            }
        }
    }

    /// Kill the grey titlebar strip: make the titlebar transparent with a
    /// BLACK background so it blends into the app's content instead of
    /// floating as an out-of-proportion grey bar over the traffic lights.
    /// The toolbar itself STAYS VISIBLE (it carries the settings button —
    /// hiding it made the theme/color controls unreachable on launch); on the
    /// black, transparent titlebar it blends in as part of the chrome.
    private func applyChrome(to w: NSWindow) {
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.backgroundColor = .black
        // Make the green button enter full screen (not just zoom).
        w.collectionBehavior.insert(.fullScreenPrimary)
    }

    /// SwiftUI recreates the NSWindow around the full-screen transition,
    /// which would drop the one-shot chrome settings and re-introduce the
    /// grey titlebar strip full screen. Re-apply on key/full-screen events.
    private func observeWindowChrome() {
        NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] note in
            if let w = note.object as? NSWindow { self?.applyChrome(to: w) }
        }
        NotificationCenter.default.addObserver(forName: NSWindow.didEnterFullScreenNotification, object: nil, queue: .main) { [weak self] note in
            if let w = note.object as? NSWindow {
                self?.applyChrome(to: w)
                self?.enforceMinSize(tries: 8)
            }
        }
    }
}

@main
struct AuroraApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var app = AppModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(app)
                .preferredColorScheme(.dark)
                .frame(minWidth: 720, minHeight: 400)
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(after: .appTermination) {
                Button("Play / Pause") { app.togglePlayPause() }
                    // No .keyboardShortcut here: the AppModel's local key
                    // monitor owns the space bar (a menu shortcut double-
                    // toggles when both fire, and it loses to button focus).
                Button("Next Track") { app.playNext() }
                    .keyboardShortcut(.rightArrow, modifiers: [])
                Button("Previous Track") { app.playPrevious() }
                    .keyboardShortcut(.leftArrow, modifiers: [])
            }
            CommandMenu("Library") {
                Button("Re-scan Music Folders") {
                    app.library.rescanAsync { [weak app] _ in app?.resyncQueue() }
                }
                Button("Create Playlist…") { app.createPlaylist() }
            }
        }
    }
}
