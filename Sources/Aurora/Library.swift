// Library.swift — scans ~/Music, probes metadata, persists playlists
import Foundation
import AVFoundation
import UniformTypeIdentifiers

final class LibraryModel: ObservableObject {
    @Published var songs: [Song] = []
    @Published var playlists: [Playlist] = []
    @Published var scanning = false
    @Published var search: String = ""
    private var scanTask: Task<Void, Never>?

    // AURORA_MUSIC_ROOT env override lets tests point the scan at a controlled
    // directory; defaults to ~/Music.
    let musicRoot: URL = {
        if let override = ProcessInfo.processInfo.environment["AURORA_MUSIC_ROOT"] {
            return URL(fileURLWithPath: override)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Music")
    }()

    var filteredSongs: [Song] {
        guard !search.isEmpty else { return songs }
        let q = search.lowercased()
        return songs.filter {
            $0.title.lowercased().contains(q) ||
            $0.artist.lowercased().contains(q) ||
            $0.album.lowercased().contains(q)
        }
    }

    init() {
        loadPlaylists()
        loadImported()
    }

    // MARK: User-imported songs (when ~/Music is inaccessible)

    func addSong(_ song: Song) {
        guard !songs.contains(where: { $0.url.path == song.url.path }) else { return }
        songs.append(song)
    }

    func markImported(paths: Set<String>) {
        for i in songs.indices {
            if paths.contains(songs[i].url.path) { songs[i].isImported = true }
        }
    }

    // MARK: Playlist mutation helpers

    func addPlaylist(_ pl: Playlist) {
        playlists.append(pl)
        savePlaylists()
    }

    func addToPlaylist(songID: UUID, playlistID: UUID) {
        guard let idx = playlists.firstIndex(where: { $0.id == playlistID }),
              !playlists[idx].songIDs.contains(songID) else { return }
        playlists[idx].songIDs.append(songID)
        savePlaylists()
    }

    func removeSong(at index: Int, playlistID: UUID) {
        guard let idx = playlists.firstIndex(where: { $0.id == playlistID }),
              playlists[idx].songIDs.indices.contains(index) else { return }
        playlists[idx].songIDs.remove(at: index)
        savePlaylists()
    }

    func renamePlaylist(_ name: String, id: UUID) {
        guard let idx = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[idx].name = name
        savePlaylists()
    }

    func deletePlaylist(id: UUID) {
        playlists.removeAll { $0.id == id }
        savePlaylists()
    }

    // MARK: Imported songs persistence (when ~/Music is inaccessible)

    private struct ImportedDTO: Codable {
        var path: String
        var title: String
        var artist: String
        var album: String
        var duration: Double?
    }

    private static let importedKey = "importedSongs.v1"

    func loadImported() {
        guard let data = UserDefaults.standard.data(forKey: Self.importedKey),
              let list = try? JSONDecoder().decode([ImportedDTO].self, from: data) else { return }
        for d in list {
            let u = URL(fileURLWithPath: d.path)
            var s = Song(id: UUID(), url: u, title: d.title, artist: d.artist, album: d.album, duration: d.duration)
            s.isImported = true
            addSong(s)
        }
    }

    func saveImported() {
        let dtos = songs.filter { $0.isImported }.map {
            ImportedDTO(path: $0.url.path, title: $0.title, artist: $0.artist, album: $0.album, duration: $0.duration)
        }
        if let data = try? JSONEncoder().encode(dtos) {
            UserDefaults.standard.set(data, forKey: Self.importedKey)
        }
    }

    /// Scans ~/Music (synchronous; safe on any thread) and merges with imported songs.
    @discardableResult
    func rescan() -> [Song] {
        let fm = FileManager.default
        let root = musicRoot
        var dir: ObjCBool = false
        guard fm.fileExists(atPath: root.path, isDirectory: &dir), dir.boolValue,
              accessOK else {
            return songs
        }
        // New SDK: UTType(importedAs:) is non-optional.
        let mp3 = UTType(importedAs: "audio/mpeg")
        var out: [Song] = []
        if let en = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) {
            for case let url as URL in en {
                let ext = url.pathExtension.lowercased()
                let contentType = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType
                let ok = ext == "mp3" || contentType == mp3
                guard ok else { continue }
                let dur = Self.probeDuration(url)
                let tags = Self.probeTags(url)
                out.append(Song(id: UUID(), url: url,
                                 title: tags.0, artist: tags.1, album: tags.2,
                                 duration: dur))
            }
        }
        // Stable ordering: keep imported songs first, then the library by album/title.
        let foundPaths = Set(out.map { $0.url.path })
        let imported = songs.filter { $0.isImported && !foundPaths.contains($0.url.path) }
        var result = imported
        result.append(contentsOf: out)
        result.sort {
            let la = $0.album.lowercased(), ra = $1.album.lowercased()
            if la != ra { return la < ra }
            return $0.title < $1.title
        }
        return result
    }

    /// Non-blocking scan: runs on a background thread, updates the UI when done.
    /// `done` (main thread) receives true when the finished scan left the library empty.
    func rescanAsync(_ done: ((Bool) -> Void)? = nil) {
        guard !scanning else { return }
        scanning = true
        let model = self
        let task = Task.detached(priority: .userInitiated) {
            let result = model.rescan()
            await MainActor.run {
                model.songs = result
                model.scanning = false
                model.objectWillChange.send()
                if ProcessInfo.processInfo.environment["AURORA_DEBUG"] != nil {
                    let first = result.isEmpty ? "" : " first=\(result.first!.title)"
                    NSLog("AURORA scan finished count=%d%@", result.count, first)
                }
                done?(model.songs.isEmpty)
            }
        }
        scanTask = task
    }

    private var accessOK: Bool {
        let fm = FileManager.default
        let root = musicRoot
        var dir: ObjCBool = false
        guard fm.fileExists(atPath: root.path, isDirectory: &dir), dir.boolValue else { return false }
        return (try? fm.contentsOfDirectory(atPath: root.path)) != nil
    }

    static func probeDuration(_ url: URL) -> Double? {
        let s = AVURLAsset(url: url).duration.seconds
        return s.isFinite && s >= 0 ? s : nil
    }

    static func probeTags(_ url: URL) -> (String, String, String) {
        let fallback = url.deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: "^\\d{1,3}\\s+", with: "", options: .regularExpression)
        var title = fallback
        var artist = "Unknown Artist"
        var album = "Unknown Album"
        // Match on rawValue strings — the commonKey Swift spellings were renamed
        // across SDKs, but the raw values are stable.
        for item in AVURLAsset(url: url).metadata {
            let key = item.commonKey?.rawValue ?? ""
            let val = item.stringValue ?? ""
            switch key {
            case "title":  if !val.isEmpty { title = val }
            case "artist": if !val.isEmpty { artist = val }
            case "album":  if !val.isEmpty { album = val }
            default: break
            }
        }
        return (title, artist, album)
    }

    // MARK: Recently played (stored in UserDefaults)

    private static let recentKey = "recentPlayedURLs"
    private static let recentMax = 12

    func recordPlayed(_ song: Song) {
        var list = UserDefaults.standard.stringArray(forKey: Self.recentKey) ?? []
        list.removeAll { $0 == song.url.path }
        list.insert(song.url.path, at: 0)
        if list.count > Self.recentMax { list = Array(list.prefix(Self.recentMax)) }
        UserDefaults.standard.set(list, forKey: Self.recentKey)
    }

    var recentlyPlayed: [Song] {
        let paths = UserDefaults.standard.stringArray(forKey: Self.recentKey) ?? []
        return paths.compactMap { p in
            let u = URL(fileURLWithPath: p)
            return songs.first { $0.url.path == p } ??
                   Song(id: UUID(), url: u, title: u.deletingPathExtension().lastPathComponent,
                        artist: "Unknown Artist", album: "Unknown Album", duration: nil)
        }
    }

    // MARK: Playlist persistence (references only — original files untouched)

    private static let plistKey = "playlists.v1"

    func loadPlaylists() {
        guard let data = UserDefaults.standard.data(forKey: Self.plistKey),
              let pl = try? JSONDecoder().decode([Playlist].self, from: data) else { return }
        playlists = pl
    }

    func savePlaylists() {
        if let data = try? JSONEncoder().encode(playlists) {
            UserDefaults.standard.set(data, forKey: Self.plistKey)
        }
    }
}
