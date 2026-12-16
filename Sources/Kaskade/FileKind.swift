import Foundation

/// Broad file type, told from the extension, for the contents pane's filter and quick selection.
enum FileKind: Int, CaseIterable, Identifiable {
    case video, picture, audio, subtitle, document, archive, app, other

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .video: "Videos"
        case .picture: "Pictures"
        case .audio: "Audio"
        case .subtitle: "Subtitles"
        case .document: "Documents"
        case .archive: "Archives"
        case .app: "Apps & Disk Images"
        case .other: "Other Files"
        }
    }

    var icon: String {
        switch self {
        case .video: "film"
        case .picture: "photo"
        case .audio: "music.note"
        case .subtitle: "captions.bubble"
        case .document: "doc.text"
        case .archive: "doc.zipper"
        case .app: "app.dashed"
        case .other: "doc"
        }
    }

    init(path: String) {
        var name = path as NSString
        if name.pathExtension.lowercased() == "!qb" { name = name.deletingPathExtension as NSString } // incomplete
        let ext = name.pathExtension.lowercased()
        if let kind = Self.byExtension[ext] {
            self = kind
        } else if ext.wholeMatch(of: #/[rz]?[0-9]{2,3}/#) != nil { // split archives: .r00, .z01, .001
            self = .archive
        } else {
            self = .other
        }
    }

    private static let byExtension: [String: FileKind] = {
        let lists: [(FileKind, String)] = [
            (.video, "mkv mp4 m4v avi mov wmv flv f4v webm mpg mpeg m2v ts m2ts mts vob ogv ogm 3gp 3g2 divx asf rm rmvb"),
            (.picture, "jpg jpeg jpe jfif png gif bmp tif tiff webp heic heif avif jxl svg psd ico raw dng cr2 cr3 nef arw orf rw2 raf"),
            (.audio, "mp3 flac m4a m4b aac ogg oga opus wav wave aif aiff alac ape wma wv dsf dff mka ac3 eac3 dts mid midi"),
            (.subtitle, "srt ass ssa sub idx vtt sup smi"),
            (.document, "pdf epub mobi azw azw3 djvu cbz cbr cb7 txt nfo md rtf doc docx odt xls xlsx ods csv ppt pptx odp html htm pages numbers key"),
            (.archive, "zip rar 7z tar gz tgz bz2 tbz xz txz zst lz lzma cab"),
            (.app, "exe msi app apk ipa dmg pkg iso img bin cue mdf mds nrg deb rpm appimage jar"),
        ]
        var map: [String: FileKind] = [:]
        for (kind, list) in lists {
            for ext in list.split(separator: " ") { map[String(ext)] = kind }
        }
        return map
    }()
}

/// The files of one kind in a torrent.
struct FileGroup: Identifiable {
    let kind: FileKind
    let indices: [Int]
    let size: Int64
    let wantedCount: Int

    var id: FileKind { kind }
    var checkState: CheckState { wantedCount == 0 ? .off : wantedCount == indices.count ? .on : .mixed }

    /// Groups in `FileKind` order, only for the kinds that occur.
    static func groups(_ files: [TorrentFile]) -> [FileGroup] {
        let byKind = Dictionary(grouping: files) { FileKind(path: $0.name) }
        return FileKind.allCases.compactMap { kind in
            byKind[kind].map { list in
                FileGroup(kind: kind, indices: list.map(\.index), size: list.reduce(0) { $0 + $1.size },
                          wantedCount: list.lazy.filter(\.wanted).count)
            }
        }
    }
}
