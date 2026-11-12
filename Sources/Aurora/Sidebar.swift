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
                    .foregroundStyle(active ? app.settings.mainColor : Color(hex: "#8A94A8"))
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
                    .fill(active ? Color(hex: "#182238") : Color.clear)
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
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color(hex: "#0D1220")))
                Image(systemName: "magnifyingglass").font(.caption2).foregroundStyle(Color(hex: "#5A6478"))
            }
            .padding(.horizontal, 12).padding(.vertical, 8)

            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(songs.enumerated()), id: \.element.id) { i, song in
                        SongRow(index: i + 1, song: song,
                                isCurrent: app.currentSong?.id == song.id,
                                isPlaying: app.engine.isPlaying)
                            // Double-click (anywhere on the row) plays the song.
                            // This must live on the row itself: a contextMenu
                            // attached to the SAME view swallows click tracking
                            // on macOS and kills the tap gesture.
                            .onTapGesture(count: 2) {
                                app.queue = songs
                                app.play(song: song)
                            }
                            // Context menu on a NARROW trailing zone only, so the
                            // row's double-tap still works where users actually
                            // click (the title area).
                            .overlay(alignment: .trailing) {
                                Color.clear
                                    .frame(width: 34)
                                    .contentShape(Rectangle())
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
                                .fill(app.settings.mainColor)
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
                    .foregroundStyle(isCurrent ? app.settings.mainColor : Color(hex: "#E8EDF5"))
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
                .fill(isCurrent ? Color(hex: "#182238") : Color.clear)
        )
        .contentShape(Rectangle())
    }

    func format(_ s: Double) -> String {
        let i = Int(s)
        return String(format: "%d:%02d", i / 60, i % 60)
    }
}
