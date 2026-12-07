import Foundation
import SwiftUI

/// Whether qBittorrent's traffic goes out through the PIA VPN.
///
/// qBittorrent (5.0+) reports the external address peers and trackers see; PIA's
/// `piactl` reports its connection state, VPN IP and your real public IP. The torrent
/// traffic is exposed when PIA is down or qBittorrent's address is your real IP.
struct VPNStatus: Equatable {
    enum Level { case protected, exposed, unknown }

    var level: Level
    var detail: String

    static let checking = VPNStatus(level: .unknown, detail: "Checking PIA VPN…")

    var icon: String {
        switch level {
        case .protected: "lock.shield.fill"
        case .exposed: "exclamationmark.shield.fill"
        case .unknown: "shield"
        }
    }

    var color: Color {
        switch level {
        case .protected: .green
        case .exposed: .red
        case .unknown: .secondary
        }
    }

    /// `external` is qBittorrent's last external IPv4/IPv6 address (empty if unknown).
    static func evaluate(serverHost: String?, external: [String], pia: PIA.Info?) -> VPNStatus {
        let local = ["localhost", "127.0.0.1", "::1", "[::1]"].contains(serverHost?.lowercased() ?? "")
        guard local else {
            return VPNStatus(level: .unknown, detail: "qBittorrent runs on another machine; PIA can only be checked on this Mac.")
        }
        guard let pia else {
            return VPNStatus(level: .unknown, detail: "PIA isn't installed (piactl not found).")
        }
        let ext = external.filter { !$0.isEmpty }
        let extText = ext.isEmpty ? "not reported yet" : ext.joined(separator: ", ")
        guard pia.state == "Connected" else {
            return VPNStatus(level: .exposed, detail: "PIA VPN is \(pia.state.lowercased()).\nqBittorrent's external address: \(extText)")
        }
        let summary = "PIA connected (\(pia.region)), VPN IP \(pia.vpnIP)"
        if !pia.publicIP.isEmpty, ext.contains(pia.publicIP) {
            return VPNStatus(level: .exposed, detail: "qBittorrent is using your real IP \(pia.publicIP)!\n\(summary)")
        }
        if ext.isEmpty {
            return VPNStatus(level: .unknown, detail: "\(summary)\nqBittorrent hasn't reported its external address yet.")
        }
        return VPNStatus(level: .protected, detail: "\(summary)\nqBittorrent's external address: \(extText)")
    }
}

enum PIA {
    struct Info {
        let state: String
        let vpnIP: String
        let publicIP: String
        let region: String
    }

    private static let paths = ["/usr/local/bin/piactl",
                                "/Applications/Private Internet Access.app/Contents/MacOS/piactl"]

    /// Reads PIA's state via piactl; nil when PIA isn't installed.
    static func info() async -> Info? {
        await Task.detached {
            guard let tool = paths.first(where: FileManager.default.isExecutableFile(atPath:)) else { return nil }
            func get(_ key: String) -> String { run(tool, ["get", key]) ?? "" }
            let state = get("connectionstate")
            guard !state.isEmpty else { return nil }
            return Info(state: state, vpnIP: get("vpnip"), publicIP: get("pubip"), region: get("region"))
        }.value
    }

    private static func run(_ tool: String, _ args: [String]) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { return nil }
        let s = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return s == "Unknown" ? "" : s
    }
}
