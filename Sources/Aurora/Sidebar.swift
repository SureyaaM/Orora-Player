// Sidebar.swift — library, recently played, playlists + song list
import SwiftUI

struct SidebarView: View {
    @EnvironmentObject var app: AppModel
    var settings: VisualizerSettings { app.settings }

    var body: some View {
        VStack(spacing: 0) {
            header("Library")
            sourceRow("music.note.list", "Aurora Library", count: app.library.songs.count,
                      active: app.selectedSource == .library) {
                app.select(source: .library)
            }
            sourceRow("clock", "Recently Played", count: app.library.recentlyPlayed.count,
                      active: app.selectedSource == .recent) {
                app.select(source: .recent)
            }

            if !app.library.playlists.isEmpty {
                header("Playlists", top: true)
                ForEach(app.library.playlists) { pl in
                    sourceRow("text.line.3.text", pl.name,
                              count: pl.songIDs.count,
                              active: app.selectedSource == .playlist(pl.id.uuidString)) {
                        app.select(source: .playlist(pl.id.uuidString))
                    }
                    .contextMenu {
                        Button("Add to… \(pl.name)", systemImage: "plus") {}
                        Divider()
                        Button("Rename", systemImage: "pencil") {
                            let name = prompt("Rename playlist", current: pl.name)
                            if let name, !name.isEmpty {
                                app.renamePlaylist(name, id: pl.id.uuidString)
                            }
                        }
                        Button("Delete", systemImage: "trash", role: .destructive) {
                            app.deletePlaylist(id: pl.id.uuidString)
                        }
                    }
                }
                Button {
                    app.createPlaylist()
                } label: {
                    Label("New Playlist", systemImage: "plus")
                        .font(.callout)
                        .foregroundStyle(Color(hex: "#8A94A8"))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 14).padding(.vertical, 6)
            }

            Divider().background(Color(hex: "#232C3E")).padding(.horizontal, 10)

            SongListView()
                .frame(maxHeight: .infinity)

            HStack(spacing: 6) {
                if app.library.scanning {
                    ProgressView().controlSize(.small)
                    Text("Scanning…")
                } else {
                    Text("\(app.library.songs.count) songs · \(app.library.rootNames)")
                }
            }
            .font(.caption2)
            .foregroundStyle(Color(hex: "#5A6478"))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14).padding(.vertical, 8)
        }
        .background(settings.panelColor.opacity(0.5))
    }

    private func header(_ text: String, top: Bool = false) -> some View {
        Text(text.uppercased())
            .font(.caption2).fontWeight(.bold)
            .kerning(1.2)
            .foregroundStyle(Color(hex: "#5A6478"))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.top, top ? 14 : 10)
            .padding(.bottom, 4)
    }

    private func sourceRow(_ icon: String, _ name: String, count: Int, active: Bool,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 14))
                    .foregroundStyle(active ? app.settings.accent : Color(hex: "#8A94A8"))
                Text(name)
                    .font(.system(size: 13))
                    .foregroundStyle(active ? Color(hex: "#E8EDF5") : Color(hex: "#8A94A8"))
                    .lineLimit(1)
                Spacer()
                Text("\(count)")
                    .font(.caption2)
                    .foregroundStyle(Color(hex: "#5A6478"))
            }
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(active ? app.settings.accent.opacity(0.12) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func prompt(_ title: String, current: String) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        field.stringValue = current
        alert.accessoryView = field
        let resp = alert.runModal()
        guard resp == .alertFirstButtonReturn else { return nil }
        let v = field.stringValue
        return v.isEmpty ? nil : v
    }
}

struct SongListView: View {
    @EnvironmentObject var app: AppModel
    /// Focus intent for the search field. AppKit parks the window's first
    /// responder on the first text field when the window becomes key, so the
    /// space bar would be typed into the search box instead of toggling
    /// playback; we release that focus on launch (and on every play), and the
    /// model's space-key monitor only exempts the field when the user has
    /// intentionally focused it.
    @FocusState private var searchFocused: Bool

    var songs: [Song] {
        switch app.selectedSource {
        case .library: return app.library.filteredSongs
        case .recent: return app.library.recentlyPlayed
        case .playlist(let id):
            if let pl = app.library.playlists.first(where: { $0.id == UUID(uuidString: id) }) {
                return pl.songIDs.compactMap { sid in app.library.songs.first { $0.id == sid } }
            }
            return []
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                TextField("Search", text: Binding(
                    get: { app.library.search },
                    set: { app.library.search = $0 }
                ))
                .textFieldStyle(.plain)
                .font(.caption)
                .focused($searchFocused)
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color(hex: "#101216")))
                Image(systemName: "magnifyingglass").font(.caption2).foregroundStyle(Color(hex: "#5A6478"))
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .onAppear {
                // Strip the auto-assigned focus so the space bar toggles
                // playback (Spotify behavior), not the search box.
                searchFocused = false
                app.searchFieldFocused = false
                NSApp.keyWindow?.makeFirstResponder(NSApp.keyWindow)
            }
            .onChange(of: searchFocused) { app.searchFieldFocused = $0 }
            .onChange(of: app.searchFieldFocused) { newValue in
                searchFocused = newValue
                if !newValue { NSApp.keyWindow?.makeFirstResponder(NSApp.keyWindow) }
            }

            // Play All — plays the current list (what's shown, incl. search) in order.
            Button {
                app.playAll()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "play.fill").font(.system(size: 10, weight: .bold))
                    Text("Play All").font(.caption).fontWeight(.semibold)
                    Spacer()
                    if !app.sourceSongs.isEmpty {
                        Text("\(app.sourceSongs.count)").font(.caption2).monospacedDigit()
                            .foregroundStyle(Color(hex: "#8A94A8"))
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(app.settings.accent.opacity(app.sourceSongs.isEmpty ? 0.05 : 0.16))
                )
                .foregroundStyle(app.settings.accent.opacity(app.sourceSongs.isEmpty ? 0.4 : 1))
            }
            .buttonStyle(.plain)
            .disabled(app.sourceSongs.isEmpty)
            .padding(.horizontal, 12).padding(.bottom, 8)
            .help("Play every song in this list, in order")

            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(songs.enumerated()), id: \.element.id) { i, song in
                        // Single click plays — the same behavior Spotify's
                        // left pane uses. A Button (not onTapGesture) is the
                        // reliable click target on macOS: double-tap gestures
                        // fire erratically in a LazyVStack/ScrollView and
                        // force-clicks were needed to trigger them.
                        Button {
                            app.queue = songs
                            app.play(song: song)
                        } label: {
                            SongRow(index: i + 1, song: song,
                                     isCurrent: app.currentSong?.id == song.id,
                                     isPlaying: app.engine.isPlaying)
                        }
                        .buttonStyle(.plain)
                        .background {
                            if i < 3 { GeoReporter("row\(i)") }
                        }
                        .contextMenu {
                            Button("Play", systemImage: "play.fill") {
                                app.queue = songs
                                app.play(song: song)
                            }
                            ForEach(app.library.playlists) { pl in
                                Button("Add to \(pl.name)", systemImage: "plus") {
                                    app.addToPlaylist(song, playlistID: pl.id.uuidString)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 6)
            }
        }
    }
}

struct SongRow: View {
    let index: Int
    let song: Song
    let isCurrent: Bool
    let isPlaying: Bool
    @EnvironmentObject var app: AppModel

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if isCurrent && isPlaying {
                    HStack(spacing: 2) {
                        ForEach(0..<3) { i in
                            Capsule()
                                .fill(app.settings.accent)
                                .frame(width: 2.5, height: [6, 11, 5][i])
                                .transition(.scale)
                        }
                    }
                    .frame(width: 16)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                } else {
                    Text("\(index)")
                        .font(.caption2).monospacedDigit()
                        .foregroundStyle(Color(hex: "#5A6478"))
                        .frame(width: 16, alignment: .leading)
                }
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(song.title)
                    .font(.system(size: 12.5))
                    .foregroundStyle(isCurrent ? app.settings.accent : Color(hex: "#E8EDF5"))
                    .lineLimit(1)
                Text(song.artist)
                    .font(.caption2)
                    .foregroundStyle(Color(hex: "#8A94A8"))
                    .lineLimit(1)
            }
            Spacer()
            Text(song.duration.map { format($0) } ?? "–:––")
                .font(.caption2).monospacedDigit()
                .foregroundStyle(Color(hex: "#5A6478"))
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isCurrent ? app.settings.accent.opacity(0.12) : Color.clear)
        )
        .contentShape(Rectangle())
    }

    func format(_ s: Double) -> String {
        let i = Int(s)
        return String(format: "%d:%02d", i / 60, i % 60)
    }
}
