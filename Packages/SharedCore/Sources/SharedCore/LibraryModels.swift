import Foundation

public struct MediaLibrary: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var kind: SourceKind
    public var displayName: String
    public var emoji: String
    public var inputURL: String?
    public var manualName: String?
    public var manualEmoji: String?
    public var preferLibraryMetadata: Bool
    public var endpoint: OpenServiceEndpoint?
    public var metadata: LibraryMetadata?
    public var script: ScriptApproval?
    public var config: OpenConfig?
    public var activeSiteKey: String?
    public var createdAt: Date
    public var updatedAt: Date
    public var lastConnectedAt: Date?

    public init(
        id: UUID = UUID(),
        kind: SourceKind,
        displayName: String,
        emoji: String,
        inputURL: String? = nil,
        manualName: String? = nil,
        manualEmoji: String? = nil,
        preferLibraryMetadata: Bool = true,
        endpoint: OpenServiceEndpoint? = nil,
        metadata: LibraryMetadata? = nil,
        script: ScriptApproval? = nil,
        config: OpenConfig? = nil,
        activeSiteKey: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        lastConnectedAt: Date? = nil
    ) {
        self.id = id
        self.kind = kind
        self.displayName = displayName
        self.emoji = emoji
        self.inputURL = inputURL
        self.manualName = manualName
        self.manualEmoji = manualEmoji
        self.preferLibraryMetadata = preferLibraryMetadata
        self.endpoint = endpoint
        self.metadata = metadata
        self.script = script
        self.config = config
        self.activeSiteKey = activeSiteKey
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.lastConnectedAt = lastConnectedAt
    }

    public var isLocalImport: Bool {
        guard let origin = script?.origin else { return false }
        return origin == .localArchive || origin == .localScript
    }

    public var hostLabel: String {
        if let host = endpoint?.host, !host.isEmpty { return host }
        if let inputURL, let host = URL(string: inputURL)?.host, !host.isEmpty { return host }
        if let source = script?.sourceURL, let host = URL(string: source)?.host, !host.isEmpty { return host }
        return isLocalImport ? "本地导入" : "未知来源"
    }

    public var kindLabel: String {
        switch kind {
        case .openService: return "Open 服务"
        case .catPaw: return "CatPaw 订阅"
        }
    }

    /// Sites from the last known config, used before a connection is re-established.
    public var cachedSites: [OpenSite] {
        config?.videoSites ?? []
    }
}

public final class LibraryRepository {
    public let rootURL: URL
    private let fileManager = FileManager.default

    public init(rootURL: URL) {
        self.rootURL = rootURL
        try? fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
    }

    public static func defaultRootURL() -> URL {
        // Physical Apple TV denies arbitrary writes to Library/Application Support and Documents; only
        // Library/Caches (and tmp) are sandbox-approved for third-party app files. Keep the entire
        // repository, Node profiles and shared credentials under Caches on tvOS.
#if os(tvOS)
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
#else
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
#endif
        return base.appendingPathComponent("TurboHub", isDirectory: true)
    }

    private var librariesURL: URL { rootURL.appendingPathComponent("libraries.json") }
    private var historyURL: URL { rootURL.appendingPathComponent("history.json") }
    private var favoritesURL: URL { rootURL.appendingPathComponent("favorites.json") }
    private var diagnosticsURL: URL { rootURL.appendingPathComponent("diagnostics.json") }
    private var collectionsURL: URL { rootURL.appendingPathComponent("collections.json") }

    private func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    private func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    // MARK: - Libraries

    public func loadLibraries() -> [MediaLibrary] {
        guard let data = try? Data(contentsOf: librariesURL) else { return [] }
        return (try? decoder().decode([MediaLibrary].self, from: data)) ?? []
    }

    public func saveLibraries(_ libraries: [MediaLibrary]) throws {
        try fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
        let data = try encoder().encode(libraries)
        try data.write(to: librariesURL, options: .atomic)
    }

    // MARK: - History & diagnostics

    public func loadHistory() -> [PlaybackHistoryEntry] {
        guard let data = try? Data(contentsOf: historyURL) else { return [] }
        return (try? decoder().decode([PlaybackHistoryEntry].self, from: data)) ?? []
    }

    public func saveHistory(_ entries: [PlaybackHistoryEntry]) throws {
        try fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
        let data = try encoder().encode(entries)
        try data.write(to: historyURL, options: .atomic)
    }

    // MARK: Favorites

    public func loadFavorites() -> [MediaFavorite] {
        guard let data = try? Data(contentsOf: favoritesURL) else { return [] }
        return (try? decoder().decode([MediaFavorite].self, from: data)) ?? []
    }

    public func saveFavorites(_ entries: [MediaFavorite]) throws {
        try fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
        let data = try encoder().encode(entries)
        try data.write(to: favoritesURL, options: .atomic)
    }

    public func loadDiagnostics() -> [DiagnosticEvent] {
        guard let data = try? Data(contentsOf: diagnosticsURL) else { return [] }
        return (try? decoder().decode([DiagnosticEvent].self, from: data)) ?? []
    }

    public func saveDiagnostics(_ events: [DiagnosticEvent]) throws {
        try fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
        let data = try encoder().encode(events)
        try data.write(to: diagnosticsURL, options: .atomic)
    }

    // MARK: - Custom collections

    public func loadCollections() -> [MediaCollection] {
        guard let data = try? Data(contentsOf: collectionsURL) else { return [] }
        return (try? decoder().decode([MediaCollection].self, from: data)) ?? []
    }

    public func saveCollections(_ collections: [MediaCollection]) throws {
        try fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
        let data = try encoder().encode(collections)
        try data.write(to: collectionsURL, options: .atomic)
    }

    // MARK: - Bundles

    public func bundleDirectory(for id: UUID) -> URL {
        rootURL.appendingPathComponent("Libraries", isDirectory: true)
            .appendingPathComponent(id.uuidString, isDirectory: true)
            .appendingPathComponent("bundle", isDirectory: true)
    }

    public func nodeProfileDirectory(for id: UUID) -> URL {
        rootURL.appendingPathComponent("Libraries", isDirectory: true)
            .appendingPathComponent(id.uuidString, isDirectory: true)
            .appendingPathComponent("profile", isDirectory: true)
    }

    public func scriptURL(for id: UUID) -> URL {
        bundleDirectory(for: id).appendingPathComponent("index.js")
    }

    public func configURL(for id: UUID) -> URL {
        bundleDirectory(for: id).appendingPathComponent("index.config.js")
    }

    @discardableResult
    public func saveBundle(for id: UUID, scriptData: Data, configData: Data?) throws -> (scriptURL: URL, configURL: URL?) {
        let directory = bundleDirectory(for: id)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let script = directory.appendingPathComponent("index.js")
        try scriptData.write(to: script, options: .atomic)
        let packageJSON = directory.appendingPathComponent("package.json")
        if !fileManager.fileExists(atPath: packageJSON.path) {
            try Data("{}\n".utf8).write(to: packageJSON, options: .atomic)
        }
        let config = directory.appendingPathComponent("index.config.js")
        if let configData {
            try configData.write(to: config, options: .atomic)
            return (script, config)
        } else {
            try? fileManager.removeItem(at: config)
            return (script, nil)
        }
    }

    public func loadBundle(for id: UUID) -> (scriptData: Data, configData: Data?)? {
        guard let scriptData = try? Data(contentsOf: scriptURL(for: id)) else { return nil }
        let configData = try? Data(contentsOf: configURL(for: id))
        return (scriptData, configData)
    }

    public func removeBundle(for id: UUID) {
        try? fileManager.removeItem(at: bundleDirectory(for: id))
        try? fileManager.removeItem(at: nodeProfileDirectory(for: id))
    }

    public func removeLibraryFiles(for id: UUID) {
        let directory = rootURL.appendingPathComponent("Libraries", isDirectory: true).appendingPathComponent(id.uuidString, isDirectory: true)
        try? fileManager.removeItem(at: directory)
    }
}
