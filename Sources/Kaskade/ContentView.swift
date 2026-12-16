import AppKit
import SwiftUI

struct ContentView: View {
    let store: TorrentStore
    @AppStorage("sidebarWidth") private var sidebarWidth = 180.0
    @AppStorage(Settings.configuredKey) private var configured = false
    @AppStorage("contentsWidth") private var contentsWidth = 300.0
    @FocusState private var searchFocused: Bool
    @FocusState private var tableFocused: Bool
    @State private var keyMonitor: Any?

    var body: some View {
        @Bindable var store = store
        HStack(spacing: 0) {
            Sidebar(store: store, searchFocused: $searchFocused, onSearchEscape: escapeSearch)
                .frame(width: max(sidebarWidth, 170))
            DragDivider(width: $sidebarWidth, range: 170...320)
            // The header sits under the invisible title bar; TitlebarHeaderFix keeps it clickable.
            TorrentTable(store: store, tableFocused: $tableFocused)
            if store.showContents {
                DragDivider(width: $contentsWidth, range: 200...600, inverted: true)
                ContentsPane(store: store)
                    .frame(width: contentsWidth)
            }
        }
        .ignoresSafeArea()
        .background(WindowConfigurator())
        .sheet(isPresented: $store.showSettings) { SettingsSheet(store: store) }
        .onChange(of: store.searchFocusRequest) { searchFocused = true }
        .onChange(of: store.selection) { store.selectionChanged() }
        .onAppear {
            store.connect()
            if !configured { store.showSettings = true }
            installKeyMonitor()
            TitlebarHeaderFix.install()
            tableFocused = true
        }
        .onDisappear {
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        }
    }

    private func escapeSearch() {
        store.search = ""
        tableFocused = true
    }

    /// Space / Return / ⌫ / Esc act on the selected torrent unless the user is typing
    /// in a text field or a sheet is open. (SwiftUI's focus proxy, not the NSTableView,
    /// is often the first responder, so checking for the table itself is unreliable.)
    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.numericPad, .function, .capsLock])
            guard let window = event.window, !window.isSheet, window.attachedSheet == nil,
                  !(window.firstResponder is NSText) else { return event }
            if mods == .shift, event.keyCode == 51 || event.keyCode == 117 { // ⇧⌫ / ⇧⌦
                store.remove(store.selectedHashes, deleteFiles: true); return nil
            }
            if mods == .shift, event.keyCode == 36 || event.keyCode == 76 { // ⇧Return
                store.openLink(store.current); return nil
            }
            guard mods.isEmpty else { return event }
            switch event.keyCode {
            case 49: // space
                store.toggleComment(store.current); return nil
            case 36, 76: // return, enter
                store.showInFinder(store.selectedHashes); return nil
            case 51, 117: // delete, forward delete
                store.remove(store.selectedHashes); return nil
            case 53 where !store.search.isEmpty: // esc
                store.search = ""; return nil
            default:
                return event
            }
        }
    }
}

// MARK: - Sidebar

private struct Sidebar: View {
    let store: TorrentStore
    var searchFocused: FocusState<Bool>.Binding
    let onSearchEscape: () -> Void

    var body: some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 2) {
                Spacer()
                VPNIndicator(store: store)
                IconButton(systemName: "arrow.clockwise", help: "Refresh (⌘R)") {
                    Task { await store.refresh() }
                }
                IconButton(systemName: "gearshape", help: "Settings (⌘,)") {
                    store.showSettings = true
                }
                IconButton(systemName: "sidebar.right", help: store.showContents ? "Hide Contents (⌥⌘I)" : "Show Contents (⌥⌘I)") {
                    store.showContents.toggle()
                }
            }
            .padding(.leading, 70) // traffic lights
            .padding(.trailing, 6)
            .frame(height: 28)
            .background(WindowDragArea())

            SearchField(text: $store.search, focused: searchFocused, onEscape: onSearchEscape)
                .padding(.horizontal, 8)
                .padding(.bottom, 6)

            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    SidebarSection(title: "Status", key: "sectionStatus") {
                        ForEach(TorrentFilter.allCases) { f in
                            FilterRow(icon: f.icon, title: f.title, count: store.count(f), selected: store.filter == f,
                                      help: f.rawValue < 9 ? "\(f.title) (⌘\(f.rawValue + 1))" : f.title)
                                .onTapGesture { store.filter = f }
                        }
                    }
                    SidebarSection(title: "Categories", key: "sectionCategories",
                                   add: { newCategory() }, addHelp: "New Category") {
                        labelRows(store.categories, current: store.categoryFilter, noneTitle: "Uncategorized",
                                  icon: "folder", count: { store.count(category: $0) },
                                  select: { store.categoryFilter = $0 },
                                  drop: { store.drop(store.dragged($1), onCategory: $0) },
                                  menu: { categoryMenu($0) })
                    }
                    SidebarSection(title: "Tags", key: "sectionTags",
                                   add: { newTag() }, addHelp: "New Tag") {
                        labelRows(store.tags, current: store.tagFilter, noneTitle: "Untagged",
                                  icon: "tag", count: { store.count(tag: $0) },
                                  select: { store.tagFilter = $0 },
                                  drop: { store.drop(store.dragged($1), onTag: $0) },
                                  menu: { tagMenu($0) })
                    }
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 6)
            }
            .scrollIndicators(.never)
            StatusLine(store: store)
        }
        .background(VisualEffect())
    }
}

private struct SearchField: View {
    @Binding var text: String
    var focused: FocusState<Bool>.Binding
    let onEscape: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            TextField("Search", text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .focused(focused)
                .onExitCommand(perform: onEscape)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 6)
        .frame(height: 22)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.07)))
    }
}

extension Sidebar {
    /// "All", "Uncategorized"/"Untagged", then one row per name. Torrents dropped on a row are
    /// moved to that category / given that tag ("Uncategorized"/"Untagged" clears it).
    @ViewBuilder
    func labelRows(_ names: [String], current: LabelFilter, noneTitle: String, icon: String,
                   count: @escaping (LabelFilter) -> Int, select: @escaping (LabelFilter) -> Void,
                   drop: @escaping (LabelFilter, [String]) -> Bool,
                   menu: @escaping (LabelFilter) -> some View) -> some View {
        FilterRow(icon: "tray.full", title: "All", count: count(.all), selected: current == .all)
            .onTapGesture { select(.all) }
            .contextMenu { menu(.all) }
        DropRow(accepts: { drop(.none, $0) }) { targeted in
            FilterRow(icon: icon, title: noneTitle, count: count(.none), selected: current == .none, targeted: targeted)
        }
        .onTapGesture { select(.none) }
        .contextMenu { menu(.none) }
        ForEach(names, id: \.self) { name in
            DropRow(accepts: { drop(.named(name), $0) }) { targeted in
                FilterRow(icon: icon + ".fill", title: name, count: count(.named(name)),
                          selected: current == .named(name), targeted: targeted)
            }
            .onTapGesture { select(.named(name)) }
            .contextMenu { menu(.named(name)) }
        }
    }

    private var selectedCount: String {
        store.selection.count == 1 ? "Selected Torrent" : "\(store.selection.count) Selected Torrents"
    }

    func newCategory() {
        if let name = askName(title: "New Category", message: "Category name:") { store.createCategory(name) }
    }

    func newTag() {
        if let name = askName(title: "New Tag", message: "Tag name:") { store.createTag(name) }
    }

    /// Right-click on a category row: assign it to the selected torrents, create, delete.
    @ViewBuilder
    func categoryMenu(_ target: LabelFilter) -> some View {
        let hashes = store.selectedHashes
        switch target {
        case .named(let name):
            Button("Move \(selectedCount) to “\(name)”") { store.setCategory(hashes, name) }.disabled(hashes.isEmpty)
        case .none:
            Button("Remove Category from \(selectedCount)") { store.setCategory(hashes, "") }.disabled(hashes.isEmpty)
        case .all:
            EmptyView()
        }
        Button("New Category…") { newCategory() }
        Button("New Category for \(selectedCount)…") {
            if let name = askName(title: "New Category", message: "Category name:") { store.createCategory(name, for: hashes) }
        }
        .disabled(hashes.isEmpty)
        if case .named(let name) = target {
            Divider()
            Button("Delete Category “\(name)”") { store.deleteCategory(name) }
        }
    }

    @ViewBuilder
    func tagMenu(_ target: LabelFilter) -> some View {
        let hashes = store.selectedHashes
        switch target {
        case .named(let name):
            Button("Add “\(name)” to \(selectedCount)") { store.addTag(hashes, name) }.disabled(hashes.isEmpty)
            Button("Remove “\(name)” from \(selectedCount)") { store.removeTag(hashes, name) }.disabled(hashes.isEmpty)
        case .none:
            Button("Remove All Tags from \(selectedCount)") { store.removeTag(hashes, nil) }.disabled(hashes.isEmpty)
        case .all:
            EmptyView()
        }
        Button("New Tag…") { newTag() }
        Button("New Tag for \(selectedCount)…") {
            if let name = askName(title: "New Tag", message: "Tag name:") { store.createTag(name, for: hashes) }
        }
        .disabled(hashes.isEmpty)
        if case .named(let name) = target {
            Divider()
            Button("Delete Tag “\(name)”") { store.deleteTag(name) }
        }
    }
}

/// Accepts torrents dragged from the table (their info hashes) and highlights while hovered.
private struct DropRow<Content: View>: View {
    /// Reads every dragged row's text (one info hash each), then calls back on the main actor.
    static func load(_ providers: [NSItemProvider], done: @escaping @MainActor ([String]) -> Void) {
        let group = DispatchGroup()
        let lock = NSLock()
        var items: [String] = []
        for p in providers where p.canLoadObject(ofClass: NSString.self) {
            group.enter()
            _ = p.loadObject(ofClass: NSString.self) { obj, _ in
                if let s = obj as? String {
                    lock.lock()
                    items += s.split(whereSeparator: \.isNewline).map(String.init)
                    lock.unlock()
                }
                group.leave()
            }
        }
        group.notify(queue: .main) { MainActor.assumeIsolated { done(items) } }
    }

    let accepts: ([String]) -> Bool
    @ViewBuilder let content: (Bool) -> Content
    @State private var targeted = false

    var body: some View {
        content(targeted)
            .onDrop(of: [.utf8PlainText, .plainText], isTargeted: $targeted) { providers in
                DropRow.load(providers) { items in
                    Log.write("drop: \(providers.count) item(s), decoded \(items.count)")
                    _ = accepts(items)
                }
                return true
            }
    }
}

/// Collapsible group in the sidebar; collapsed state is remembered.
private struct SidebarSection<Content: View>: View {
    let title: String
    @AppStorage private var expanded: Bool
    /// Shows a + button in the header when set.
    var add: (() -> Void)?
    var addHelp = ""
    @ViewBuilder let content: () -> Content
    @State private var hovering = false

    init(title: String, key: String, add: (() -> Void)? = nil, addHelp: String = "",
         @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        _expanded = AppStorage(wrappedValue: true, key)
        self.add = add
        self.addHelp = addHelp
        self.content = content
    }

    var body: some View {
        Button { withAnimation(.easeOut(duration: 0.15)) { expanded.toggle() } } label: {
            HStack(spacing: 3) {
                Text(title).font(.system(size: 11, weight: .semibold))
                Image(systemName: "chevron.right")
                    .font(.system(size: 8, weight: .bold))
                    .rotationEffect(.degrees(expanded ? 90 : 0))
                Spacer()
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.top, 8)
            .padding(.bottom, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottomTrailing) {
            if let add {
                Button(action: add) {
                    Image(systemName: "plus")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 18, height: 16)
                        .background(RoundedRectangle(cornerRadius: 4).fill(hovering ? Color.primary.opacity(0.1) : .clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .onHover { hovering = $0 }
                .help(addHelp)
                .padding(.trailing, 2)
            }
        }
        if expanded { content() }
    }
}

private struct FilterRow: View {
    let icon: String
    let title: String
    let count: Int
    let selected: Bool
    var targeted = false
    var help: String? = nil

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 11))
                .frame(width: 14)
                .foregroundStyle(selected ? Color.white : .secondary)
            Text(title)
                .font(.system(size: 12))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            Text("\(count)")
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(selected ? Color.white.opacity(0.85) : .secondary)
        }
        .foregroundStyle(selected ? Color.white : .primary)
        .padding(.horizontal, 6)
        .frame(height: 22)
        .background(RoundedRectangle(cornerRadius: 5).fill(selected ? Color.accentColor : .clear))
        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.accentColor, lineWidth: targeted ? 2 : 0))
        .contentShape(Rectangle())
        .help(help ?? title)
    }
}

private struct StatusLine: View {
    let store: TorrentStore

    var body: some View {
        Group {
            if let error = store.errorText {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .help(error)
            } else if !store.hasLoaded {
                Text("Connecting to \(store.serverLabel)…")
            } else {
                let down = store.torrents.reduce(0) { $0 + $1.dlspeed }
                let up = store.torrents.reduce(0) { $0 + $1.upspeed }
                Text("↓ \(Format.speed(down))  ↑ \(Format.speed(up))")
                    .help("Connected to \(store.serverLabel)")
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .truncationMode(.tail)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }
}

// MARK: - Table

private struct TorrentTable: View {
    let store: TorrentStore
    var tableFocused: FocusState<Bool>.Binding
    /// Visible columns, order and widths; changed by right-clicking the header. Saved across launches.
    @State private var columns = TorrentTable.loadColumns()
    private static let columnsKey = "tableColumns"

    private static func loadColumns() -> TableColumnCustomization<Torrent> {
        guard let data = UserDefaults.standard.data(forKey: columnsKey),
              let saved = try? JSONDecoder().decode(TableColumnCustomization<Torrent>.self, from: data)
        else { return TableColumnCustomization() }
        return saved
    }

    /// A plain text column, hidden by default; the full value shows on hover.
    private func col<V: Comparable>(
        _ title: String, _ id: String, _ key: KeyPath<Torrent, V>,
        width: CGFloat = 80, align: Alignment = .trailing, _ text: @escaping (Torrent) -> String
    ) -> some TableColumnContent<Torrent, KeyPathComparator<Torrent>> {
        TableColumn(title, value: key) { t in
            let s = text(t)
            Text(s)
                .monospacedDigit()
                .lineLimit(1)
                .truncationMode(align == .leading ? .middle : .tail)
                .frame(maxWidth: .infinity, alignment: align)
                .help(s)
        }
        .width(min: 40, ideal: width)
        .customizationID(id)
        .defaultVisibility(.hidden)
    }

    var body: some View {
        @Bindable var store = store
        Table(of: Torrent.self, selection: $store.selection, sortOrder: $store.sortOrder, columnCustomization: $columns) {
            TableColumn("Name", value: \.name) { t in
                NameCell(store: store, torrent: t)
            }
            .width(min: 200, ideal: 460)
            .customizationID("name")
            .disabledCustomizationBehavior(.visibility)

            TableColumn("Size", value: \.size) { t in
                Text(Format.bytes(t.size))
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 60, ideal: 80, max: 120)
            .customizationID("size")

            TableColumn("Progress", value: \.progress) { t in
                HStack(spacing: 6) {
                    ProgressView(value: min(max(t.progress, 0), 1))
                        .progressViewStyle(.linear)
                        .controlSize(.small)
                        .tint(t.progress >= 1 ? .green : .accentColor)
                    Text(Format.percent(t.progress))
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .frame(width: 42, alignment: .trailing)
                }
            }
            .width(min: 100, ideal: 150, max: 240)
            .customizationID("progress")

            TableColumn("Status", value: \.statusLabel) { t in
                StatusCell(store: store, torrent: t)
            }
            .width(min: 90, ideal: 170, max: 260)
            .customizationID("status")

            TableColumn("Added On", value: \.addedOn) { t in
                Text(Format.date(t.addedOn))
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .width(min: 90, ideal: 130, max: 200)
            .customizationID("addedOn")

            TableColumn("Actions") { t in
                RowActions(store: store, torrent: t)
            }
            .width(min: 84, ideal: 92, max: 120)
            .customizationID("actions")

            // Optional columns (hidden until turned on from the header's right-click menu).
            Group {
                col("Total Size", "totalSize", \.totalSize) { Format.bytes($0.totalSize) }
                col("Seeds", "seeds", \.numSeeds, width: 70) { Format.peers($0.numSeeds, $0.numComplete) }
                col("Peers", "peers", \.numLeechs, width: 70) { Format.peers($0.numLeechs, $0.numIncomplete) }
                col("Down Speed", "dlspeed", \.dlspeed, width: 90) { Format.activeSpeed($0.dlspeed) }
                col("Up Speed", "upspeed", \.upspeed, width: 90) { Format.activeSpeed($0.upspeed) }
                col("ETA", "eta", \.eta, width: 70) { Format.duration($0.eta) }
                col("Ratio", "ratio", \.ratio, width: 60) { Format.ratio($0.ratio) }
                col("Popularity", "popularity", \.popularity, width: 70) { String(format: "%.2f", $0.popularity) }
                col("Category", "category", \.category, width: 100, align: .leading) { $0.category }
                col("Tags", "tags", \.tags, width: 120, align: .leading) { $0.tags }
            }
            Group {
                col("Completed On", "completionOn", \.completionOn, width: 130) { Format.date($0.completionOn) }
                col("Tracker", "tracker", \.trackerHost, width: 140, align: .leading) { $0.trackerHost }
                col("Down Limit", "dlLimit", \.dlLimit, width: 90) { Format.limit($0.dlLimit) }
                col("Up Limit", "upLimit", \.upLimit, width: 90) { Format.limit($0.upLimit) }
                col("Downloaded", "downloaded", \.downloaded) { Format.bytes($0.downloaded) }
                col("Uploaded", "uploaded", \.uploaded) { Format.bytes($0.uploaded) }
                col("Session Download", "downloadedSession", \.downloadedSession) { Format.bytes($0.downloadedSession) }
                col("Session Upload", "uploadedSession", \.uploadedSession) { Format.bytes($0.uploadedSession) }
                col("Remaining", "amountLeft", \.amountLeft) { Format.bytes($0.amountLeft) }
                col("Time Active", "timeActive", \.timeActive, width: 80) { Format.duration($0.timeActive) }
            }
            Group {
                col("Seeding Time", "seedingTime", \.seedingTime, width: 80) { Format.duration($0.seedingTime) }
                col("Completed", "completed", \.completed) { Format.bytes($0.completed) }
                col("Ratio Limit", "ratioLimit", \.ratioLimit, width: 70) { Format.ratioLimit($0.ratioLimit) }
                col("Last Seen Complete", "seenComplete", \.seenComplete, width: 130) { Format.date($0.seenComplete) }
                col("Last Activity", "lastActivity", \.lastActivity, width: 130) { Format.date($0.lastActivity) }
                col("Availability", "availability", \.availability, width: 70) { $0.availability < 0 ? "–" : String(format: "%.3f", $0.availability) }
                col("Reannounce In", "reannounce", \.reannounce, width: 80) { Format.duration($0.reannounce) }
                col("Queue #", "queue", \.queueSort, width: 55) { $0.priority > 0 ? "\($0.priority)" : "*" }
                col("Connections", "connections", \.connections, width: 70) { "\($0.connections)" }
                col("Wasted", "wasted", \.wasted) { Format.bytes($0.wasted) }
            }
            Group {
                col("Private", "private", \.privateSort, width: 55, align: .center) { $0.isPrivate ? "Yes" : "No" }
                col("Save Path", "savePath", \.savePath, width: 200, align: .leading) { $0.savePath }
                col("Incomplete Save Path", "downloadPath", \.downloadPath, width: 200, align: .leading) { $0.downloadPath }
                col("Content Path", "contentPath", \.contentPath, width: 220, align: .leading) { $0.contentPath }
                col("Info Hash v1", "infohashV1", \.infohashV1, width: 200, align: .leading) { $0.infohashV1 }
                col("Info Hash v2", "infohashV2", \.infohashV2, width: 200, align: .leading) { $0.infohashV2 }
                col("Created By", "createdBy", \.createdBy, width: 120, align: .leading) { $0.createdBy }
                col("Created On", "creationDate", \.creationDate, width: 130) { Format.date($0.creationDate) }
            }
        } rows: {
            // Rows drag their info hash; dropping one selected row drags the whole selection.
            ForEach(store.visible) { t in
                TableRow(t).itemProvider { NSItemProvider(object: t.hash as NSString) }
            }
        }
        .focused(tableFocused)
        .onChange(of: columns) {
            if let data = try? JSONEncoder().encode(columns) {
                UserDefaults.standard.set(data, forKey: Self.columnsKey)
            }
        }
        .contextMenu(forSelectionType: Torrent.ID.self) { ids in
            let hashes = store.visible.map(\.hash).filter(ids.contains) // list order
            let one = hashes.count == 1 ? hashes.first : nil
            let t = store.torrent(hashes.first)
            let comment = one.flatMap(store.comment(for:))
            let suffix = hashes.count > 1 ? " \(hashes.count) Torrents" : ""
            Button((store.allStopped(hashes) ? "Start" : "Stop") + suffix) { store.toggleRunning(hashes) }
            Button(store.allForced(hashes) ? "Turn Off Force Start" : "Force Start") { store.toggleForceStart(hashes) }
            Button("Restart") { store.restart(hashes) }
            Divider()
            Button("Show in \(store.fileViewerName)") { store.showInFinder(hashes) }
            Button("Set Download Location…") { store.chooseLocation(hashes) }
            Button("Open Comment Link") { store.openLink(one) }
                .disabled(comment.flatMap(CommentLink.firstURL(in:)) == nil)
            Button("Show Comment") { store.toggleComment(one) }.disabled(comment == nil)
            Divider()
            Menu("Category") {
                Button("New Category…") {
                    if let name = askName(title: "New Category", message: "Category for \(hashes.count == 1 ? "this torrent" : "\(hashes.count) torrents"):") {
                        store.createCategory(name, for: hashes)
                    }
                }
                Divider()
                Button("None") { store.setCategory(hashes, "") }
                ForEach(store.categories, id: \.self) { c in
                    Toggle(c, isOn: Binding(get: { hashes.allSatisfy { store.torrent($0)?.category == c } },
                                            set: { _ in store.setCategory(hashes, c) }))
                }
            }
            Menu("Tags") {
                Button("Add Tag…") {
                    if let name = askName(title: "Add Tag", message: "Tag to add:") { store.addTag(hashes, name) }
                }
                Button("Remove All Tags") { store.removeTag(hashes, nil) }
                Divider()
                ForEach(store.tags, id: \.self) { tag in
                    let all = hashes.allSatisfy { store.torrent($0)?.tagList.contains(tag) == true }
                    Toggle(tag, isOn: Binding(get: { all },
                                              set: { _ in all ? store.removeTag(hashes, tag) : store.addTag(hashes, tag) }))
                }
            }
            Divider()
            Button("Force Recheck") { store.recheck(hashes) }
            Button("Force Reannounce") { store.reannounce(hashes) }
            Toggle("Download in Sequential Order", isOn: Binding(
                get: { t?.sequential ?? false }, set: { _ in store.toggleSequential(hashes) }))
            Toggle("Download First and Last Pieces First", isOn: Binding(
                get: { t?.firstLastPiecePrio ?? false }, set: { _ in store.toggleFirstLast(hashes) }))
            Menu("Queue") {
                Button("Move to Top") { store.moveInQueue(hashes, "topPrio") }
                Button("Move Up") { store.moveInQueue(hashes, "increasePrio") }
                Button("Move Down") { store.moveInQueue(hashes, "decreasePrio") }
                Button("Move to Bottom") { store.moveInQueue(hashes, "bottomPrio") }
            }
            .disabled(!store.queueingEnabled)
            Divider()
            Menu("Copy") {
                Button("Name") { store.copyName(hashes) }
                Button("Info Hash") { store.copyHash(hashes) }
                Button("Path") { store.copyPath(hashes) }
                Button("Comment") { store.copyComment(one) }.disabled(comment == nil)
            }
            Button(hashes.count > 1 ? "Copy \(hashes.count) Magnet Links" : "Copy Magnet Link") { store.copyMagnet(hashes) }
                .disabled(t?.magnetURI.isEmpty ?? true)
            Divider()
            Button("Remove\(suffix) (Keep Files)") { store.remove(hashes) }
            Button("Remove\(suffix) and Delete Files") { store.remove(hashes, deleteFiles: true) }
        } primaryAction: { ids in
            store.showInFinder(store.visible.map(\.hash).filter(ids.contains))
        }
        .overlay {
            if store.hasLoaded && store.visible.isEmpty {
                Text(store.torrents.isEmpty ? "No torrents" : "No matching torrents")
                    .foregroundStyle(.secondary)
            } else if !store.hasLoaded, store.errorText != nil {
                VStack(spacing: 8) {
                    Text("Can't reach qBittorrent").font(.headline)
                    Text(store.errorText ?? "")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Settings…") { store.showSettings = true }
                }
                .padding(24)
                .frame(maxWidth: 380)
            }
        }
    }
}

private struct NameCell: View {
    let store: TorrentStore
    let torrent: Torrent

    var body: some View {
        let comment = store.comment(for: torrent.hash)
        HStack(spacing: 4) {
            Button { store.showInFinder([torrent.hash]) } label: {
                Image(systemName: "folder")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .frame(width: 16)
            .help("Show in \(store.fileViewerName) (Return)\n\(torrent.localPath)")
            ZStack {
                if let comment {
                    CommentButton(store: store, hash: torrent.hash, comment: comment)
                }
            }
            .frame(width: 16)
            Text(torrent.name)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(torrent.name)
        }
    }
}

private struct CommentButton: View {
    let store: TorrentStore
    let hash: String
    let comment: String

    var body: some View {
        let url = CommentLink.firstURL(in: comment)
        let isLink = url != nil
        Button {
            if let url { NSWorkspace.shared.open(url) } else { store.toggleComment(hash) }
        } label: {
            Image(systemName: isLink ? "link.circle.fill" : "text.bubble.fill")
                .font(.system(size: 12))
                .foregroundStyle(isLink ? Color.accentColor : .secondary)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(url.map { "Open \($0.absoluteString) (⇧Return)\nSpace shows the comment" } ?? "Comment (Space)")
        .popover(isPresented: Binding(
            get: { store.popoverHash == hash },
            set: { shown in if !shown, store.popoverHash == hash { store.popoverHash = nil } }
        ), arrowEdge: .trailing) {
            CommentPopover(comment: comment)
        }
    }
}

private struct CommentPopover: View {
    let comment: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(CommentLink.attributed(comment))
                .font(.system(size: 12))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            if let url = CommentLink.firstURL(in: comment) {
                HStack {
                    Spacer()
                    Button("Open Link") { NSWorkspace.shared.open(url) }
                        .controlSize(.small)
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(10)
        .frame(width: 340, alignment: .leading)
    }
}

/// Per-row buttons: open location, copy magnet, start/stop, remove.
private struct RowActions: View {
    let store: TorrentStore
    let torrent: Torrent

    var body: some View {
        HStack(spacing: 2) {
            RowIcon("folder", help: "Show in \(store.fileViewerName) (Return)\n\(torrent.localPath)") {
                store.showInFinder([torrent.hash])
            }
            RowIcon("link", help: "Copy Magnet Link (⇧⌘M)") { store.copyMagnet([torrent.hash]) }
                .disabled(torrent.magnetURI.isEmpty)
            RowIcon(torrent.isStopped ? "play.fill" : "pause.fill", help: torrent.isStopped ? "Start (⌘P)" : "Stop (⌘P)") {
                store.toggleRunning([torrent.hash])
            }
            RowIcon("trash", help: "Remove torrent, keep files (⌫)\n⇧-click: also delete files (⇧⌫)") {
                store.remove([torrent.hash], deleteFiles: NSEvent.modifierFlags.contains(.shift))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Small borderless icon button for table and list rows, with a hover highlight.
private struct RowIcon: View {
    let systemName: String
    let help: String
    let action: () -> Void
    @State private var hovering = false

    init(_ systemName: String, help: String, action: @escaping () -> Void) {
        self.systemName = systemName
        self.help = help
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 10.5))
                .frame(width: 20, height: 18)
                .background(RoundedRectangle(cornerRadius: 4).fill(hovering ? Color.primary.opacity(0.1) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
        .onHover { hovering = $0 }
        .help(help)
    }
}

private struct StatusCell: View {
    let store: TorrentStore
    let torrent: Torrent

    var body: some View {
        let status = torrent.status
        HStack(spacing: 6) {
            Button { store.toggleRunning([torrent.hash]) } label: {
                Image(systemName: torrent.isStopped ? "play.fill" : "pause.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .frame(width: 14)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .help(torrent.isStopped ? "Start (⌘P)" : "Stop (⌘P)")
            Circle().fill(status.color).frame(width: 7, height: 7)
            Text(status.label).lineLimit(1)
            if torrent.dlspeed > 0 {
                Text("↓ \(Format.speed(torrent.dlspeed))")
                    .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            } else if torrent.upspeed > 0 {
                Text("↑ \(Format.speed(torrent.upspeed))")
                    .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}

// MARK: - Settings

private struct SettingsSheet: View {
    let store: TorrentStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Settings.configuredKey) private var configured = false
    @State private var url = UserDefaults.standard.string(forKey: Settings.urlKey) ?? Settings.defaultURL
    @State private var user = UserDefaults.standard.string(forKey: Settings.userKey) ?? ""
    @State private var password = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("qBittorrent Web UI").font(.headline)
            Form {
                TextField("Server URL", text: $url, prompt: Text(Settings.defaultURL))
                TextField("Username", text: $user, prompt: Text("optional with localhost bypass"))
                SecureField("Password", text: $password)
            }
            .formStyle(.columns)
            Text("Enable it in qBittorrent → Settings → Web UI. Password is stored in the Keychain.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Connect") { save() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 400)
        .onAppear {
            password = Keychain.password(account: Settings.keychainAccount(url: url, user: user)) ?? ""
        }
    }

    private func save() {
        var cleaned = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty { cleaned = Settings.defaultURL }
        if !cleaned.contains("://") { cleaned = "http://" + cleaned }
        let trimmedUser = user.trimmingCharacters(in: .whitespaces)
        UserDefaults.standard.set(cleaned, forKey: Settings.urlKey)
        UserDefaults.standard.set(trimmedUser, forKey: Settings.userKey)
        Keychain.setPassword(password, account: Settings.keychainAccount(url: cleaned, user: trimmedUser))
        configured = true
        dismiss()
        store.connect()
    }
}

// MARK: - Contents pane

private struct ContentsPane: View {
    let store: TorrentStore
    @State private var selection = Set<FileNode.ID>()
    /// File types to show; empty shows everything.
    @State private var kinds = Set<FileKind>()
    @State private var expanded = Set<FileNode.ID>()
    /// Folders closed while filtering, when they are open by default so that matches show.
    @State private var collapsed = Set<FileNode.ID>()

    var body: some View {
        let torrent = store.torrent(store.contentsHash)
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text(torrent?.name ?? "Contents")
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(torrent?.name ?? "")
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(WindowDragArea())
            Divider()
            content(torrent)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onChange(of: store.contentsHash) {
            kinds = []
            selection = []
            expanded = []
            collapsed = []
        }
        .onChange(of: kinds) {
            selection = []
            collapsed = []
        }
    }

    @ViewBuilder
    private func content(_ torrent: Torrent?) -> some View {
        if torrent == nil {
            Text("No selection").foregroundStyle(.secondary)
        } else if store.filesHash != torrent?.hash {
            ProgressView().controlSize(.small)
        } else if store.files.isEmpty {
            Text("No files yet (fetching metadata?)").foregroundStyle(.secondary)
        } else {
            let shown = kinds.isEmpty ? store.files : store.files.filter { kinds.contains(FileKind(path: $0.name)) }
            let nodes = FileNode.tree(shown)
            VStack(spacing: 0) {
                FileKindBar(store: store, groups: FileGroup.groups(store.files), shown: shown.map(\.index), kinds: $kinds)
                Divider()
                fileList(nodes)
            }
        }
    }

    private func fileList(_ nodes: [FileNode]) -> some View {
        List(selection: $selection) {
            FileTree(store: store, nodes: nodes, isExpanded: isExpanded)
        }
        .id(kinds) // a fresh list per filter: removing and expanding rows at once upsets NSTableView
        .listStyle(.plain)
        .environment(\.defaultMinListRowHeight, 20)
        .contextMenu(forSelectionType: FileNode.ID.self) { ids in
            let picked = ids.compactMap { find($0, in: nodes) }
            let indices = picked.flatMap(\.fileIndices)
            Button("Download") { store.setWanted(indices, true) }.disabled(indices.isEmpty)
            Button("Don't Download") { store.setWanted(indices, false) }.disabled(indices.isEmpty)
            Divider()
            Button("Show in \(store.fileViewerName)") { if let first = picked.first { store.revealFile(first.id) } }
                .disabled(picked.isEmpty)
        } primaryAction: { ids in
            if let id = ids.first { store.revealFile(id) }
        }
    }

    private func isExpanded(_ id: FileNode.ID) -> Binding<Bool> {
        kinds.isEmpty
            ? Binding(get: { expanded.contains(id) },
                      set: { if $0 { expanded.insert(id) } else { expanded.remove(id) } })
            : Binding(get: { !collapsed.contains(id) },
                      set: { if $0 { collapsed.remove(id) } else { collapsed.insert(id) } })
    }

    private func find(_ id: FileNode.ID, in nodes: [FileNode]) -> FileNode? {
        for n in nodes {
            if n.id == id { return n }
            if let c = n.children, let hit = find(id, in: c) { return hit }
        }
        return nil
    }
}

/// Rows for files and (recursively) folders.
private struct FileTree: View {
    let store: TorrentStore
    let nodes: [FileNode]
    let isExpanded: (FileNode.ID) -> Binding<Bool>

    var body: some View {
        ForEach(nodes) { node in
            if let children = node.children {
                DisclosureGroup(isExpanded: isExpanded(node.id)) {
                    FileTree(store: store, nodes: children, isExpanded: isExpanded)
                } label: {
                    FileRow(store: store, node: node)
                }
                .tag(node.id)
            } else {
                FileRow(store: store, node: node).tag(node.id)
            }
        }
    }
}

/// Row above the files: a button per file type to filter by, and a menu to check files by type.
private struct FileKindBar: View {
    let store: TorrentStore
    let groups: [FileGroup]
    /// Ids of the files the filter lets through.
    let shown: [Int]
    @Binding var kinds: Set<FileKind>

    var body: some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal) {
                HStack(spacing: 2) {
                    ForEach(groups) { group in
                        FileKindButton(group: group, active: kinds.contains(group.kind)) { toggle(group.kind) }
                            .contextMenu { actions(group) }
                    }
                }
            }
            .scrollIndicators(.never)
            if !kinds.isEmpty {
                RowIcon("xmark.circle.fill", help: "Show All Files") { kinds = [] }
            }
            Menu {
                Button(kinds.isEmpty ? "Check All" : "Check All Shown") { store.setWanted(shown, true) }
                Button(kinds.isEmpty ? "Uncheck All" : "Uncheck All Shown") { store.setWanted(shown, false) }
                if !kinds.isEmpty {
                    Button("Check Only Shown") { store.setOnlyWanted(shown) }
                }
                Divider()
                ForEach(groups) { group in
                    Menu {
                        actions(group)
                    } label: {
                        Label("\(group.kind.title) (\(group.wantedCount) of \(group.indices.count))", systemImage: group.kind.icon)
                    }
                }
            } label: {
                Image(systemName: "checklist").font(.system(size: 11))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Choose files to download by type")
        }
        .padding(.horizontal, 8)
        .frame(height: 26)
    }

    @ViewBuilder
    private func actions(_ group: FileGroup) -> some View {
        Button("Check All \(group.kind.title)") { store.setWanted(group.indices, true) }
            .disabled(group.checkState == .on)
        Button("Uncheck All \(group.kind.title)") { store.setWanted(group.indices, false) }
            .disabled(group.checkState == .off)
        Button("Check Only \(group.kind.title)") { store.setOnlyWanted(group.indices) }
    }

    /// Click shows only that type (again: everything); ⌘-click adds or removes it.
    private func toggle(_ kind: FileKind) {
        // The click's own modifiers: ⌘ may be up again by the time this runs.
        if (NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags).contains(.command) {
            kinds.formSymmetricDifference([kind])
        } else {
            kinds = kinds == [kind] ? [] : [kind]
        }
    }
}

private struct FileKindButton: View {
    let group: FileGroup
    let active: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: group.kind.icon).font(.system(size: 10.5))
                Text("\(group.indices.count)").font(.system(size: 11)).monospacedDigit()
            }
            .padding(.horizontal, 5)
            .frame(height: 18)
            .foregroundStyle(active ? Color.white : .secondary)
            .background(RoundedRectangle(cornerRadius: 4)
                .fill(active ? Color.accentColor : hovering ? Color.primary.opacity(0.1) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("\(group.kind.title): \(group.indices.count), \(Format.bytes(group.size))\nClick to show only these, ⌘-click to combine types")
        .accessibilityLabel("\(group.kind.title), \(group.indices.count)")
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

private struct FileRow: View {
    let store: TorrentStore
    let node: FileNode
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 5) {
            Button {
                store.setWanted(node.fileIndices, node.checkState != .on)
            } label: {
                Image(systemName: checkIcon)
                    .font(.system(size: 12))
                    .foregroundStyle(node.checkState == .off ? Color.secondary : Color.accentColor)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .help(node.checkState == .on ? "Don't download" : "Download")
            Image(systemName: node.isFolder ? "folder" : FileKind(path: node.name).icon)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 14)
            Text(node.name)
                .font(.system(size: 12))
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(node.checkState == .off ? .secondary : .primary)
                .help(node.id)
            Spacer(minLength: 4)
            if hovering {
                if !node.isFolder {
                    RowIcon("arrow.up.forward.app", help: "Open") { store.openFile(node.id) }
                }
                RowIcon("folder", help: "Show in \(store.fileViewerName)") { store.revealFile(node.id) }
            }
            Text(Format.bytes(node.size))
                .font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary)
                .lineLimit(1)
            Text(Format.percent(node.progress))
                .font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary)
                .frame(width: 40, alignment: .trailing)
        }
        .onHover { hovering = $0 }
    }

    private var checkIcon: String {
        switch node.checkState {
        case .on: "checkmark.square.fill"
        case .off: "square"
        case .mixed: "minus.square.fill"
        }
    }
}

/// Shield in the sidebar header: green when qBittorrent goes through PIA, red when exposed.
private struct VPNIndicator: View {
    let store: TorrentStore
    @State private var hovering = false

    var body: some View {
        Button { Task { await store.checkVPN() } } label: {
            Image(systemName: store.vpn.icon)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(store.vpn.color)
                .frame(width: 24, height: 22)
                .background(RoundedRectangle(cornerRadius: 5).fill(hovering ? Color.primary.opacity(0.1) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(store.vpn.detail + "\n(click to check again)")
    }
}

/// Small text prompt for a new category or tag name; nil when cancelled or empty.
@MainActor
func askName(title: String, message: String) -> String? {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = message
    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 22))
    alert.accessoryView = field
    alert.addButton(withTitle: "OK")
    alert.addButton(withTitle: "Cancel")
    alert.window.initialFirstResponder = field
    guard alert.runModal() == .alertFirstButtonReturn else { return nil }
    let name = field.stringValue.trimmingCharacters(in: .whitespaces)
    return name.isEmpty ? nil : name
}
