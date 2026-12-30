import Foundation

public enum SourceInputMode: String, Codable, CaseIterable, Sendable {
    case automatic
    case openService
    case catPaw
}

public enum SourceKind: String, Codable, Sendable {
    case openService
    case catPaw
}

public enum CatPawPlan: Equatable, Sendable {
    /// Input was `.../index.js.md5` or a directory. `checksumURL` is required.
    case checksumEntry(scriptURL: URL, checksumURL: URL, configURL: URL)
    /// Input was `.../index.js`. A sibling `.md5` is checked when it exists, but its absence is not fatal.
    case scriptEntry(scriptURL: URL, checksumURL: URL?, configURL: URL)
    /// Input was a `dist.zip` (or another zip) containing `index.js` and optionally `index.config.js`.
    case archiveEntry(archiveURL: URL)

    public var scriptURL: URL? {
        switch self {
        case .checksumEntry(let scriptURL, _, _), .scriptEntry(let scriptURL, _, _):
            return scriptURL
        case .archiveEntry:
            return nil
        }
    }

    public var checksumURL: URL? {
        switch self {
        case .checksumEntry(_, let checksumURL, _):
            return checksumURL
        case .scriptEntry(_, let checksumURL, _):
            return checksumURL
        case .archiveEntry:
            return nil
        }
    }

    public var configURL: URL? {
        switch self {
        case .checksumEntry(_, _, let configURL), .scriptEntry(_, _, let configURL):
            return configURL
        case .archiveEntry:
            return nil
        }
    }

    public var requiresChecksum: Bool {
        if case .checksumEntry = self { return true }
        return false
    }
}

public enum SourceDetection: Equatable, Sendable {
    case openService(configURL: URL, baseURL: URL)
    case catPaw(CatPawPlan)

    public var kind: SourceKind {
        switch self {
        case .openService: return .openService
        case .catPaw: return .catPaw
        }
    }
}

public enum SourceDetectorError: Error, LocalizedError, Equatable {
    case invalidURL

    public var errorDescription: String? {
        switch self {
        case .invalidURL: return "请输入有效的 http 或 https 地址"
        }
    }
}

public enum SourceDetector {

    /// Pulls the first URL out of pasted text and adds a sensible scheme when it is missing.
    public static func normalizeInput(_ raw: String) throws -> URL {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw SourceDetectorError.invalidURL }

        if let range = text.range(of: #"https?://[^\s<>"']+"#, options: [.regularExpression, .caseInsensitive]) {
            text = String(text[range])
        } else if let urlRange = text.range(of: #"[A-Za-z0-9][A-Za-z0-9._~:/?#\[\]@!$&'()*+,;=%-]+\.[A-Za-z0-9-]+(?:[/:?#][^\s<>"']*)?"#, options: [.regularExpression]) {
            text = String(text[urlRange])
        } else {
            text = text.components(separatedBy: .whitespacesAndNewlines).first ?? text
        }

        text = text.trimmingCharacters(in: CharacterSet(charactersIn: "\"'<>“”‘’，。；、）)]】"))
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: ".,;!?"))

        if !text.lowercased().hasPrefix("http://") && !text.lowercased().hasPrefix("https://") {
            let lower = text.lowercased()
            let looksLocal = lower.hasPrefix("localhost") || lower.hasPrefix("127.0.0.1") ||
                lower.hasPrefix("0.0.0.0") || lower.hasPrefix("[::1]") ||
                lower.range(of: #"^(?:\d{1,3}\.){3}\d{1,3}(?::\d+)?(?:/|$)"#, options: .regularExpression) != nil ||
                lower.hasPrefix("192.168.") || lower.hasPrefix("10.") || lower.hasPrefix("172.") ||
                lower.contains(".local")
            text = (looksLocal ? "http://" : "https://") + text
        }

        guard var components = URLComponents(string: text),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty else {
            throw SourceDetectorError.invalidURL
        }
        components.scheme = scheme
        guard let url = components.url else { throw SourceDetectorError.invalidURL }
        return url
    }

    /// Local, offline classification. It never fetches or executes anything.
    public static func detect(inputURL: URL, mode: SourceInputMode = .automatic) throws -> SourceDetection {
        guard let scheme = inputURL.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = inputURL.host, !host.isEmpty else {
            throw SourceDetectorError.invalidURL
        }

        switch mode {
        case .openService:
            return openServiceDetection(for: inputURL)
        case .catPaw:
            return .catPaw(catPawPlan(for: inputURL, forced: true))
        case .automatic:
            let lowerPath = inputURL.path.lowercased()
            if lowerPath.hasSuffix(".md5") || lowerPath.hasSuffix(".js") || lowerPath.hasSuffix(".zip") {
                return .catPaw(catPawPlan(for: inputURL, forced: false))
            }
            return openServiceDetection(for: inputURL)
        }
    }

    // MARK: - Open service

    private static func openServiceDetection(for url: URL) -> SourceDetection {
        let lowerPath = url.path.lowercased()
        let isConfigPath = lowerPath.hasSuffix("/config") || lowerPath.hasSuffix("/config.json") ||
            lowerPath == "/config" || lowerPath == "/config.json"
        if isConfigPath {
            let base = url.deletingLastPathComponent()
            return .openService(configURL: url, baseURL: base)
        }
        let base = url
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let path = url.path
        if path.isEmpty || path == "/" {
            components?.path = "/config"
        } else {
            components?.path = path.hasSuffix("/") ? path + "config" : path + "/config"
        }
        let configURL = components?.url ?? url.appendingPathComponent("config")
        return .openService(configURL: configURL, baseURL: base)
    }

    // MARK: - CatPaw

    private static func catPawPlan(for url: URL, forced: Bool) -> CatPawPlan {
        let lowerPath = url.path.lowercased()
        let filename = url.lastPathComponent

        if lowerPath.hasSuffix(".md5") {
            let scriptURL = removingSuffix(".md5", from: url)
            let configURL = siblingConfigURL(forScript: scriptURL)
            return .checksumEntry(scriptURL: scriptURL, checksumURL: url, configURL: configURL)
        }

        if lowerPath.hasSuffix(".zip") {
            return .archiveEntry(archiveURL: url)
        }

        if lowerPath.hasSuffix(".js") {
            if filename.lowercased() == "index.config.js" {
                let scriptURL = replacingFilename("index.js", in: url)
                return .scriptEntry(scriptURL: scriptURL, checksumURL: appendingToPath(".md5", to: scriptURL), configURL: url)
            }
            let checksumURL = appendingToPath(".md5", to: url)
            let configURL = siblingConfigURL(forScript: url)
            return .scriptEntry(scriptURL: url, checksumURL: checksumURL, configURL: configURL)
        }

        // Directory-style address (and the manual CatPaw override for an otherwise ambiguous URL).
        let scriptURL = appendingFilename("index.js", toDirectory: url)
        let checksumURL = appendingToPath(".md5", to: scriptURL)
        let configURL = appendingFilename("index.config.js", toDirectory: url)
        _ = forced
        return .checksumEntry(scriptURL: scriptURL, checksumURL: checksumURL, configURL: configURL)
    }

    private static func removingSuffix(_ suffix: String, from url: URL) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        let path = components.path
        if path.lowercased().hasSuffix(suffix.lowercased()) {
            components.path = String(path.dropLast(suffix.count))
        }
        return components.url ?? url
    }

    private static func appendingToPath(_ suffix: String, to url: URL) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        components.path += suffix
        return components.url ?? url
    }

    private static func replacingFilename(_ filename: String, in url: URL) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        var path = components.path
        if path.isEmpty { path = "/" }
        if !path.hasSuffix("/") {
            path = (path as NSString).deletingLastPathComponent
            if path.isEmpty { path = "/" }
        }
        if !path.hasSuffix("/") { path += "/" }
        components.path = path + filename
        return components.url ?? url
    }

    private static func siblingConfigURL(forScript scriptURL: URL) -> URL {
        let filename = scriptURL.lastPathComponent.lowercased()
        let original = scriptURL.lastPathComponent
        guard var components = URLComponents(url: scriptURL, resolvingAgainstBaseURL: false) else { return scriptURL }
        let directory = (components.path as NSString).deletingLastPathComponent
        let configName: String
        if filename.hasSuffix(".js") {
            configName = String(original.dropLast(3)) + ".config.js"
        } else {
            configName = "index.config.js"
        }
        components.path = (directory == "/" ? "" : directory) + "/" + configName
        return components.url ?? scriptURL
    }

    private static func appendingFilename(_ filename: String, toDirectory url: URL) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        var path = components.path
        if path.isEmpty { path = "/" }
        if !path.hasSuffix("/") { path += "/" }
        components.path = path + filename
        return components.url ?? url
    }
}
