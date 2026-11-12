// AuroraApp.swift — app entry point
import SwiftUI
import AppKit

/// A music player keeps playing when its window closes (re-open from the Dock);
/// this stops SwiftUI from quitting the process on last-window-close.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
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
                .frame(minWidth: 760, minHeight: 460)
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
                Button("Re-scan ~/Music") { app.library.rescanAsync() }
                Button("Create Playlist…") { app.createPlaylist() }
            }
        }
    }
}
