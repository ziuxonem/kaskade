import SwiftUI

struct Torrent: Identifiable, Hashable, Decodable {
    let hash: String
    let name: String
    let size: Int64
    let progress: Double
    let state: String
    /// Present in `torrents/info` on newer qBittorrent versions; otherwise fetched from `torrents/properties`.
    let comment: String?
    let dlspeed: Int64
    let upspeed: Int64
    let contentPath: String
    let savePath: String
    /// Unix time the torrent was added.
    let addedOn: Int64
    let magnetURI: String
    let forceStart: Bool
    let sequential: Bool
    let firstLastPiecePrio: Bool

    // Extra fields for the optional columns.
    let totalSize: Int64
    let numSeeds: Int64, numComplete: Int64, numLeechs: Int64, numIncomplete: Int64
    let eta: Int64
    let ratio: Double
    let popularity: Double
    let category: String
    let tags: String
    let completionOn: Int64
    let tracker: String
    let dlLimit: Int64, upLimit: Int64
    let downloaded: Int64, uploaded: Int64
    let downloadedSession: Int64, uploadedSession: Int64
    let amountLeft: Int64
    let timeActive: Int64
    let seedingTime: Int64
    let completed: Int64
    let ratioLimit: Double
    let seenComplete: Int64
    let lastActivity: Int64
    let availability: Double
    let reannounce: Int64
    let isPrivate: Bool
    let infohashV1: String, infohashV2: String
    /// Queue position; 0 when not queued (seeding, or queueing off).
    let priority: Int64
    let downloadPath: String
    let connections: Int64
    let createdBy: String
    let creationDate: Int64
    let wasted: Int64

    /// Sort keys for values that aren't Comparable as stored.
    var privateSort: Int { isPrivate ? 1 : 0 }
    var queueSort: Int64 { priority > 0 ? priority : .max }
    var trackerHost: String { URL(string: tracker)?.host ?? tracker }

    var id: String { hash }
    /// Where the torrent's file or root folder lives (content_path needs qBittorrent 4.4+).
    var localPath: String {
        contentPath.isEmpty ? (savePath as NSString).appendingPathComponent(name) : contentPath
    }
    var status: TorrentStatus { TorrentStatus(state: state) }
    var statusLabel: String { status.label }
    var isStopped: Bool { state.hasPrefix("stopped") || state.hasPrefix("paused") }
    var isFetchingMetadata: Bool { state == "metaDL" || state == "forcedMetaDL" }

    enum CodingKeys: String, CodingKey {
        case hash, name, size, progress, state, comment, dlspeed, upspeed
        case contentPath = "content_path", savePath = "save_path", addedOn = "added_on"
        case magnetURI = "magnet_uri", forceStart = "force_start", sequential = "seq_dl"
        case firstLastPiecePrio = "f_l_piece_prio"
        case totalSize = "total_size", numSeeds = "num_seeds", numComplete = "num_complete"
        case numLeechs = "num_leechs", numIncomplete = "num_incomplete", eta, ratio, popularity
        case category, tags, completionOn = "completion_on", tracker, dlLimit = "dl_limit", upLimit = "up_limit"
        case downloaded, uploaded, downloadedSession = "downloaded_session", uploadedSession = "uploaded_session"
        case amountLeft = "amount_left", timeActive = "time_active", seedingTime = "seeding_time", completed
        case ratioLimit = "ratio_limit", seenComplete = "seen_complete", lastActivity = "last_activity"
        case availability, reannounce, isPrivate = "private", infohashV1 = "infohash_v1", infohashV2 = "infohash_v2"
        case priority, downloadPath = "download_path", connections = "connections_count"
        case createdBy = "created_by", creationDate = "creation_date", wasted = "total_wasted"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hash = try c.decode(String.self, forKey: .hash)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? hash
        size = max(0, try c.decodeIfPresent(Int64.self, forKey: .size) ?? 0)
        progress = try c.decodeIfPresent(Double.self, forKey: .progress) ?? 0
        state = try c.decodeIfPresent(String.self, forKey: .state) ?? "unknown"
        comment = try c.decodeIfPresent(String.self, forKey: .comment)
        dlspeed = try c.decodeIfPresent(Int64.self, forKey: .dlspeed) ?? 0
        upspeed = try c.decodeIfPresent(Int64.self, forKey: .upspeed) ?? 0
        contentPath = try c.decodeIfPresent(String.self, forKey: .contentPath) ?? ""
        savePath = try c.decodeIfPresent(String.self, forKey: .savePath) ?? ""
        addedOn = try c.decodeIfPresent(Int64.self, forKey: .addedOn) ?? 0
        magnetURI = try c.decodeIfPresent(String.self, forKey: .magnetURI) ?? ""
        forceStart = try c.decodeIfPresent(Bool.self, forKey: .forceStart) ?? false
        sequential = try c.decodeIfPresent(Bool.self, forKey: .sequential) ?? false
        firstLastPiecePrio = try c.decodeIfPresent(Bool.self, forKey: .firstLastPiecePrio) ?? false

        // Lenient: a missing or oddly typed field becomes a default instead of failing the list.
        func int(_ k: CodingKeys, _ d: Int64 = 0) -> Int64 {
            if let v = try? c.decodeIfPresent(Int64.self, forKey: k) { return v }
            if let v = try? c.decodeIfPresent(Double.self, forKey: k) { return Int64(v) }
            return d
        }
        func dbl(_ k: CodingKeys, _ d: Double = 0) -> Double { (try? c.decodeIfPresent(Double.self, forKey: k)) ?? d }
        func str(_ k: CodingKeys) -> String { (try? c.decodeIfPresent(String.self, forKey: k)) ?? "" }
        totalSize = int(.totalSize, size)
        numSeeds = int(.numSeeds); numComplete = int(.numComplete)
        numLeechs = int(.numLeechs); numIncomplete = int(.numIncomplete)
        eta = int(.eta, 8_640_000)
        ratio = dbl(.ratio); popularity = dbl(.popularity)
        category = str(.category); tags = str(.tags)
        completionOn = int(.completionOn); tracker = str(.tracker)
        dlLimit = int(.dlLimit); upLimit = int(.upLimit)
        downloaded = int(.downloaded); uploaded = int(.uploaded)
        downloadedSession = int(.downloadedSession); uploadedSession = int(.uploadedSession)
        amountLeft = int(.amountLeft); timeActive = int(.timeActive); seedingTime = int(.seedingTime)
        completed = int(.completed); ratioLimit = dbl(.ratioLimit, -2)
        seenComplete = int(.seenComplete); lastActivity = int(.lastActivity)
        availability = dbl(.availability, -1); reannounce = int(.reannounce)
        isPrivate = (try? c.decodeIfPresent(Bool.self, forKey: .isPrivate)) ?? false
        infohashV1 = str(.infohashV1); infohashV2 = str(.infohashV2)
        priority = int(.priority); downloadPath = str(.downloadPath)
        connections = int(.connections); createdBy = str(.createdBy)
        creationDate = int(.creationDate); wasted = int(.wasted)
    }
}

/// One entry of `torrents/files`; `name` is the path relative to the save path.
struct TorrentFile: Decodable, Hashable {
    /// File id for `torrents/filePrio`. Missing before Web API 2.8.2, where it is the list position.
    var index: Int
    let name: String
    let size: Int64
    let progress: Double
    /// 0 = do not download, 1 = normal, 6 = high, 7 = maximum.
    var priority: Int

    var wanted: Bool { priority > 0 }

    enum CodingKeys: String, CodingKey { case index, name, size, progress, priority }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        index = try c.decodeIfPresent(Int.self, forKey: .index) ?? -1
        name = try c.decode(String.self, forKey: .name)
        size = try c.decodeIfPresent(Int64.self, forKey: .size) ?? 0
        progress = try c.decodeIfPresent(Double.self, forKey: .progress) ?? 0
        priority = try c.decodeIfPresent(Int.self, forKey: .priority) ?? 1
    }
}

enum CheckState { case on, off, mixed }

/// A file or folder in the contents pane, built from the flat file list.
struct FileNode: Identifiable, Hashable {
    let id: String          // path relative to the save path
    let name: String
    let size: Int64
    let doneBytes: Double
    let children: [FileNode]?
    /// Ids of every file at or below this node.
    let fileIndices: [Int]
    let wantedCount: Int

    var isFolder: Bool { children != nil }
    var checkState: CheckState {
        wantedCount == 0 ? .off : wantedCount == fileIndices.count ? .on : .mixed
    }
    var progress: Double { size > 0 ? doneBytes / Double(size) : 1 }

    /// Builds the tree, skipping the torrent's own root folder (the pane header names it).
    static func tree(_ files: [TorrentFile]) -> [FileNode] {
        let split = files.map { (parts: $0.name.split(separator: "/").map(String.init), file: $0) }
        var prefix: [String] = []
        if let first = split.first?.parts.first,
           split.allSatisfy({ $0.parts.count > 1 && $0.parts[0] == first }) {
            prefix = [first]
        }
        return build(split.map { (ArraySlice($0.parts.dropFirst(prefix.count)), $0.file) }, prefix: prefix)
    }

    private static func build(_ items: [(parts: ArraySlice<String>, file: TorrentFile)], prefix: [String]) -> [FileNode] {
        var order: [String] = []
        var groups: [String: [(parts: ArraySlice<String>, file: TorrentFile)]] = [:]
        for item in items {
            guard let head = item.parts.first else { continue }
            if groups[head] == nil { order.append(head) }
            groups[head, default: []].append(item)
        }
        let nodes = order.map { name -> FileNode in
            let group = groups[name]!
            let path = (prefix + [name]).joined(separator: "/")
            if group.count == 1, group[0].parts.count == 1 {
                let f = group[0].file
                return FileNode(id: path, name: name, size: f.size, doneBytes: Double(f.size) * f.progress,
                                children: nil, fileIndices: [f.index], wantedCount: f.wanted ? 1 : 0)
            }
            let children = build(group.map { ($0.parts.dropFirst(), $0.file) }, prefix: prefix + [name])
            return FileNode(id: path, name: name,
                            size: children.reduce(0) { $0 + $1.size },
                            doneBytes: children.reduce(0) { $0 + $1.doneBytes },
                            children: children,
                            fileIndices: children.flatMap(\.fileIndices),
                            wantedCount: children.reduce(0) { $0 + $1.wantedCount })
        }
        return nodes.sorted {
            if $0.isFolder != $1.isFolder { return $0.isFolder }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }
}

enum StatusKind {
    case downloading, seeding, stalled, stopped, completed, queued, checking, error, other
}

struct TorrentStatus {
    let label: String
    let kind: StatusKind

    init(state: String) {
        switch state {
        case "downloading": (label, kind) = ("Downloading", .downloading)
        case "forcedDL": (label, kind) = ("[F] Downloading", .downloading)
        case "metaDL", "forcedMetaDL": (label, kind) = ("Fetching metadata", .downloading)
        case "stalledDL": (label, kind) = ("Stalled", .stalled)
        case "uploading", "stalledUP": (label, kind) = ("Seeding", .seeding)
        case "forcedUP": (label, kind) = ("[F] Seeding", .seeding)
        case "pausedDL", "stoppedDL": (label, kind) = ("Stopped", .stopped)
        case "pausedUP", "stoppedUP": (label, kind) = ("Completed", .completed)
        case "queuedDL", "queuedUP": (label, kind) = ("Queued", .queued)
        case "checkingDL", "checkingUP", "checkingResumeData": (label, kind) = ("Checking", .checking)
        case "allocating": (label, kind) = ("Allocating", .checking)
        case "moving": (label, kind) = ("Moving", .checking)
        case "error": (label, kind) = ("Error", .error)
        case "missingFiles": (label, kind) = ("Missing files", .error)
        default: (label, kind) = (state.capitalized, .other)
        }
    }

    var color: Color {
        switch kind {
        case .downloading: .blue
        case .seeding: .green
        case .stalled: .orange
        case .stopped: .gray
        case .completed: .teal
        case .queued: .purple
        case .checking: .yellow
        case .error: .red
        case .other: .secondary
        }
    }
}

/// qBittorrent's status filters, matched the way its Web UI does.
enum TorrentFilter: Int, CaseIterable, Identifiable {
    case all, downloading, seeding, completed, running, stopped, active, inactive
    case stalled, stalledUploading, stalledDownloading, checking, moving, errored

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .all: "All"
        case .downloading: "Downloading"
        case .seeding: "Seeding"
        case .completed: "Completed"
        case .running: "Running"
        case .stopped: "Stopped"
        case .active: "Active"
        case .inactive: "Inactive"
        case .stalled: "Stalled"
        case .stalledUploading: "Stalled Uploading"
        case .stalledDownloading: "Stalled Downloading"
        case .checking: "Checking"
        case .moving: "Moving"
        case .errored: "Errored"
        }
    }

    var icon: String {
        switch self {
        case .all: "tray.full"
        case .downloading: "arrow.down.circle"
        case .seeding: "arrow.up.circle"
        case .completed: "checkmark.circle"
        case .running: "play.circle"
        case .stopped: "stop.circle"
        case .active: "bolt.circle"
        case .inactive: "moon.circle"
        case .stalled: "pause.circle"
        case .stalledUploading: "arrow.up.to.line.circle"
        case .stalledDownloading: "arrow.down.to.line.circle"
        case .checking: "arrow.triangle.2.circlepath.circle"
        case .moving: "arrow.right.circle"
        case .errored: "exclamationmark.triangle"
        }
    }

    private static let downloadingStates: Set = ["downloading", "metaDL", "forcedMetaDL", "stalledDL", "checkingDL",
                                                  "pausedDL", "stoppedDL", "queuedDL", "forcedDL"]
    private static let seedingStates: Set = ["uploading", "stalledUP", "checkingUP", "queuedUP", "forcedUP"]
    private static let completedStates: Set = ["uploading", "stalledUP", "checkingUP", "pausedUP", "stoppedUP",
                                                "queuedUP", "forcedUP"]
    private static let activeStates: Set = ["metaDL", "forcedMetaDL", "downloading", "forcedDL", "uploading", "forcedUP"]

    func matches(_ t: Torrent) -> Bool {
        let s = t.state
        switch self {
        case .all: return true
        case .downloading: return Self.downloadingStates.contains(s)
        case .seeding: return Self.seedingStates.contains(s)
        case .completed: return Self.completedStates.contains(s)
        case .running: return !t.isStopped
        case .stopped: return t.isStopped
        case .active: return Self.isActive(t)
        case .inactive: return !Self.isActive(t)
        case .stalled: return s == "stalledUP" || s == "stalledDL"
        case .stalledUploading: return s == "stalledUP"
        case .stalledDownloading: return s == "stalledDL"
        case .checking: return s == "checkingUP" || s == "checkingDL" || s == "checkingResumeData"
        case .moving: return s == "moving"
        case .errored: return s == "error" || s == "missingFiles" || s == "unknown"
        }
    }

    private static func isActive(_ t: Torrent) -> Bool {
        t.state == "stalledDL" ? t.upspeed > 0 : activeStates.contains(t.state)
    }
}

/// Category / tag filter: everything, only torrents without one, or a named one.
enum LabelFilter: Hashable {
    case all, none, named(String)

    func matches(_ values: [String]) -> Bool {
        switch self {
        case .all: true
        case .none: values.isEmpty
        case .named(let n): values.contains(n)
        }
    }
}

extension Torrent {
    var tagList: [String] {
        tags.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
    var categoryList: [String] { category.isEmpty ? [] : [category] }
}

enum Format {
    static func bytes(_ n: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
    }

    static func speed(_ n: Int64) -> String { bytes(n) + "/s" }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .short
        return f
    }()

    static func date(_ unix: Int64) -> String {
        unix > 0 ? dateFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(unix))) : "–"
    }

    /// Speed column text: blank when idle, like qBittorrent.
    static func activeSpeed(_ n: Int64) -> String { n > 0 ? speed(n) : "" }

    /// Transfer limit: 0 or less means unlimited.
    static func limit(_ n: Int64) -> String { n > 0 ? speed(n) : "∞" }

    /// "3d 4h", "2h 5m", "45s"; qBittorrent uses 8640000 (100 days) for "never".
    static func duration(_ s: Int64) -> String {
        if s >= 8_640_000 { return "∞" }
        if s <= 0 { return "0" }
        let d = s / 86400, h = s % 86400 / 3600, m = s % 3600 / 60
        if d > 0 { return "\(d)d \(h)h" }
        if h > 0 { return "\(h)h \(m)m" }
        if m > 0 { return "\(m)m" }
        return "\(s)s"
    }

    static func ratio(_ r: Double) -> String { r < 0 || r > 9_999 ? "∞" : String(format: "%.2f", r) }

    /// Per-torrent ratio limit: -2 follows the global setting, -1 means none.
    static func ratioLimit(_ r: Double) -> String { r == -2 ? "Global" : r < 0 ? "∞" : String(format: "%.2f", r) }

    static func peers(_ connected: Int64, _ total: Int64) -> String { "\(connected) (\(total))" }

    static func percent(_ p: Double) -> String {
        p >= 1 ? "100%" : String(format: "%.1f%%", p * 100)
    }
}

enum CommentLink {
    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    /// The first link found in the comment, if any.
    static func firstURL(in text: String) -> URL? {
        let ns = text as NSString
        return detector?.firstMatch(in: text, range: NSRange(location: 0, length: ns.length))?.url
    }

    /// The comment with every detected link made clickable.
    static func attributed(_ text: String) -> AttributedString {
        var result = AttributedString(text)
        guard let detector else { return result }
        let ns = text as NSString
        for match in detector.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            guard let url = match.url,
                  let range = Range(match.range, in: text),
                  let lower = AttributedString.Index(range.lowerBound, within: result),
                  let upper = AttributedString.Index(range.upperBound, within: result)
            else { continue }
            result[lower..<upper].link = url
        }
        return result
    }
}
