import Foundation
import UIKit

/// Hands a playback task to Rex through its documented module callback route
/// (`rex://module-callback`), then Rex's own player reads the addresses from the bridge module.
///
/// Only temporary loopback URLs are shared. Upstream headers stay in TurboHub.
enum RexBridge {

    static let moduleID = "turbohub.bridge"
    static let moduleName = "TurboHub 桥接"

    /// Module script, served from the repository through jsDelivr (reachable from mainland networks).
    static let moduleScriptURL = "https://cdn.jsdelivr.net/gh/LUNBATiC/TurboHub@v1.0.0/TurboHub/Resources/TurboHubBridge.js"
    static let moduleScriptFallbackURL = "https://raw.githubusercontent.com/LUNBATiC/TurboHub/v1.0.0/TurboHub/Resources/TurboHubBridge.js"
    static let moduleSourcePageURL = "https://github.com/LUNBATiC/TurboHub/blob/main/TurboHub/Resources/TurboHubBridge.js"

    struct Episode {
        var id: String
        var name: String
        var season: Int?
        var number: Int?
        var url: String
        var headers: [String: String]
        var subtitleURL: String?
        var subtitleHeaders: [String: String] = [:]
    }

    struct PlaybackTask {
        var title: String
        var poster: String?
        var libraryName: String?
        var siteName: String?
        var lineName: String?
        var synopsis: String?
        var startPosition: Double?
        var headers: [String: String]
        var episodes: [Episode]
    }

    // MARK: - Links

    /// Imports the module into Rex. The `rex://widget?url=` route is used by community module catalogs.
    static func installURL(scheme: String = "rex") -> URL? {
        makeURL(scheme: scheme, route: "widget", query: [("url", moduleScriptURL)])
    }

    /// Sends an already-built playback payload to the module.
    static func handoffURL(payload: String, token: String) -> URL? {
        makeURL(scheme: "rex", route: "module-callback", query: [
            ("id", moduleID),
            ("action", "ingest"),
            ("session", token),
            ("from", "turbohub"),
            ("t", payload)
        ])
    }

    /// Asks the module to report its own state, so the user can confirm the two apps talk to each other.
    static func pingURL() -> URL? {
        makeURL(scheme: "rex", route: "module-callback", query: [
            ("id", moduleID),
            ("action", "ping"),
            ("from", "turbohub")
        ])
    }

    // MARK: - Payload

    /// Encodes the playback task as the compact JSON the module expects.
    /// Keys are short on purpose: the whole payload rides inside one URL.
    static func payloadJSON(for task: PlaybackTask, token: String, now: Date = Date()) -> String? {
        var root: [String: Any] = [
            "v": 1,
            "a": token,
            "t": task.title,
            "at": Int(now.timeIntervalSince1970)
        ]
        if let poster = task.poster, !poster.isEmpty { root["p"] = poster }
        if let libraryName = task.libraryName, !libraryName.isEmpty { root["lib"] = libraryName }
        if let siteName = task.siteName, !siteName.isEmpty { root["site"] = siteName }
        if let lineName = task.lineName, !lineName.isEmpty { root["line"] = lineName }
        if let synopsis = task.synopsis, !synopsis.isEmpty { root["d"] = String(synopsis.prefix(600)) }
        if let position = task.startPosition, position >= 1 { root["pos"] = Int(position) }
        if !task.headers.isEmpty { root["h"] = task.headers }

        var episodes: [[String: Any]] = []
        for episode in task.episodes {
            var item: [String: Any] = ["i": episode.id, "n": episode.name, "u": episode.url]
            if let season = episode.season, season > 0 { item["s"] = season }
            if let number = episode.number, number > 0 { item["e"] = number }
            if !episode.headers.isEmpty { item["h"] = episode.headers }
            if let subtitleURL = episode.subtitleURL, !subtitleURL.isEmpty {
                item["sub"] = subtitleURL
                if !episode.subtitleHeaders.isEmpty { item["sh"] = episode.subtitleHeaders }
            }
            episodes.append(item)
        }
        root["eps"] = episodes

        guard JSONSerialization.isValidJSONObject(root),
              let data = try? JSONSerialization.data(withJSONObject: root, options: []),
              let json = String(data: data, encoding: .utf8) else {
            return nil
        }
        return json
    }

    // MARK: - URL building

    /// Builds a scheme URL by hand instead of through `URLComponents`.
    /// Rex decodes callback parameters with `URLSearchParams` rules, where a literal `+` becomes a space, so every
    /// byte outside the unreserved set — `+` included — is percent-encoded here.
    private static func makeURL(scheme: String, route: String, query: [(String, String)]) -> URL? {
        var parts: [String] = []
        for (name, value) in query {
            parts.append("\(percentEncoded(name))=\(percentEncoded(value))")
        }
        let text = "\(scheme)://\(route)" + (parts.isEmpty ? "" : "?" + parts.joined(separator: "&"))
        guard text.count <= 120_000 else { return nil }
        return URL(string: text)
    }

    private static func percentEncoded(_ raw: String) -> String {
        var output = ""
        output.reserveCapacity(raw.utf8.count)
        for byte in raw.utf8 {
            switch byte {
            case 0x41...0x5A, 0x61...0x7A, 0x30...0x39, 0x2D, 0x2E, 0x5F, 0x7E:
                output.append(Character(UnicodeScalar(byte)))
            default:
                output.append(String(format: "%%%02X", byte))
            }
        }
        return output
    }

    // MARK: - Open

    static func open(_ url: URL) async -> Bool {
        await ExternalPlayerAdapter.open(url)
    }
}
