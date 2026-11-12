// AuroraApp.swift — app entry point
import SwiftUI
import AppKit

/// A music player keeps playing when its window closes (re-open from the Dock);
/// this stops SwiftUI from quitting the process on last-window-close.
final class AppDelegate: NSObject, NSApplicationDelegate {
    static let contentMin = NSSize(width: 720, height: 400)

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// macOS state restoration can re-open the window at a frame smaller than
    /// the content floor — SwiftUI's `.frame(min:)` does not clamp a *restored*
    /// frame, which re-introduces the "everything crops at small sizes" bug.
    /// Enforce a hard minimum on the real `NSWindow` instead (polled a few times
    /// because WindowGroup windows may not exist yet at launch).
    func applicationDidFinishLaunching(_ notification: Notification) {
        enforceMinSize(tries: 12)
    }

    private func enforceMinSize(tries: Int) {
        let min = Self.contentMin
        var found = false
        for w in NSApp.windows where w.styleMask.contains(.resizable) && w.contentView != nil {
            w.minSize = min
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
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(after: .appTermination) {
                Button("Play / Pause") { app.togglePlayPause() }
                    .keyboardShortcut(.space, modifiers: [])
                Button("Next Track") { app.playNext() }
                    .keyboardShortcut(.rightArrow, modifiers: [])
                Button("Previous Track") { app.playPrevious() }
                    .keyboardShortcut(.leftArrow, modifiers: [])
            }
            CommandMenu("Library") {
                Button("Re-scan Music Folders") { app.library.rescanAsync() }
                Button("Create Playlist…") { app.createPlaylist() }
            }
        }
    }
}
