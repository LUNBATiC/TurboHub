import Foundation

/// Helpers for the playback URLs returned by CatPaw/Open sites.
///
/// CatPaw cloud-drive providers either return:
/// - a loopback proxy URL owned by the bundle (`/spider/.../proxy/<provider>/<id>?pst=...`), where `pst` is
///   base64url(JSON { url, headers, threads, chunkKB, ... }) so the proxy can attach cloud-drive headers; or
/// - a direct CDN/download URL plus a top-level `header` map (for example 115 original quality).
///
/// External player URL schemes (Infuse, SenPlayer) cannot carry custom request headers and the loopback proxy dies
/// once TurboHub is suspended. TurboHub therefore registers a media proxy session with the embedded Node host and
/// hands the player a TurboHub-owned loopback URL. These helpers decode the proxy state and pick a safe filename /
/// extension for that handoff.
public struct PlaybackProxyState: Equatable, Sendable {
    public var url: String
    public var headers: [String: String]
    public var threads: Int?
    public var chunkKB: Int?

    public init(url: String, headers: [String: String] = [:], threads: Int? = nil, chunkKB: Int? = nil) {
        self.url = url
        self.headers = headers
        self.threads = threads
        self.chunkKB = chunkKB
    }
}

public enum PlaybackLinkResolver {
    private static let knownExtensions: Set<String> = [
        "mp4", "mkv", "mov", "ts", "m4v", "avi", "flv", "webm", "m3u8",
        "iso", "mp3", "flac", "aac", "m4a", "mpg", "mpeg", "wmv", "rmvb", "m2ts"
    ]

    public static func directUpstreamURL(from rawURL: String) -> String? {
        proxyState(from: rawURL)?.url
    }

    /// Decodes the base64url `pst` state the CatPaw bundle attaches to cloud proxy URLs.
    public static func proxyState(from rawURL: String) -> PlaybackProxyState? {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: trimmed) else { return nil }
        let items = components.queryItems ?? []

        if let pst = items.first(where: { $0.name.lowercased() == "pst" })?.value, let state = decodePst(pst) {
            return state
        }

        // Some proxies double-encode the query value; decode the whole query once more and retry.
        if let rawQuery = components.percentEncodedQuery,
           let decoded = rawQuery.removingPercentEncoding,
           decoded != rawQuery,
           let decodedComponents = URLComponents(string: "http://placeholder/?" + decoded),
           let pst = decodedComponents.queryItems?.first(where: { $0.name.lowercased() == "pst" })?.value,
           let state = decodePst(pst) {
            return state
        }
        return nil
    }

    public static func isLoopbackURL(_ rawURL: String) -> Bool {
        guard let host = URLComponents(string: rawURL.trimmingCharacters(in: .whitespacesAndNewlines))?.host?.lowercased() else {
            return false
        }
        return isLoopback(host)
    }

    /// Whether the URL is a loopback proxy that carries a `pst` state (i.e. CatPaw's own cloud proxy).
    public static func isCatPawProxyURL(_ rawURL: String) -> Bool {
        guard isLoopbackURL(rawURL) else { return false }
        return proxyState(from: rawURL) != nil
    }

    /// Picks the most reliable file extension for the external player handoff.
    public static func suggestedExtension(url: String, filenameHint: String?, format: String?) -> String? {
        if let formatExtension = extensionFromFormat(format) { return formatExtension }
        if let state = proxyState(from: url), let upstreamExtension = extensionFromURL(state.url) {
            return upstreamExtension
        }
        if let directExtension = extensionFromURL(url) { return directExtension }
        if let hint = filenameHint, let hintExtension = extensionFromFilename(hint) { return hintExtension }
        return nil
    }

    /// Human-readable format label for UI rows (ISO / MKV / MP4 / HLS ...).
    public static func formatLabel(url: String, filenameHint: String?, format: String?) -> String? {
        guard let ext = suggestedExtension(url: url, filenameHint: filenameHint, format: format) else { return nil }
        switch ext {
        case "m3u8": return "HLS"
        default: return ext.uppercased()
        }
    }

    /// Makes a filename safe for a URL path segment and appends the known extension when missing.
    public static func sanitizedFilename(base: String, extension ext: String?) -> String {
        var name = base.trimmingCharacters(in: .whitespacesAndNewlines)
        let forbidden = CharacterSet(charactersIn: "/\\:*?\"<>|\r\n\t#%")
        name = name.components(separatedBy: forbidden).joined(separator: " ")
        name = name.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        name = name.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        if name.count > 110 { name = String(name.prefix(110)).trimmingCharacters(in: .whitespaces) }
        if name.isEmpty { name = "video" }
        if let ext, !ext.isEmpty {
            let lower = name.lowercased()
            if !lower.hasSuffix("." + ext.lowercased()) {
                name += "." + ext
            }
        }
        return name
    }

    // MARK: - Internals

    private static func decodePst(_ value: String) -> PlaybackProxyState? {
        var text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if let decoded = text.removingPercentEncoding, decoded != text { text = decoded }
        var base64 = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while base64.count % 4 != 0 { base64 += "=" }
        guard let data = Data(base64Encoded: base64, options: [.ignoreUnknownCharacters]),
              let json = try? JSONValue.parse(data),
              let object = json.object,
              let raw = object["url"]?.text else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let candidate = URL(string: trimmed),
              let scheme = candidate.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = candidate.host, !host.isEmpty,
              !isLoopback(host.lowercased()) else { return nil }
        var headers: [String: String] = [:]
        if let headerObject = object["headers"]?.object {
            for (key, value) in headerObject {
                if let text = value.text, !text.isEmpty { headers[key] = text }
            }
        }
        return PlaybackProxyState(
            url: candidate.absoluteString,
            headers: headers,
            threads: object["threads"]?.int,
            chunkKB: object["chunkKB"]?.int
        )
    }

    private static func extensionFromFormat(_ format: String?) -> String? {
        guard let raw = format?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !raw.isEmpty else {
            return nil
        }
        let bare = raw.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        if knownExtensions.contains(bare) { return bare }
        if raw.contains("iso") { return "iso" }
        if raw.contains("mpegurl") || raw.contains("m3u8") { return "m3u8" }
        if raw.contains("matroska") { return "mkv" }
        if raw.contains("webm") { return "webm" }
        if raw.contains("quicktime") { return "mov" }
        if raw.contains("mp4") { return "mp4" }
        if raw.contains("x-flv") || raw.contains("flash") { return "flv" }
        if raw.contains("mp2t") { return "ts" }
        if raw.contains("msvideo") || raw.contains("x-avi") { return "avi" }
        return nil
    }

    private static func extensionFromURL(_ rawURL: String) -> String? {
        guard let url = URL(string: rawURL.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        let ext = url.pathExtension.lowercased()
        return knownExtensions.contains(ext) ? ext : nil
    }

    private static func extensionFromFilename(_ filename: String) -> String? {
        let cleaned = filename.components(separatedBy: CharacterSet(charactersIn: "?#")).first ?? filename
        let ext = (cleaned as NSString).pathExtension.lowercased()
        return knownExtensions.contains(ext) ? ext : nil
    }

    private static func isLoopback(_ host: String) -> Bool {
        let normalized = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]")).lowercased()
        return normalized == "127.0.0.1" || normalized == "localhost" || normalized == "::1" ||
            normalized == "0.0.0.0" || normalized.hasPrefix("127.")
    }
}
