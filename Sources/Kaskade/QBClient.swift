import Foundation
import Security

/// Minimal client for the qBittorrent Web API v2.
actor QBClient {
    enum QBError: LocalizedError {
        case badCredentials
        case banned
        case http(Int)

        var errorDescription: String? {
            switch self {
            case .badCredentials: "Login failed: wrong username or password."
            case .banned: "Login refused: this client is temporarily banned after too many failed attempts."
            case .http(let code): "Server returned HTTP \(code)."
            }
        }
    }

    let base: URL
    private let username: String
    private let password: String
    private let session: URLSession
    private var hasStartStop: Bool?

    init(base: URL, username: String, password: String) {
        self.base = base
        self.username = username
        self.password = password
        let config = URLSessionConfiguration.ephemeral // private cookie jar for the SID cookie
        config.timeoutIntervalForRequest = 10
        config.urlCache = nil // never serve a stale torrent list
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: config)
    }

    func torrents() async throws -> [Torrent] {
        try JSONDecoder().decode([Torrent].self, from: await get("torrents/info"))
    }

    /// qBittorrent's last external addresses (qBittorrent 5.0+; empty strings before that).
    func externalAddresses() async throws -> [String] {
        struct Info: Decodable {
            let v4: String?, v6: String?
            enum CodingKeys: String, CodingKey { case v4 = "last_external_address_v4", v6 = "last_external_address_v6" }
        }
        let info = try JSONDecoder().decode(Info.self, from: await get("transfer/info"))
        return [info.v4 ?? "", info.v6 ?? ""]
    }

    func comment(hash: String) async throws -> String {
        struct Properties: Decodable { let comment: String? }
        let data = try await get("torrents/properties", query: ["hash": hash])
        return try JSONDecoder().decode(Properties.self, from: data).comment ?? ""
    }

    func files(hash: String) async throws -> [TorrentFile] {
        var files = try JSONDecoder().decode([TorrentFile].self, from: await get("torrents/files", query: ["hash": hash]))
        for i in files.indices where files[i].index < 0 { files[i].index = i }
        return files
    }

    /// Priority 0 skips the files; 1 downloads them normally.
    func setFilePriority(hash: String, indices: [Int], priority: Int) async throws {
        _ = try await authorized { self.request("torrents/filePrio", form: [
            "hash": hash,
            "id": indices.map(String.init).joined(separator: "|"),
            "priority": String(priority),
        ]) }
    }

    /// Starts or stops torrents; pass ["all"] for every torrent.
    func setRunning(_ running: Bool, hashes: [String]) async throws {
        if hasStartStop == nil {
            // qBittorrent 5 (Web API 2.11) renamed pause/resume to stop/start.
            let version = String(decoding: try await get("app/webapiVersion"), as: UTF8.self)
            hasStartStop = version.compare("2.11", options: .numeric) != .orderedAscending
        }
        let action = hasStartStop! ? (running ? "start" : "stop") : (running ? "resume" : "pause")
        _ = try await authorized { self.request("torrents/\(action)", form: ["hashes": hashes.joined(separator: "|")]) }
    }

    /// One-shot torrent actions that take only `hashes` (plus optional extra fields), e.g.
    /// recheck, reannounce, toggleSequentialDownload, toggleFirstLastPiecePrio,
    /// topPrio/increasePrio/decreasePrio/bottomPrio, setForceStart (value=true|false).
    func torrentAction(_ action: String, hashes: [String], extra: [String: String] = [:]) async throws {
        var form = extra
        form["hashes"] = hashes.joined(separator: "|")
        _ = try await authorized { self.request("torrents/\(action)", form: form) }
    }

    /// Category names (torrents/categories returns an object keyed by name).
    func categories() async throws -> [String] {
        let obj = try JSONSerialization.jsonObject(with: await get("torrents/categories"))
        return (obj as? [String: Any])?.keys.map { $0 } ?? []
    }

    func createCategory(_ name: String) async throws {
        _ = try await authorized { self.request("torrents/createCategory", form: ["category": name, "savePath": ""]) }
    }

    func createTag(_ name: String) async throws {
        _ = try await authorized { self.request("torrents/createTags", form: ["tags": name]) }
    }

    func deleteCategory(_ name: String) async throws {
        _ = try await authorized { self.request("torrents/removeCategories", form: ["categories": name]) }
    }

    func deleteTag(_ name: String) async throws {
        _ = try await authorized { self.request("torrents/deleteTags", form: ["tags": name]) }
    }

    func tags() async throws -> [String] {
        try JSONDecoder().decode([String].self, from: await get("torrents/tags"))
    }

    /// Whether torrent queueing is on (queue position actions need it).
    func queueingEnabled() async throws -> Bool {
        struct Prefs: Decodable { let queueing_enabled: Bool? }
        return try JSONDecoder().decode(Prefs.self, from: await get("app/preferences")).queueing_enabled ?? false
    }

    func login() async throws {
        let (data, response) = try await send(request("auth/login", form: ["username": username, "password": password]))
        if response.statusCode == 403 { throw QBError.banned }
        let body = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard response.statusCode == 200, body == "Ok." else { throw QBError.badCredentials }
    }

    /// Removes torrents. Downloaded data is kept unless `deleteFiles` is true.
    func delete(hashes: [String], deleteFiles: Bool = false) async throws {
        _ = try await authorized { self.request("torrents/delete", form: [
            "hashes": hashes.joined(separator: "|"),
            "deleteFiles": deleteFiles ? "true" : "false",
        ]) }
    }

    private func get(_ path: String, query: [String: String] = [:]) async throws -> Data {
        try await authorized { self.request(path, query: query) }
    }

    /// Sends a request, logging in once and retrying when the session is missing or expired.
    /// (With "bypass authentication for localhost" no login is ever needed.)
    private func authorized(_ make: () -> URLRequest) async throws -> Data {
        var (data, response) = try await send(make())
        if response.statusCode == 401 || response.statusCode == 403 {
            try await login()
            (data, response) = try await send(make())
        }
        guard response.statusCode == 200 else { throw QBError.http(response.statusCode) }
        return data
    }

    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http)
    }

    private func request(_ path: String, query: [String: String] = [:], form: [String: String]? = nil) -> URLRequest {
        var comps = URLComponents(url: base.appendingPathComponent("api/v2/\(path)"), resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            comps.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        var req = URLRequest(url: comps.url!)
        // qBittorrent's CSRF protection compares these against the Host header.
        req.setValue(origin, forHTTPHeaderField: "Origin")
        req.setValue(base.absoluteString, forHTTPHeaderField: "Referer")
        if let form {
            req.httpMethod = "POST"
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.httpBody = Data(Self.encode(form).utf8)
        }
        return req
    }

    private var origin: String {
        var s = "\(base.scheme ?? "http")://\(base.host ?? "localhost")"
        if let port = base.port { s += ":\(port)" }
        return s
    }

    private static func encode(_ form: [String: String]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return form.map { key, value in
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(k)=\(v)"
        }.joined(separator: "&")
    }
}

enum Keychain {
    private static let service = "qb.webui"

    static func password(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func setPassword(_ password: String, account: String) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(base as CFDictionary)
        guard !password.isEmpty else { return }
        var add = base
        add[kSecValueData as String] = Data(password.utf8)
        SecItemAdd(add as CFDictionary, nil)
    }
}
