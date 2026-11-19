// SongTable.swift — the song list, hosted on AppKit's NSTableView
//
// Why not a SwiftUI List (or ScrollView+LazyVStack): on macOS both kinds of
// lazy containers recycle rows after a scroll, and the recycled rows can
// desync from what they display — a click lands on the row that USED to be
// there ("I picked song 3, song 5 plays"), and only the second click works.
//
// An NSTableView resolves clicks and keys against the LIVE table geometry, so
// the row under the pointer is always the row that plays; scrolling is the
// table's own (a SwiftUI overlay on top of a lazy list swallows it). Row
// content (title, artist, duration, the equalizer) is still SwiftUI — each
// table row hosts a SongRow in a reused NSHostingView, visuals only; the row
// itself is the input target.
import AppKit
import SwiftUI

struct SongTable: NSViewRepresentable {
    /// Injected into every row's hosting view: the per-row NSHostingView is
    /// a detached hosting root and does NOT inherit the app's environment,
    /// so SongRow's @EnvironmentObject must be provided explicitly or it
    /// traps the moment a row body touches it.
    let app: AppModel
    var songs: [Song]
    var currentSongID: UUID?
    var isPlaying: Bool
    var playlists: [Playlist]
    var onPlaySong: (Song) -> Void
    /// Scroll to this row (centered) when the token changes; nil = don't touch.
    var scrollToken: (index: Int, nonce: Int)?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder

        let table = NSTableView()
        table.headerView = nil
        table.style = .plain
        table.rowHeight = 39
        // The app's deep-black (OLED) background is a SwiftUI Color.black layer
        // underneath; the table must not paint its default control-background
        // (dark gray) over it. Rows themselves are transparent.
        table.backgroundColor = .clear
        table.intercellSpacing = NSSize(width: 0, height: 0)
        table.selectionHighlightStyle = .none
        table.usesAutomaticRowHeights = false
        table.allowsMultipleSelection = false
        table.allowsEmptySelection = true
        table.focusRingType = .none

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("song"))
        column.width = 220
        table.addTableColumn(column)

        let coord = context.coordinator
        table.dataSource = coord
        table.delegate = coord
        table.target = coord
        table.action = #selector(Coordinator.rowClicked(_:))

        scroll.documentView = table
        coord.table = table
        coord.scrollView = scroll
        coord.column = column
        return scroll
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.update(with: self)
    }
}

extension SongTable {
    /// One pooled row: the hosting view plus what it last rendered, so a
    /// re-render happens only when the row's visible state actually changed.
    ///
    /// THE ROW IS THE INPUT TARGET (Spotify's model): the hosting view is a
    /// purely visual layer — hit-test-invisible for ALL mouse events — so a
    /// left-click lands here, on the container, which knows its own row
    /// index and plays from the model directly. Nothing about which song
    /// plays depends on the hosting view or on the hosting's willingness to
    /// forward events it doesn't claim; the pooled container and its
    /// rowIndex move together with the table row, so the row under the
    /// pointer is always the song that plays. Right-click lands here too and
    /// presents the AppKit menu (no SwiftUI context menu in a nested
    /// hosting view ever fires — and its closure could trap on a missing
    /// environment object).
    final class RowContainer: NSView {
        let hosting = RowHostingView(rootView: AnyView(EmptyView()))
        var songID: UUID?
        var wasCurrent = false
        var wasPlaying = false
        var wasTitle: String?
        /// The table row this container is currently installed in.
        var rowIndex = -1
        /// The coordinator that built this container (menu presenter / tap target).
        weak var owner: Coordinator?

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            hosting.translatesAutoresizingMaskIntoConstraints = false
            addSubview(hosting)
            NSLayoutConstraint.activate([
                hosting.topAnchor.constraint(equalTo: topAnchor),
                hosting.bottomAnchor.constraint(equalTo: bottomAnchor),
                hosting.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
                hosting.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            ])
        }
        required init?(coder: NSCoder) { fatalError() }

        /// A click on a row plays even when the app is NOT frontmost: the
        /// click that activates the app is processed, not swallowed
        /// (NSView's default would make the first click merely bring the
        /// window forward and require a second click to do anything).
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        /// A click anywhere on the row: select (keeps keyboard/arrow-nav
        /// continuity) and play. Consumed here — the table never sees the
        /// event, so there is exactly one code path per click.
        override func mouseDown(with event: NSEvent) {
            owner?.rowTapped(row: rowIndex)
        }

        /// Right-click: the row's context menu, presented by the coordinator
        /// at the cursor (Play + per-playlist add/remove, built from live data).
        override func rightMouseDown(with event: NSEvent) {
            owner?.showRowMenu(row: rowIndex, at: event.locationInWindow)
        }
    }

    /// Purely visual host for the row's SwiftUI content. It claims no mouse
    /// events at all: hitTest returns nil for every event, so left clicks
    /// and right clicks both fall through to the RowContainer (the input
    /// target — see its comment). Rendering and the equalizer's state
    /// updates are unaffected by hit-testing.
    final class RowHostingView: NSHostingView<AnyView> {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        private static let rowID = NSUserInterfaceItemIdentifier("songrow")
        var parent: SongTable
        var app: AppModel
        weak var table: NSTableView?
        weak var scrollView: NSScrollView?
        weak var column: NSTableColumn?
        private var lastIDs: [UUID] = []
        private var lastScrollToken: Int?
        private var geomTimer: Timer?

        init(_ parent: SongTable) {
            self.parent = parent
            self.app = parent.app
            super.init()
            if ProcessInfo.processInfo.environment["AURORA_DEBUG"] != nil {
                // Keep the geometry oracle fresh even when the scroll is
                // settled (the harness aims clicks at the LAST reported frame).
                geomTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
                    self?.geomReport()
                }
            }
        }

        deinit { geomTimer?.invalidate() }

        func update(with newParent: SongTable) {
            let ids = newParent.songs.map { $0.id }
            let structureChanged = ids != lastIDs
            parent = newParent
            app = newParent.app
            lastIDs = ids
            guard let t = table else { return }

            // The table must always be as wide as its slot.
            if let scroll = scrollView {
                column?.width = max(120.0, scroll.contentView.bounds.width)
            }
            if structureChanged {
                t.reloadData()
            } else {
                renderVisibleRows(t)
            }
            if let token = parent.scrollToken, token.nonce != lastScrollToken {
                lastScrollToken = token.nonce
                centerRow(token.index, in: t)
            }
        }

        /// Re-render the rows currently on screen whose visible state changed
        /// (current-song highlight, playing, title). Rows that scrolled away
        /// re-render via `viewFor` when they come back.
        private func renderVisibleRows(_ t: NSTableView) {
            guard let content = t.enclosingScrollView?.contentView else { return }
            let top = content.bounds.origin.y
            let bottom = top + content.bounds.height
            for row in 0..<t.numberOfRows {
                let y = t.rect(ofRow: row).minY
                guard y >= top - t.rowHeight, y < bottom else { continue }
                guard let c = t.view(atColumn: 0, row: row, makeIfNecessary: false) as? RowContainer else { continue }
                let song = parent.songs[row]
                let isCurrent = song.id == parent.currentSongID
                if c.songID != song.id || c.wasCurrent != isCurrent || c.wasPlaying != parent.isPlaying || c.wasTitle != song.title {
                    c.hosting.rootView = AnyView(rowContent(song: song, isCurrent: isCurrent))
                    c.songID = song.id
                    c.wasCurrent = isCurrent
                    c.wasPlaying = parent.isPlaying
                    c.wasTitle = song.title
                }
            }
        }

        private func centerRow(_ index: Int, in t: NSTableView) {
            guard t.numberOfRows > 0 else { return }
            let row = max(0, min(index, t.numberOfRows - 1))
            t.scrollRowToVisible(row)
            if let scroll = scrollView {
                let rowH = t.rowHeight
                let mid = CGFloat(row) * rowH + rowH / 2
                let target = max(0.0, mid - scroll.contentView.bounds.height / 2)
                scroll.contentView.scroll(to: NSPoint(x: 0, y: target))
                scroll.contentView.display()
            }
            renderVisibleRows(t)
            geomReport()
        }

        // MARK: Data source

        func numberOfRows(in tableView: NSTableView) -> Int {
            parent.songs.count
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard row < parent.songs.count else { return nil }
            // Identifier-based pooling: the table hands back a container it
            // already unattached from another row, so a container can never
            // be installed in two rows at once.
            let container = (tableView.makeView(withIdentifier: Self.rowID, owner: nil) as? RowContainer)
                ?? makeRowView()
            let song = parent.songs[row]
            let isCurrent = song.id == parent.currentSongID
            container.hosting.rootView = AnyView(rowContent(song: song, isCurrent: isCurrent))
            container.songID = song.id
            container.wasCurrent = isCurrent
            container.wasPlaying = parent.isPlaying
            container.wasTitle = song.title
            container.rowIndex = row
            container.owner = self
            return container
        }

        /// The SwiftUI content of one row, with the app's environment
        /// injected (the hosting view is a detached root — see SongTable.app).
        /// Display only: all input (click, right-click) is handled by the
        /// RowContainer, so the row carries no callbacks of its own.
        private func rowContent(song: Song, isCurrent: Bool) -> AnyView {
            AnyView(
                SongRow(song: song, isCurrent: isCurrent,
                         isPlaying: parent.isPlaying)
                .environmentObject(app)
            )
        }

        private func makeRowView() -> RowContainer {
            let container = RowContainer(frame: .zero)
            container.identifier = Self.rowID
            container.owner = self
            return container
        }

        // MARK: Input

        /// A left-click landed on a row container (the hosting view is
        /// hit-test-invisible, so the click can only arrive here). Select the
        /// row in the table — which keeps arrow-key navigation anchored where
        /// the user just clicked — then play. This is the single, direct
        /// click path: no reliance on the event reaching the table, on the
        /// table's selection change, or on a hosting view forwarding it.
        func rowTapped(row: Int) {
            guard row >= 0, row < parent.songs.count else { return }
            table?.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            if ProcessInfo.processInfo.environment["AURORA_DEBUG"] != nil {
                SpectrumAnalyzer.debugLog(String(format: "AURORA trigger=tableclick idx=%d", row))
            }
            parent.onPlaySong(parent.songs[row])
        }

        /// Fires on selection changes the TABLE itself makes — i.e. keyboard
        /// navigation (arrow keys). Mouse clicks are consumed by the row
        /// container (see rowTapped) and never reach the table, so this path
        /// cannot double-fire with a click.
        @objc func rowClicked(_ sender: Any?) {
            guard let t = table else { return }
            let row = t.selectedRow
            guard row >= 0, row < parent.songs.count else { return }
            if ProcessInfo.processInfo.environment["AURORA_DEBUG"] != nil {
                SpectrumAnalyzer.debugLog(String(format: "AURORA trigger=tableclick idx=%d", row))
            }
            parent.onPlaySong(parent.songs[row])
        }

        /// The row's context menu, built from live data. Presented by the
        /// row container on a right-click (the hosting view is hit-test-
        /// invisible for the right button, so the event lands on the
        /// container, which calls this) — and also by the table's own
        /// menuFor: delegate if a right-click ever lands on the table
        /// directly.
        private func buildMenu(for row: Int) -> NSMenu? {
            guard row >= 0, row < parent.songs.count else { return nil }
            let song = parent.songs[row]
            let menu = NSMenu()
            let play = NSMenuItem(title: "Play", action: #selector(contextPlayAction(_:)), keyEquivalent: "")
            play.target = self
            play.representedObject = ["row": row] as [String: Any]
            menu.addItem(play)
            if !parent.playlists.isEmpty { menu.addItem(.separator()) }
            for pl in parent.playlists {
                let has = pl.songIDs.contains(song.id)
                let item = NSMenuItem(title: has ? "Remove from \(pl.name)" : "Add to \(pl.name)",
                                      action: #selector(contextPlaylistAction(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = ["row": row, "pl": pl.id.uuidString,
                                          "remove": has] as [String: Any]
                menu.addItem(item)
            }
            if ProcessInfo.processInfo.environment["AURORA_DEBUG"] != nil {
                SpectrumAnalyzer.debugLog(String(format: "AURORA menu row=%d items=%d", row, menu.numberOfItems))
            }
            return menu
        }

        /// Right-click on a row container: present the menu at the cursor.
        func showRowMenu(row: Int, at windowPoint: NSPoint) {
            guard let menu = buildMenu(for: row) else { return }
            menu.popUp(positioning: nil, at: windowPoint, in: nil)
        }

        func tableView(_ tableView: NSTableView, menuForTableColumn tableColumn: NSTableColumn?, row: Int) -> NSMenu? {
            buildMenu(for: row)
        }

        @objc private func contextPlayAction(_ sender: NSMenuItem) {
            guard let d = sender.representedObject as? [String: Any],
                  let row = d["row"] as? Int, row < parent.songs.count else { return }
            let song = parent.songs[row]
            if ProcessInfo.processInfo.environment["AURORA_DEBUG"] != nil {
                SpectrumAnalyzer.debugLog(String(format: "AURORA trigger=tablectx idx=%d", row))
            }
            parent.onPlaySong(song)
        }

        @objc private func contextPlaylistAction(_ sender: NSMenuItem) {
            guard let d = sender.representedObject as? [String: Any],
                  let row = d["row"] as? Int, let pl = d["pl"] as? String,
                  row < parent.songs.count else { return }
            let song = parent.songs[row]
            if ProcessInfo.processInfo.environment["AURORA_DEBUG"] != nil {
                SpectrumAnalyzer.debugLog(String(format: "AURORA trigger=tablectx idx=%d pl=%@", row, pl))
            }
            if let remove = d["remove"] as? Bool, remove {
                app.removeFromPlaylist(song, playlistID: pl)
            } else {
                app.addToPlaylist(song, playlistID: pl)
            }
        }

        // MARK: Geometry oracle (AURORA_DEBUG)

        func scrollViewDidScroll(_ notification: Notification) {
            if ProcessInfo.processInfo.environment["AURORA_DEBUG"] != nil { geomReport() }
        }

        private func geomReport() {
            guard ProcessInfo.processInfo.environment["AURORA_DEBUG"] != nil,
                  let t = table, let window = t.window,
                  let content = t.enclosingScrollView?.contentView else { return }
            let winH = window.frame.height
            let top = content.bounds.origin.y
            let bottom = top + content.bounds.height
            for row in 0..<min(t.numberOfRows, 400) {
                let rect = t.rect(ofRow: row)
                guard rect.minY >= top - t.rowHeight, rect.minY < bottom else { continue }
                let inWindow = content.convert(
                    NSRect(x: 0, y: rect.minY, width: rect.width, height: rect.height), to: nil)
                // Convert AppKit's bottom-left origin to the top-left space the
                // scripted tests aim at.
                SpectrumAnalyzer.debugLog(String(
                    format: "AURORA geom row%d x=%.1f y=%.1f w=%.1f h=%.1f",
                    row, inWindow.minX, winH - inWindow.maxY, inWindow.width, inWindow.height))
            }
        }
    }
}
