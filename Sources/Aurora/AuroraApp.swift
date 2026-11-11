// AuroraApp.swift — app entry point
import SwiftUI
import AppKit

@main
struct AuroraApp: App {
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
