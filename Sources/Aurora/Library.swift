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

    // Scan roots: ~/Music by default, plus any extra folders the user has
    // added in Settings (persisted). The AURORA_MUSIC_ROOT env override
    // replaces everything (test hook).
    var musicRoot: URL {
        if let override = ProcessInfo.processInfo.environment["AURORA_MUSIC_ROOT"] {
            return URL(fileURLWithPath: override).resolvingSymlinksInPath()
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Music")
    }

    private static let rootsKey = "musicRoots.v1"
    /// User-added folders from Settings (paths, resolved here to URLs).
    private static let defaultExtraRoots = [
        "Downloads",
        "Software/mp3-downloader/downloads",
    ]
    @Published var musicRootPaths: [String] = []

    /// Roots may be stored home-relative (first launch defaults) or absolute
    /// (picked in Settings) — resolve both correctly.
    static func resolveRoot(_ p: String) -> URL {
        if p.hasPrefix("/") { return URL(fileURLWithPath: p).resolvingSymlinksInPath() }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(p)
    }

    var allRoots: [URL] {
        if let override = ProcessInfo.processInfo.environment["AURORA_MUSIC_ROOT"] {
            return [URL(fileURLWithPath: override).resolvingSymlinksInPath()]
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        return ([home.appendingPathComponent("Music")] +
                musicRootPaths.map { Self.resolveRoot($0) })
    }

    /// (Re)load the folder list from defaults on first launch.
    var rootNames: String {
        let names: [String] = [musicRoot.lastPathComponent]
            + musicRootPaths.map { Self.resolveRoot($0).lastPathComponent }
        return names.joined(separator: " + ")
    }

    private func loadRoots() {
        let saved = UserDefaults.standard.stringArray(forKey: Self.rootsKey)
        let paths: [String]
        if let saved, !saved.isEmpty {
            paths = saved
        } else {
            paths = Self.defaultExtraRoots
            UserDefaults.standard.set(paths, forKey: Self.rootsKey)
        }
        // Drop roots that no longer exist on disk.
        let alive = paths.filter {
            var d: ObjCBool = false
            return FileManager.default.fileExists(
                atPath: Self.resolveRoot($0).path, isDirectory: &d) && d.boolValue
        }
        musicRootPaths = alive
    }

    func setMusicRoots(_ paths: [String]) {
        musicRootPaths = paths
        UserDefaults.standard.set(paths, forKey: Self.rootsKey)
    }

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
        loadRoots()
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

    // MARK: Stable song identity

    /// Song ids are STABLE per file path (persisted), so a re-scan keeps the
    /// same UUIDs. Rescans therefore never break the now-playing highlight,
    /// queue position, or playlist references — the UI must not "jump" when a
    /// scan finishes mid-playback.
    private static let songIDKey = "songIDs.v1"
    private var idMap: [String: String]?

    /// UUID for a file path: the persisted one, or a freshly minted (and
    /// persisted) one. Safe to call repeatedly — the map is cached and the
    /// defaults are written at most once per batch.
    func stableID(for url: URL) -> UUID {
        let path = url.path
        if idMap == nil {
            idMap = (UserDefaults.standard.dictionary(forKey: Self.songIDKey) as? [String: String]) ?? [:]
        }
        if let str = idMap?[path], let u = UUID(uuidString: str) { return u }
        let u = UUID()
        idMap?[path] = u.uuidString
        UserDefaults.standard.set(idMap, forKey: Self.songIDKey)
        return u
    }

    /// Refresh the id cache (call before a batch, e.g. a scan).
    func primeIDCache() {
        idMap = (UserDefaults.standard.dictionary(forKey: Self.songIDKey) as? [String: String]) ?? [:]
    }

    // MARK: Imported songs persistence (when ~/Music is inaccessible)

    private struct ImportedDTO: Codable {
        var id: UUID?          // added later; old saves decode with nil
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
            let u = URL(fileURLWithPath: d.path).resolvingSymlinksInPath()
            var s = Song(id: d.id ?? stableID(for: u), url: u, title: d.title, artist: d.artist, album: d.album, duration: d.duration)
            s.isImported = true
            addSong(s)
        }
    }

    func saveImported() {
        let dtos = songs.filter { $0.isImported }.map {
            ImportedDTO(id: $0.id, path: $0.url.path, title: $0.title, artist: $0.artist, album: $0.album, duration: $0.duration)
        }
        if let data = try? JSONEncoder().encode(dtos) {
            UserDefaults.standard.set(data, forKey: Self.importedKey)
        }
    }

    /// Scans ALL roots (~/Music + user-added folders) synchronously and merges
    /// with imported songs. Per-root access check; duplicates are dropped.
    @discardableResult
    func rescan() -> [Song] {
        let fm = FileManager.default
        // New SDK: UTType(importedAs:) is non-optional.
        let mp3 = UTType(importedAs: "audio/mpeg")
        var out: [Song] = []
        var seen = Set<String>()
        primeIDCache()
        for root in allRoots {
            var dir: ObjCBool = false
            guard fm.fileExists(atPath: root.path, isDirectory: &dir), dir.boolValue,
                  accessOK(root) else { continue }
            if let en = fm.enumerator(
                at: root,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) {
                for case let url0 as URL in en {
                    // Canonicalize (/tmp → /private/tmp, …) so path-based
                    // dedupe and stable IDs agree across import/scan/restore.
                    let url = url0.resolvingSymlinksInPath()
                    let ext = url.pathExtension.lowercased()
                    let contentType = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType
                    let ok = ext == "mp3" || contentType == mp3
                    guard ok, !seen.contains(url.path) else { continue }
                    seen.insert(url.path)
                    let (dur, tags) = Self.probe(url)
                    out.append(Song(id: stableID(for: url), url: url,
                                     title: tags.0, artist: tags.1, album: tags.2,
                                     duration: dur))
                }
            }
        }
        // Stable ordering: imported songs first, then the library by
        // album/title — with a PATH tiebreaker. The tiebreaker matters: files
        // with identical tags (very common: same filename under two roots, or
        // untagged files sharing a title) are otherwise ORDERED BY WHIM —
        // Swift's sort is not stable, so each rescan can shuffle the tied
        // songs, and a queue rebuilt from the new order moves the highlight
        // and the advance order out from under the user ("I picked song 5,
        // it plays 7"). With the path tiebreaker the same set of files always
        // yields the same order, so a rescan is a visual no-op.
        let foundPaths = Set(out.map { $0.url.path })
        let imported = songs.filter { $0.isImported && !foundPaths.contains($0.url.path) }
        if ProcessInfo.processInfo.environment["AURORA_DEBUG"] != nil {
            SpectrumAnalyzer.debugLog("AURORA union: preScan=\(songs.count) imported=\(imported.map { $0.url.lastPathComponent }.joined(separator: ",")) found=\(out.map { $0.url.lastPathComponent }.joined(separator: ","))")
        }
        var result = imported
        result.append(contentsOf: out)
        result.sort {
            let la = $0.album.lowercased(), ra = $1.album.lowercased()
            if la != ra { return la < ra }
            let lt = $0.title.lowercased(), rt = $1.title.lowercased()
            if lt != rt { return lt < rt }
            return $0.url.path < $1.url.path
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
                    SpectrumAnalyzer.debugLog(String(format: "AURORA scan finished count=%d%@", result.count, first))
                }
                done?(model.songs.isEmpty)
            }
        }
        scanTask = task
    }

    private func accessOK(_ root: URL) -> Bool {
        let fm = FileManager.default
        var dir: ObjCBool = false
        guard fm.fileExists(atPath: root.path, isDirectory: &dir), dir.boolValue else { return false }
        return (try? fm.contentsOfDirectory(atPath: root.path)) != nil
    }

    /// One AVURLAsset load per file (duration + tags together — halves the
    /// metadata I/O per song, which matters at 300+ files).
    static func probe(_ url: URL) -> (Double?, (String, String, String)) {
        let asset = AVURLAsset(url: url)
        let d = asset.duration.seconds
        let dur = d.isFinite && d >= 0 ? d : nil
        let fallback = url.deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: "^\\d{1,3}\\s+", with: "", options: .regularExpression)
        var title = fallback
        var artist = "Unknown Artist"
        var album = "Unknown Album"
        // Match on rawValue strings — the commonKey Swift spellings were renamed
        // across SDKs, but the raw values are stable.
        for item in asset.metadata {
            let key = item.commonKey?.rawValue ?? ""
            let val = item.stringValue ?? ""
            switch key {
            case "title":  if !val.isEmpty { title = val }
            case "artist": if !val.isEmpty { artist = val }
            case "album":  if !val.isEmpty { album = val }
            default: break
            }
        }
        return (dur, (title, artist, album))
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
            let u = URL(fileURLWithPath: p).resolvingSymlinksInPath()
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
