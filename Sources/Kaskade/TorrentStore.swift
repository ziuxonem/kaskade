import AppKit
import SwiftUI

enum Settings {
    static let urlKey = "serverURL"
    static let userKey = "username"
    static let configuredKey = "configured"
    static let showContentsKey = "showContents"
    static let defaultURL = "http://localhost:7777"

    static func keychainAccount(url: String, user: String) -> String { "\(user)@\(url)" }
}

@MainActor @Observable
final class TorrentStore {
    var torrents: [Torrent] = []
    var comments: [String: String] = [:]
    var selection = Set<Torrent.ID>()
    var sortOrder = [KeyPathComparator(\Torrent.name, comparator: .localizedStandard)]
    var filter: TorrentFilter = .all
    var categoryFilter: LabelFilter = .all
    var tagFilter: LabelFilter = .all
    /// Defined on the server, plus any seen on torrents; sorted.
    var categories: [String] = []
    var tags: [String] = []
    @ObservationIgnored private var serverCategories: [String] = []
    @ObservationIgnored private var serverTags: [String] = []
    var search = ""
    var popoverHash: String?
    var errorText: String?
    var hasLoaded = false
    var showSettings = false
    var searchFocusRequest = 0
    var serverLabel = ""
    /// Short-lived message in the status line (e.g. a path that isn't on this Mac).
    var notice: String?
    /// Contents pane: visible state, and the selected torrent's files.
    var showContents = UserDefaults.standard.object(forKey: Settings.showContentsKey) as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(showContents, forKey: Settings.showContentsKey)
            if showContents { Task { await loadFiles() } }
        }
    }
    var files: [TorrentFile] = []
    var filesHash: String?
    /// Queue position actions only work with qBittorrent's queueing on.
    var queueingEnabled = false
    /// Whether qBittorrent's traffic goes through the PIA VPN.
    var vpn = VPNStatus.checking

    @ObservationIgnored private var client: QBClient?
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var commentTask: Task<Void, Never>?
    @ObservationIgnored private var commentsFetched = Set<String>()
    /// Removed locally but possibly still returned by a poll that was already in flight.
    @ObservationIgnored private var pendingDeletes = Set<String>()
    @ObservationIgnored private var noticeTask: Task<Void, Never>?
    /// While a file priority change is in flight, polls would show the old state.
    @ObservationIgnored private var priorityWrites = 0

    var visible: [Torrent] {
        var list = torrents.filter {
            filter.matches($0) && categoryFilter.matches($0.categoryList) && tagFilter.matches($0.tagList)
        }
        let q = search.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty { list = list.filter { $0.name.localizedCaseInsensitiveContains(q) } }
        return list.sorted(using: sortOrder)
    }

    // Counts follow qBittorrent: each section counts within the other sections' selection.
    func count(_ f: TorrentFilter) -> Int {
        torrents.lazy.filter { f.matches($0) && self.categoryFilter.matches($0.categoryList) && self.tagFilter.matches($0.tagList) }.count
    }
    func count(category c: LabelFilter) -> Int {
        torrents.lazy.filter { c.matches($0.categoryList) && self.filter.matches($0) && self.tagFilter.matches($0.tagList) }.count
    }
    func count(tag g: LabelFilter) -> Int {
        torrents.lazy.filter { g.matches($0.tagList) && self.filter.matches($0) && self.categoryFilter.matches($0.categoryList) }.count
    }

    private func updateLabels() {
        let cats = Set(serverCategories).union(torrents.flatMap(\.categoryList))
        let tgs = Set(serverTags).union(torrents.flatMap(\.tagList))
        let sortedCats = cats.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        let sortedTags = tgs.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        if sortedCats != categories { categories = sortedCats }
        if sortedTags != tags { tags = sortedTags }
    }

    func loadLabels() async {
        guard let client else { return }
        let cats = try? await client.categories()
        let tgs = try? await client.tags()
        guard client === self.client else { return }
        if let cats { serverCategories = cats }
        if let tgs { serverTags = tgs }
        updateLabels()
    }

    func torrent(_ hash: String?) -> Torrent? { torrents.first { $0.hash == hash } }

    /// Selected torrents in list order.
    var selectedHashes: [String] { visible.map(\.hash).filter(selection.contains) }
    /// The torrent single-item actions use: the only selected one, or the first in list order.
    var current: String? { selection.count == 1 ? selection.first : selectedHashes.first }
    /// For menu titles: whether the selection's torrents are all stopped / all force-started.
    var selectionStopped: Bool { allStopped(selectedHashes) }
    var selectionForced: Bool { allForced(selectedHashes) }
    func allStopped(_ hashes: [String]) -> Bool { !hashes.isEmpty && hashes.allSatisfy { torrent($0)?.isStopped == true } }
    func allForced(_ hashes: [String]) -> Bool { !hashes.isEmpty && hashes.allSatisfy { torrent($0)?.forceStart == true } }

    func comment(for hash: String) -> String? {
        guard let c = comments[hash]?.trimmingCharacters(in: .whitespacesAndNewlines), !c.isEmpty else { return nil }
        return c
    }

    // MARK: Connection

    func connect() {
        let defaults = UserDefaults.standard
        let urlString = defaults.string(forKey: Settings.urlKey) ?? Settings.defaultURL
        let user = defaults.string(forKey: Settings.userKey) ?? ""
        pollTask?.cancel()
        commentTask?.cancel()
        commentTask = nil
        torrents = []
        files = []
        filesHash = nil
        comments = [:]
        commentsFetched = []
        serverCategories = []
        serverTags = []
        categories = []
        tags = []
        categoryFilter = .all
        tagFilter = .all
        hasLoaded = false
        errorText = nil
        serverLabel = URL(string: urlString)?.host ?? urlString
        vpn = .checking

        guard let url = URL(string: urlString), url.scheme != nil, url.host != nil else {
            client = nil
            errorText = "Invalid server URL: \(urlString)"
            return
        }
        let password = Keychain.password(account: Settings.keychainAccount(url: urlString, user: user)) ?? ""
        client = QBClient(base: url, username: user, password: password)
        pollTask = Task { [weak self] in
            var tick = 0
            while !Task.isCancelled {
                await self?.refresh()
                if tick % 5 == 0 { await self?.checkVPN() } // every 10 s
                if tick % 15 == 0 { // every 30 s
                    await self?.loadQueueing()
                    await self?.loadLabels()
                }
                tick += 1
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    func refresh() async {
        guard let client else { return }
        do {
            var list = try await client.torrents()
            guard client === self.client else { return } // reconnected meanwhile
            if !pendingDeletes.isEmpty {
                let returned = Set(list.map(\.hash))
                pendingDeletes.formIntersection(returned)
                list.removeAll { pendingDeletes.contains($0.hash) }
            }
            torrents = list
            updateLabels()
            hasLoaded = true
            errorText = nil
            for t in list where t.comment != nil {
                comments[t.hash] = t.comment
                commentsFetched.insert(t.hash)
            }
            let present = Set(list.map(\.hash))
            if !selection.isSubset(of: present) { selection.formIntersection(present) }
            loadMissingComments()
        } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
            errorText = error.localizedDescription
            return
        }
        await loadFiles()
    }

    func loadQueueing() async {
        guard let client, let on = try? await client.queueingEnabled(), client === self.client else { return }
        queueingEnabled = on
    }

    func checkVPN() async {
        guard let client else { return }
        let external = (try? await client.externalAddresses()) ?? []
        let pia = await PIA.info()
        guard client === self.client else { return }
        vpn = VPNStatus.evaluate(serverHost: client.base.host, external: external, pia: pia)
    }

    // MARK: Contents pane

    /// The contents pane shows a torrent only when exactly one is selected.
    var contentsHash: String? { selection.count == 1 ? selection.first : nil }

    func selectionChanged() {
        popoverHash = nil
        if filesHash != contentsHash {
            files = []
            filesHash = nil
        }
        Task { await loadFiles() }
    }

    func loadFiles() async {
        guard showContents, let client, let hash = contentsHash else { return }
        guard priorityWrites == 0 else { return }
        do {
            let list = try await client.files(hash: hash)
            guard contentsHash == hash, priorityWrites == 0 else { return }
            if files != list || filesHash != hash {
                files = list
                filesHash = hash
            }
        } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
            flash("Couldn't load contents: \(error.localizedDescription)")
        }
    }

    /// Checks or unchecks files (priority 1 = download, 0 = skip).
    func setWanted(_ indices: [Int], _ wanted: Bool) {
        guard let client, let hash = filesHash else { return }
        let ids = Set(indices)
        let priority = wanted ? 1 : 0
        // Only touch files whose state changes, so a "high" priority set in qBittorrent survives.
        var changed: [Int] = []
        for i in files.indices where ids.contains(files[i].index) && files[i].wanted != wanted {
            files[i].priority = priority
            changed.append(files[i].index)
        }
        guard !changed.isEmpty else { return }
        let indices = changed
        priorityWrites += 1
        Task { [weak self] in
            do {
                try await client.setFilePriority(hash: hash, indices: indices, priority: priority)
                self?.priorityWrites -= 1
            } catch {
                guard let self else { return }
                self.priorityWrites -= 1
                NSSound.beep()
                self.flash("Couldn't change files: \(error.localizedDescription)")
                await self.loadFiles()
            }
        }
    }

    /// Checks these files and unchecks all others in the torrent.
    func setOnlyWanted(_ indices: [Int]) {
        let ids = Set(indices)
        setWanted(indices, true)
        setWanted(files.map(\.index).filter { !ids.contains($0) }, false)
    }

    /// Opens a file from the contents pane in its default app (reveals it if it isn't complete).
    func openFile(_ relativePath: String) {
        guard let t = torrent(filesHash) else { return }
        let path = (t.savePath as NSString).appendingPathComponent(relativePath)
        if FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
        } else {
            revealFile(relativePath)
        }
    }

    func revealFile(_ relativePath: String) {
        guard let t = torrent(filesHash) else { return }
        let path = (t.savePath as NSString).appendingPathComponent(relativePath)
        reveal(path, fallback: (path as NSString).deletingLastPathComponent)
    }

    func flash(_ message: String) {
        notice = message
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { self?.notice = nil }
        }
    }

    /// Older qBittorrent versions don't include `comment` in torrents/info,
    /// so fetch it per torrent from torrents/properties (4 at a time).
    private func loadMissingComments() {
        guard commentTask == nil, let client else { return }
        let missing = torrents
            .filter { !commentsFetched.contains($0.hash) && !$0.isFetchingMetadata }
            .map(\.hash)
        guard !missing.isEmpty else { return }
        commentTask = Task { [weak self] in
            await withTaskGroup(of: (String, String?).self) { group in
                var pending = missing.makeIterator()
                func enqueue() {
                    guard let hash = pending.next() else { return }
                    group.addTask { (hash, try? await client.comment(hash: hash)) }
                }
                for _ in 0..<4 { enqueue() }
                while let (hash, comment) = await group.next() {
                    if Task.isCancelled { group.cancelAll(); break }
                    if let comment, let self, client === self.client {
                        self.comments[hash] = comment
                        self.commentsFetched.insert(hash)
                    }
                    enqueue()
                }
            }
            if let self, client === self.client { self.commentTask = nil }
        }
    }

    // MARK: Actions on torrents

    func toggleComment(_ hash: String?) {
        guard let hash, comment(for: hash) != nil else { NSSound.beep(); return }
        popoverHash = popoverHash == hash ? nil : hash
    }

    /// Link icon / ⇧Return: open the comment's link, or show the comment if it has none.
    func openLink(_ hash: String?) {
        guard let hash, let comment = comment(for: hash) else { NSSound.beep(); return }
        if let url = CommentLink.firstURL(in: comment) {
            popoverHash = nil
            NSWorkspace.shared.open(url)
        } else {
            popoverHash = hash
        }
    }

    /// Starts the torrents if all are stopped, otherwise stops them.
    func toggleRunning(_ hashes: [String]) {
        guard !hashes.isEmpty else { NSSound.beep(); return }
        setRunning(allStopped(hashes), hashes: hashes)
    }

    func setRunning(_ running: Bool, hashes: [String]) {
        guard let client, !hashes.isEmpty else { return }
        Task { [weak self] in
            do {
                try await client.setRunning(running, hashes: hashes)
                await self?.refresh()
            } catch {
                NSSound.beep()
                self?.flash("\(running ? "Start" : "Stop") failed: \(error.localizedDescription)")
            }
        }
    }

    /// Runs a qBittorrent torrent action, then refreshes so the list shows the result.
    func perform(_ action: String, _ hashes: [String], extra: [String: String] = [:], label: String, done: String? = nil) {
        guard let client, !hashes.isEmpty else {
            Log.write("\(action): nothing to act on")
            NSSound.beep(); return
        }
        Task { [weak self] in
            do {
                try await client.torrentAction(action, hashes: hashes, extra: extra)
                Log.write("\(action) \(extra) on \(hashes.count) torrent(s): ok")
                if let done { self?.flash(done) }
                await self?.refresh()
            } catch {
                Log.write("\(action) \(extra) on \(hashes.count) torrent(s): \(error.localizedDescription)")
                NSSound.beep()
                self?.flash("\(label) failed: \(error.localizedDescription)")
            }
        }
    }

    /// Moves the torrents' files to a folder chosen in an Open panel (torrents/setLocation).
    func chooseLocation(_ hashes: [String]) {
        guard !hashes.isEmpty, let first = torrent(hashes.first) else { NSSound.beep(); return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Move Here"
        panel.message = hashes.count == 1 ? "New download location for “\(first.name)”"
                                          : "New download location for \(hashes.count) torrents"
        if FileManager.default.fileExists(atPath: first.savePath) {
            panel.directoryURL = URL(fileURLWithPath: first.savePath)
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        perform("setLocation", hashes, extra: ["location": url.path], label: "Set location",
                done: "Moving \(hashes.count == 1 ? "files" : "\(hashes.count) torrents") to \(url.lastPathComponent)")
    }

    /// Turns force start on for all, unless all already have it.
    func toggleForceStart(_ hashes: [String]) {
        setForceStart(hashes, !allForced(hashes))
    }

    func setForceStart(_ hashes: [String], _ on: Bool) {
        perform("setForceStart", hashes, extra: ["value": on ? "true" : "false"], label: "Force start")
    }

    func recheck(_ hashes: [String]) { perform("recheck", hashes, label: "Recheck", done: "Rechecking…") }
    func reannounce(_ hashes: [String]) { perform("reannounce", hashes, label: "Reannounce", done: "Reannounced to trackers") }
    func toggleSequential(_ hashes: [String]) { perform("toggleSequentialDownload", hashes, label: "Sequential download") }
    func toggleFirstLast(_ hashes: [String]) { perform("toggleFirstLastPiecePrio", hashes, label: "First/last piece priority") }
    /// action: topPrio, increasePrio, decreasePrio, bottomPrio
    func moveInQueue(_ hashes: [String], _ action: String) { perform(action, hashes, label: "Queue move") }

    /// Stops the torrent, then starts it again (drops and re-establishes its peer connections).
    func restart(_ hashes: [String]) {
        guard let client, !hashes.isEmpty else { NSSound.beep(); return }
        Task { [weak self] in
            do {
                try await client.setRunning(false, hashes: hashes)
                try await Task.sleep(for: .milliseconds(800))
                try await client.setRunning(true, hashes: hashes)
                self?.flash("Restarted")
                await self?.refresh()
            } catch is CancellationError {
            } catch {
                NSSound.beep()
                self?.flash("Restart failed: \(error.localizedDescription)")
            }
        }
    }

    /// Copies one line per torrent.
    func copyMagnet(_ hashes: [String]) {
        let links = hashes.compactMap { torrent($0)?.magnetURI }.filter { !$0.isEmpty }
        guard !links.isEmpty else { NSSound.beep(); return }
        copy(links.joined(separator: "\n"))
        flash(links.count == 1 ? "Magnet link copied" : "\(links.count) magnet links copied")
    }

    func copyHash(_ hashes: [String]) {
        guard !hashes.isEmpty else { return }
        copy(hashes.joined(separator: "\n"))
    }

    func copyPath(_ hashes: [String]) {
        let paths = hashes.compactMap { torrent($0)?.localPath }
        guard !paths.isEmpty else { return }
        copy(paths.joined(separator: "\n"))
    }

    /// Removes the torrent from qBittorrent without asking (also deleting its
    /// downloaded files when `deleteFiles` is true), and selects the next row
    /// so ⌫ can be pressed repeatedly.
    func remove(_ hashes: [String], deleteFiles: Bool = false) {
        let list = visible
        let gone = Set(hashes)
        guard let client, !gone.isEmpty, let last = list.lastIndex(where: { gone.contains($0.hash) }) else {
            NSSound.beep(); return
        }
        // Next remaining row below the last removed one, else the nearest above.
        let next = list[(last + 1)...].first { !gone.contains($0.hash) }
            ?? list[..<last].last { !gone.contains($0.hash) }
        pendingDeletes.formUnion(gone)
        torrents.removeAll { gone.contains($0.hash) }
        popoverHash = nil
        selection = next.map { [$0.hash] } ?? []
        Task { [weak self] in
            do {
                try await client.delete(hashes: Array(gone), deleteFiles: deleteFiles)
            } catch {
                guard let self else { return }
                self.pendingDeletes.subtract(gone)
                await self.refresh() // brings the torrent back
                NSSound.beep()
                self.flash("Remove failed: \(error.localizedDescription)")
            }
        }
    }

    /// Finder icon / Return / double-click: open the torrent's folder, or reveal its file.
    func showInFinder(_ hashes: [String]) {
        let list = hashes.compactMap(torrent)
        guard !list.isEmpty else { NSSound.beep(); return }
        for t in list.prefix(10) { reveal(t.localPath, fallback: t.savePath) }
    }

    private func reveal(_ path: String, fallback: String) {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: path, isDirectory: &isDir) {
            showInFileViewer(URL(fileURLWithPath: path), isFolder: isDir.boolValue)
        } else if fm.fileExists(atPath: path + ".!qB") { // incomplete file with qBittorrent's extension
            showInFileViewer(URL(fileURLWithPath: path + ".!qB"), isFolder: false)
        } else if !fallback.isEmpty, fm.fileExists(atPath: fallback) {
            showInFileViewer(URL(fileURLWithPath: fallback), isFolder: true)
        } else {
            NSSound.beep()
            flash("Not found on this Mac: \(path)")
        }
    }

    /// The file browser's name for menu labels ("Finder", or e.g. "Explorer").
    var fileViewerName: String {
        guard let id = UserDefaults.standard.string(forKey: "NSFileViewer"), id != "com.apple.finder",
              let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return "Finder" }
        return FileManager.default.displayName(atPath: app.path).replacingOccurrences(of: ".app", with: "")
    }

    /// Opens a folder or reveals a file in the user's file browser: the app set as the
    /// system-wide `NSFileViewer` (e.g. a Finder replacement), otherwise Finder.
    private func showInFileViewer(_ url: URL, isFolder: Bool) {
        if let id = UserDefaults.standard.string(forKey: "NSFileViewer"), id != "com.apple.finder",
           let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            // A file browser opens folders and reveals (selects) files it is handed.
            NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
        } else if isFolder {
            NSWorkspace.shared.open(url)
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    func copyComment(_ hash: String?) {
        guard let hash, let comment = comment(for: hash) else { NSSound.beep(); return }
        copy(comment)
    }

    func copyName(_ hashes: [String]) {
        let names = hashes.compactMap { torrent($0)?.name }
        guard !names.isEmpty else { return }
        copy(names.joined(separator: "\n"))
    }

    // MARK: Categories and tags

    /// category "" removes the category.
    func setCategory(_ hashes: [String], _ category: String) {
        perform("setCategory", hashes, extra: ["category": category], label: "Set category",
                done: category.isEmpty ? "Category removed" : "Moved \(hashes.count) to \(category)")
    }

    func addTag(_ hashes: [String], _ tag: String) {
        perform("addTags", hashes, extra: ["tags": tag], label: "Add tag", done: "Tagged \(hashes.count) with \(tag)")
    }

    /// tag nil removes every tag.
    func removeTag(_ hashes: [String], _ tag: String?) {
        perform("removeTags", hashes, extra: ["tags": tag ?? ""], label: "Remove tag",
                done: tag.map { "Removed tag \($0)" } ?? "Tags removed")
    }

    /// Creates a category on the server, then assigns it to `hashes` (if any).
    func createCategory(_ name: String, for hashes: [String] = []) {
        labelChange("Couldn't create category", { try await $0.createCategory(name) }) { store in
            store.serverCategories.append(name)
            if !hashes.isEmpty { store.setCategory(hashes, name) }
        }
    }

    func createTag(_ name: String, for hashes: [String] = []) {
        labelChange("Couldn't create tag", { try await $0.createTag(name) }) { store in
            store.serverTags.append(name)
            if !hashes.isEmpty { store.addTag(hashes, name) }
        }
    }

    /// Deletes the category; its torrents become uncategorized (files aren't touched).
    func deleteCategory(_ name: String) {
        labelChange("Couldn't delete category", { try await $0.deleteCategory(name) }) { store in
            store.serverCategories.removeAll { $0 == name }
            if store.categoryFilter == .named(name) { store.categoryFilter = .all }
        }
    }

    func deleteTag(_ name: String) {
        labelChange("Couldn't delete tag", { try await $0.deleteTag(name) }) { store in
            store.serverTags.removeAll { $0 == name }
            if store.tagFilter == .named(name) { store.tagFilter = .all }
        }
    }

    private func labelChange(_ failure: String, _ call: @escaping (QBClient) async throws -> Void,
                             then: @escaping (TorrentStore) -> Void) {
        guard let client else { return }
        Task { [weak self] in
            do {
                try await call(client)
                guard let self else { return }
                then(self)
                await self.refresh()
                await self.loadLabels()
            } catch {
                NSSound.beep()
                self?.flash("\(failure): \(error.localizedDescription)")
            }
        }
    }

    /// Drop of dragged torrents on a sidebar row.
    func drop(_ hashes: [String], onCategory target: LabelFilter) -> Bool {
        switch target {
        case .all: return false
        case .none: setCategory(hashes, "")
        case .named(let n): setCategory(hashes, n)
        }
        return true
    }

    func drop(_ hashes: [String], onTag target: LabelFilter) -> Bool {
        switch target {
        case .all: return false
        case .none: removeTag(hashes, nil)
        case .named(let n): addTag(hashes, n)
        }
        return true
    }

    /// Dragging a selected row drags the whole selection.
    func dragged(_ items: [String]) -> [String] {
        let known = items.filter { torrent($0) != nil }
        return known.contains(where: selection.contains) ? Array(Set(known).union(selection)) : known
    }

    private func copy(_ s: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
    }
}
