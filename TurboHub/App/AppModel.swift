import Foundation
import Observation
import SwiftUI

// MARK: - Navigation

struct MediaRoute: Hashable {
    var siteKey: String
    var item: MediaItem
}

enum AppRoute: Hashable {
    case search
    case posterWall
    case settings
    case libraries
    case externalPlayers
    case diagnostics
    case about
    case history
    case cloudAccounts
    case cloudSync
    case metadata
    case homeLayout
    case collections
    case collectionDetail(UUID)
    case detail(MediaRoute)
    case webCenter(URL)
}

struct BannerMessage: Identifiable, Equatable {
    enum Kind: Equatable {
        case info
        case success
        case error
    }

    let id = UUID()
    let kind: Kind
    let text: String
}

enum PlayerLaunchOutcome {
    case success
    case failure(String)
}

struct PlayerHandoffItem {
    var episode: Episode
    var mediaURL: String
    var sourceURL: String
    var filename: String
    var optionName: String?
    var startPosition: Double?
    var subtitleURL: String? = nil
}

private struct PendingPlaybackEntry {
    let handoffURL: String
    let entry: PlaybackHistoryEntry
}

struct CloudLoginTask: Identifiable {
    let id = UUID()
    let provider: String
    let taskId: String
    let message: String
    let qrImageDataURL: String?
    let qrURL: String?
}

struct CloudLoginPollResult {
    let terminal: Bool
    let status: String
    let message: String

    var succeeded: Bool { terminal && status.lowercased() == "success" }
}

@MainActor
@Observable
final class AppModel {
    let repository: LibraryRepository
    let tvMetadata: TVMetadataHub
    let cloudSync: CloudSyncModel
    let aggregateSearch: AggregateSearchModel

    var libraries: [MediaLibrary]
    var activeLibraryID: UUID?
    var history: [PlaybackHistoryEntry]
    var favorites: [MediaFavorite]
    var collections: [MediaCollection]
    var diagnostics: [DiagnosticEvent]

    var session: ActiveSession?
    var path: [AppRoute] = []
    var banner: BannerMessage?
    var homeLayout: [HomeSectionPreference]

    var isActivating = false
    var activationError: SourceFailure?
    var didBootstrap = false
    var launchPosterURL: String?

    var pinnedCloudLibraryID: UUID?

    @ObservationIgnored private var pendingPlayback: [String: [PendingPlaybackEntry]] = [:]
    @ObservationIgnored private var pendingPlaybackOrder: [String] = []

    private static let activeLibraryKey = "TurboHub.activeLibraryID"
    private static let pinnedCloudLibraryKey = "TurboHub.pinnedCloudLibraryID"
    private static let lastLaunchPosterKey = "TurboHub.lastLaunchPosterURL"

    init(repository: LibraryRepository = LibraryRepository(rootURL: LibraryRepository.defaultRootURL())) {
        self.repository = repository
        self.tvMetadata = TVMetadataHub(rootURL: repository.rootURL)
        self.cloudSync = CloudSyncModel(rootURL: repository.rootURL)
        self.aggregateSearch = AggregateSearchModel(rootURL: repository.rootURL)
        self.libraries = repository.loadLibraries()
        self.history = repository.loadHistory()
        self.favorites = repository.loadFavorites()
        self.collections = repository.loadCollections()
        self.diagnostics = repository.loadDiagnostics()
        self.homeLayout = HomeLayoutStore.load()
        let saved = UserDefaults.standard.string(forKey: Self.activeLibraryKey).flatMap(UUID.init(uuidString:))
        if let saved, libraries.contains(where: { $0.id == saved }) {
            activeLibraryID = saved
        } else if let first = libraries.first {
            activeLibraryID = first.id
            persistActiveLibrary(first.id)
        }
        if let pinned = UserDefaults.standard.string(forKey: Self.pinnedCloudLibraryKey).flatMap(UUID.init(uuidString:)),
           libraries.contains(where: { $0.id == pinned && $0.kind == .catPaw }) {
            pinnedCloudLibraryID = pinned
        }
        prepareLaunchPoster()
    }

    // MARK: - Launch poster

    /// Picks one saved library poster for the launch screen. The choice stays fixed for this app launch and
    /// differs from the previous launch whenever more than one poster is available.
    func prepareLaunchPoster() {
        guard launchPosterURL == nil else { return }
        let candidates = launchPosterCandidates()
        guard !candidates.isEmpty else { return }
        let defaults = UserDefaults.standard
        let last = defaults.string(forKey: Self.lastLaunchPosterKey)
        var pool = candidates
        if pool.count > 1, let last {
            let others = pool.filter { $0 != last }
            if !others.isEmpty { pool = others }
        }
        guard let picked = pool.randomElement() else { return }
        launchPosterURL = picked
        defaults.set(picked, forKey: Self.lastLaunchPosterKey)
    }

    private func launchPosterCandidates() -> [String] {
        let origin = session?.posterOrigin ?? activeLibrary?.endpoint?.baseURL
        var seen = Set<String>()
        var posters: [String] = []
        #if os(tvOS)
        var backdrops: [String] = []
        #endif
        func add(_ raw: String?, to list: inout [String]) {
            guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return }
            guard let url = ImageURL.resolve(raw, origin: origin) else { return }
            if seen.insert(url.absoluteString).inserted {
                list.append(raw)
            }
        }
        func addArtwork(siteKey: String, itemID: String, poster: String?) {
            #if os(tvOS)
            // Apple TV splash prefers a widescreen TMDB backdrop; portrait posters are only a fallback.
            if let custom = tvMetadata.override(siteKey: siteKey, itemID: itemID)?.backdropURL {
                add(custom, to: &backdrops)
            } else if let cached = tvMetadata.cached(siteKey: siteKey, itemID: itemID)?.backdropURL {
                add(cached, to: &backdrops)
            }
            #endif
            add(poster, to: &posters)
        }
        let entries = tvMetadata.wallEntries.values.sorted { $0.lastSeenAt > $1.lastSeenAt }
        for entry in entries {
            addArtwork(siteKey: entry.siteKey, itemID: entry.item.id, poster: tvMetadata.posterURL(for: entry.item, siteKey: entry.siteKey))
        }
        for favorite in favorites {
            addArtwork(siteKey: favorite.siteKey, itemID: favorite.itemID, poster: favorite.posterURL)
        }
        for entry in history {
            addArtwork(siteKey: entry.siteKey, itemID: entry.itemID, poster: entry.posterURL)
        }
        for collection in collections {
            for entry in collection.items {
                addArtwork(siteKey: entry.siteKey, itemID: entry.itemID, poster: entry.posterURL)
            }
        }
        if let session {
            let siteKey = session.selectedSite?.key ?? ""
            for item in session.items {
                addArtwork(siteKey: siteKey, itemID: item.id, poster: item.poster)
            }
        }
        if posters.isEmpty {
            for cached in tvMetadata.cache.values {
                add(cached.posterURL, to: &posters)
            }
        }
        #if os(tvOS)
        if !backdrops.isEmpty { return backdrops }
        #endif
        return posters
    }

    func setPinnedCloudLibrary(_ id: UUID?) {
        if let id, libraries.contains(where: { $0.id == id && $0.kind == .catPaw }) {
            pinnedCloudLibraryID = id
            UserDefaults.standard.set(id.uuidString, forKey: Self.pinnedCloudLibraryKey)
        } else {
            pinnedCloudLibraryID = nil
            UserDefaults.standard.removeObject(forKey: Self.pinnedCloudLibraryKey)
        }
    }

    // MARK: - Home layout

    var visibleHomeSectionCount: Int {
        homeLayout.filter(\.visible).count
    }

    var isHomeLayoutDefault: Bool {
        homeLayout == HomeLayoutStore.defaultPreferences
    }

    func setHomeLayout(_ preferences: [HomeSectionPreference]) {
        let normalized = HomeLayoutStore.normalized(preferences)
        homeLayout = normalized
        HomeLayoutStore.save(normalized)
    }

    func moveHomeSection(from source: Int, to target: Int) {
        guard homeLayout.indices.contains(source), homeLayout.indices.contains(target), source != target else { return }
        var updated = homeLayout
        let item = updated.remove(at: source)
        updated.insert(item, at: target)
        setHomeLayout(updated)
    }

    func setHomeSectionVisible(_ section: HomeSectionKind, visible: Bool) {
        guard let index = homeLayout.firstIndex(where: { $0.section == section }) else { return }
        var updated = homeLayout
        updated[index].visible = visible
        setHomeLayout(updated)
    }

    func resetHomeLayout() {
        setHomeLayout(HomeLayoutStore.defaultPreferences)
    }

    // MARK: - Basic state

    var activeLibrary: MediaLibrary? {
        guard let activeLibraryID else { return nil }
        return libraries.first { $0.id == activeLibraryID }
    }

    var hasLibraries: Bool { !libraries.isEmpty }

    var historyForActiveLibrary: [PlaybackHistoryEntry] {
        guard let activeLibraryID else { return history }
        return history.filter { $0.libraryID == activeLibraryID }
    }

    private func historyDate(_ entry: PlaybackHistoryEntry) -> Date {
        max(entry.playedAt, entry.progressUpdatedAt ?? .distantPast)
    }

    /// Full 正在追剧 list, newest watch first (callback progress and completion come only from real callbacks).
    func sortedHistoryForActiveLibrary() -> [PlaybackHistoryEntry] {
        historyForActiveLibrary.sorted { historyDate($0) > historyDate($1) }
    }

    func latestHistoryEntry(siteKey: String, itemID: String, lineFlag: String? = nil, episodeID: String? = nil, libraryID: UUID? = nil) -> PlaybackHistoryEntry? {
        let targetLibrary = libraryID ?? activeLibraryID
        return history.filter { entry in
            if let targetLibrary, entry.libraryID != targetLibrary { return false }
            guard entry.siteKey == siteKey, entry.itemID == itemID else { return false }
            if let lineFlag, entry.lineFlag != lineFlag { return false }
            if let episodeID, entry.episodeID != episodeID { return false }
            return true
        }.max { historyDate($0) < historyDate($1) }
    }

    func latestHistoryEntry(for favorite: MediaFavorite) -> PlaybackHistoryEntry? {
        latestHistoryEntry(
            siteKey: favorite.siteKey,
            itemID: favorite.itemID,
            lineFlag: favorite.scope == .title ? nil : favorite.lineFlag,
            episodeID: favorite.scope == .episode ? favorite.episodeID : nil,
            libraryID: favorite.libraryID
        )
    }

    var favoritesForActiveLibrary: [MediaFavorite] {
        guard let activeLibraryID else { return favorites }
        return favorites.filter { $0.libraryID == activeLibraryID }
    }

    func sortedFavoritesForActiveLibrary() -> [MediaFavorite] {
        favoritesForActiveLibrary.sorted { lhs, rhs in
            let left = latestHistoryEntry(for: lhs).map(historyDate) ?? lhs.createdAt
            let right = latestHistoryEntry(for: rhs).map(historyDate) ?? rhs.createdAt
            return left > right
        }
    }

    func favoriteMatch(siteKey: String, itemID: String, scope: FavoriteScope, lineFlag: String?, episodeID: String?) -> MediaFavorite? {
        let libraryID = session?.libraryID ?? activeLibraryID
        return favorites.first { favorite in
            guard favorite.siteKey == siteKey, favorite.itemID == itemID, favorite.scope == scope else { return false }
            if let libraryID, favorite.libraryID != libraryID { return false }
            if scope == .title { return true }
            guard favorite.lineFlag == lineFlag else { return false }
            if scope == .line { return true }
            return favorite.episodeID == episodeID
        }
    }

    func isFavorited(siteKey: String, itemID: String, scope: FavoriteScope, lineFlag: String? = nil, episodeID: String? = nil) -> Bool {
        favoriteMatch(siteKey: siteKey, itemID: itemID, scope: scope, lineFlag: lineFlag, episodeID: episodeID) != nil
    }

    /// Toggles a favorite for a whole title, one line, or one episode. Returns true when it was added.
    @discardableResult
    func toggleFavorite(item: MediaItem, siteKey: String, siteName: String, scope: FavoriteScope, line: PlayLine?, episode: Episode?) -> Bool {
        let libraryID = session?.libraryID ?? activeLibraryID
        guard let libraryID, let library = libraries.first(where: { $0.id == libraryID }) else { return false }
        let lineFlag = scope == .title ? nil : line?.flag
        let lineName = scope == .title ? nil : line?.name
        let episodeID = scope == .episode ? episode?.episodeID : nil
        let episodeName = scope == .episode ? episode?.name : nil
        if let existing = favoriteMatch(siteKey: siteKey, itemID: item.id, scope: scope, lineFlag: lineFlag, episodeID: episodeID) {
            favorites.removeAll { $0.id == existing.id }
            try? repository.saveFavorites(favorites)
            log(.info, stage: "收藏", message: "已取消收藏 \(item.title)", detail: existing.scopeLabel)
            return false
        }
        let favorite = MediaFavorite(
            libraryID: libraryID,
            libraryName: library.displayName,
            siteKey: siteKey,
            siteName: siteName,
            itemID: item.id,
            itemTitle: item.title,
            posterURL: item.poster,
            remarks: item.remarks,
            scope: scope,
            lineFlag: lineFlag,
            lineName: lineName,
            episodeID: episodeID,
            episodeName: episodeName
        )
        favorites.insert(favorite, at: 0)
        try? repository.saveFavorites(favorites)
        log(.info, stage: "收藏", message: "已收藏 \(item.title)", detail: favorite.scopeLabel)
        return true
    }

    func removeFavorite(id: UUID) {
        favorites.removeAll { $0.id == id }
        try? repository.saveFavorites(favorites)
    }

    // MARK: - Custom collections

    func collection(id: UUID) -> MediaCollection? {
        collections.first { $0.id == id }
    }

    @discardableResult
    func createCollection(name: String, icon: String, summary: String?) -> MediaCollection? {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return nil }
        let cleanIcon = icon.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSummary = summary?.trimmingCharacters(in: .whitespacesAndNewlines)
        let collection = MediaCollection(
            name: trimmedName,
            icon: cleanIcon.isEmpty ? "🎬" : String(cleanIcon.prefix(8)),
            summary: (cleanSummary?.isEmpty ?? true) ? nil : cleanSummary
        )
        collections.insert(collection, at: 0)
        persistCollections()
        return collection
    }

    @discardableResult
    func updateCollection(id: UUID, name: String, icon: String, summary: String?) -> Bool {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, let index = collections.firstIndex(where: { $0.id == id }) else { return false }
        let cleanIcon = icon.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSummary = summary?.trimmingCharacters(in: .whitespacesAndNewlines)
        collections[index].name = trimmedName
        collections[index].icon = cleanIcon.isEmpty ? "🎬" : String(cleanIcon.prefix(8))
        collections[index].summary = (cleanSummary?.isEmpty ?? true) ? nil : cleanSummary
        collections[index].updatedAt = Date()
        persistCollections()
        return true
    }

    func deleteCollection(id: UUID) {
        collections.removeAll { $0.id == id }
        persistCollections()
    }

    func makeCollectionItem(
        item: MediaItem,
        libraryID: UUID,
        libraryName: String,
        siteKey: String,
        siteName: String,
        posterURL: String?,
        posterOrigin: String?
    ) -> MediaCollectionItem {
        MediaCollectionItem(
            libraryID: libraryID,
            libraryName: libraryName,
            siteKey: siteKey,
            siteName: siteName,
            itemID: item.id,
            itemTitle: item.title,
            posterURL: posterURL ?? item.poster,
            posterOrigin: posterOrigin,
            remarks: item.remarks,
            year: item.year
        )
    }

    func isInCollection(collectionID: UUID, libraryID: UUID, siteKey: String, itemID: String) -> Bool {
        guard let collection = collection(id: collectionID) else { return false }
        return collection.items.contains {
            $0.libraryID == libraryID && $0.siteKey == siteKey && $0.itemID == itemID
        }
    }

    /// Adds the entry to the collection, or removes it when the same item is already there. Returns true when added.
    @discardableResult
    func toggleCollectionItem(collectionID: UUID, entry: MediaCollectionItem) -> Bool {
        guard let index = collections.firstIndex(where: { $0.id == collectionID }) else { return false }
        if let existing = collections[index].items.firstIndex(where: {
            $0.libraryID == entry.libraryID && $0.siteKey == entry.siteKey && $0.itemID == entry.itemID
        }) {
            collections[index].items.remove(at: existing)
            collections[index].updatedAt = Date()
            persistCollections()
            return false
        }
        collections[index].items.insert(entry, at: 0)
        collections[index].updatedAt = Date()
        persistCollections()
        return true
    }

    func removeCollectionItem(collectionID: UUID, entryID: UUID) {
        guard let index = collections.firstIndex(where: { $0.id == collectionID }) else { return }
        collections[index].items.removeAll { $0.id == entryID }
        collections[index].updatedAt = Date()
        persistCollections()
    }

    private func persistCollections() {
        try? repository.saveCollections(collections)
    }

    func removeHistoryEntry(id: UUID) {
        history.removeAll { $0.id == id }
        try? repository.saveHistory(history)
    }

    func openFavorite(_ favorite: MediaFavorite) async {
        if activeLibraryID != favorite.libraryID || session?.libraryID != favorite.libraryID {
            await activateLibrary(id: favorite.libraryID)
        }
        guard let session else { return }
        if let site = session.sites.first(where: { $0.key == favorite.siteKey }) {
            if session.selectedSiteID != site.id {
                await chooseSite(site)
            }
            let item = MediaItem(id: favorite.itemID, title: favorite.itemTitle, poster: favorite.posterURL, remarks: favorite.remarks)
            let route = MediaRoute(siteKey: site.key, item: item)
            if !path.contains(.detail(route)) {
                path.append(.detail(route))
            }
        } else {
            showBanner("这个条目所属的站点已不在当前配置里", kind: .error)
        }
    }

    /// Latest entry per title for the "正在追剧" row.
    var uniqueRecentHistory: [PlaybackHistoryEntry] {
        var seen: Set<String> = []
        var result: [PlaybackHistoryEntry] = []
        for entry in historyForActiveLibrary {
            let key = entry.siteKey + "|" + entry.itemID
            if seen.contains(key) { continue }
            seen.insert(key)
            result.append(entry)
            if result.count >= 12 { break }
        }
        return result
    }

    func log(_ level: DiagnosticLevel, stage: String, message: String, detail: String? = nil, durationMs: Int? = nil) {
        let event = DiagnosticEvent(level: level, stage: stage, message: message, detail: detail, durationMs: durationMs)
        diagnostics.insert(event, at: 0)
        if diagnostics.count > 250 {
            diagnostics.removeLast(diagnostics.count - 250)
        }
        try? repository.saveDiagnostics(diagnostics)
    }

    func showBanner(_ text: String, kind: BannerMessage.Kind = .info) {
        let message = BannerMessage(kind: kind, text: text)
        banner = message
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_200_000_000)
            if self?.banner?.id == message.id {
                self?.banner = nil
            }
        }
    }

    private func persistActiveLibrary(_ id: UUID?) {
        if let id {
            UserDefaults.standard.set(id.uuidString, forKey: Self.activeLibraryKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.activeLibraryKey)
        }
    }

    private func trimmed(_ value: String?) -> String? {
        guard let value else { return nil }
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    private func normalizedEmoji(_ value: String?) -> String? {
        guard let trimmed = trimmed(value) else { return nil }
        return String(trimmed.prefix(8))
    }

    private func formattedBytes(_ count: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(count), countStyle: .file)
    }

    // MARK: - Lifecycle

    func bootstrap() async {
        guard !didBootstrap else { return }
        didBootstrap = true
        guard session == nil else { return }
        SharedCredentialStore.migrateIfNeeded(rootURL: repository.rootURL, libraries: libraries)
        if let id = activeLibraryID {
            await activateLibrary(id: id)
        }
    }

    /// Re-reads everything after a cloud restore (libraries, history, TMDB posters and settings).
    func reloadAfterCloudSync() async {
        libraries = repository.loadLibraries()
        history = repository.loadHistory()
        favorites = repository.loadFavorites()
        collections = repository.loadCollections()
        diagnostics = repository.loadDiagnostics()
        homeLayout = HomeLayoutStore.load()
        tvMetadata.reloadFromDisk()
        let saved = UserDefaults.standard.string(forKey: Self.activeLibraryKey).flatMap(UUID.init(uuidString:))
        if let saved, libraries.contains(where: { $0.id == saved }) {
            activeLibraryID = saved
        } else {
            activeLibraryID = libraries.first?.id
            persistActiveLibrary(activeLibraryID)
        }
        if let pinned = UserDefaults.standard.string(forKey: Self.pinnedCloudLibraryKey).flatMap(UUID.init(uuidString:)),
           libraries.contains(where: { $0.id == pinned && $0.kind == .catPaw }) {
            pinnedCloudLibraryID = pinned
        } else {
            pinnedCloudLibraryID = nil
        }
        session = nil
        activationError = nil
        isActivating = false
        if let id = activeLibraryID {
            await activateLibrary(id: id)
        }
        log(.success, stage: "云同步", message: "已从云端拉取并恢复本机数据", detail: "\(libraries.count) 个来源 · \(history.count) 条观看记录")
    }

    func refreshActiveLibrary() async {
        guard let id = activeLibraryID else { return }
        if let session, session.hasLoadedSite, activationError == nil {
            await session.refreshCurrent()
        } else {
            await activateLibrary(id: id)
        }
    }

    func activateLibrary(id: UUID, loadSite: Bool = true) async {
        guard let library = libraries.first(where: { $0.id == id }) else { return }
        if session?.library.kind == .catPaw {
            syncSharedCredentialsFromActiveProfile()
        }
        SharedCredentialStore.migrateIfNeeded(rootURL: repository.rootURL, libraries: libraries)
        activeLibraryID = id
        persistActiveLibrary(id)
        isActivating = true
        activationError = nil
        session = nil
        log(.info, stage: "连接", message: "正在连接 \(library.displayName)", detail: "\(library.kindLabel) · \(library.hostLabel)")

        do {
            let newSession = try await buildSession(for: library)
            if let index = libraries.firstIndex(where: { $0.id == id }) {
                libraries[index] = newSession.library
                try? repository.saveLibraries(libraries)
            }
            session = newSession
            isActivating = false
            let siteText = newSession.selectedSite?.name ?? "未选择站点"
            log(.success, stage: "连接", message: "\(newSession.library.displayName) 已连接", detail: "\(newSession.sites.count) 个站点 · \(siteText)")
            if loadSite {
                let target = newSession
                Task { @MainActor in
                    await target.loadSelectedSite()
                }
            }
        } catch {
            isActivating = false
            let failure = (error as? SourceFailure) ?? SourceFailure(kind: .runtime, title: "连接失败", message: error.readableMessage, retryable: true)
            activationError = failure
            log(.error, stage: "连接", message: "\(library.displayName) 连接失败", detail: [failure.localizedSummary, failure.detail].compactMap { $0 }.joined(separator: "\n"))
        }
    }

    private func buildSession(for library: MediaLibrary) async throws -> ActiveSession {
        switch library.kind {
        case .openService:
            guard let endpoint = library.endpoint,
                  let base = URL(string: endpoint.baseURL),
                  let configURL = URL(string: endpoint.configURL) else {
                throw SourceFailure(kind: .invalidInput, title: "媒体库缺少地址", message: "请重新添加这个 Open 服务，或填写正确的 /config 地址")
            }
            let transport = URLSessionTransport(baseURL: base, configURL: configURL)
            let client = OpenAPIClient(transport: transport)
            let config = try await client.fetchConfig()
            var updated = library
            updated.config = config
            updated.metadata = config.metadata ?? updated.metadata
            updated.lastConnectedAt = Date()
            updated.updatedAt = Date()
            let identity = LibraryNameResolver.resolve(
                manualName: updated.manualName,
                manualEmoji: updated.manualEmoji,
                preferMetadata: updated.preferLibraryMetadata,
                metadata: updated.metadata,
                fallbackName: updated.hostLabel
            )
            updated.displayName = identity.name
            updated.emoji = identity.emoji
            let site = ActiveSession.defaultSite(in: config, preferredKey: updated.activeSiteKey)
            updated.activeSiteKey = site?.key
            return ActiveSession(libraryID: updated.id, library: updated, client: client, config: config, runtimePort: nil, selectedSiteID: site?.id)

        case .catPaw:
            guard let bundle = repository.loadBundle(for: library.id) else {
                throw SourceFailure(kind: .script, title: "找不到本地脚本", message: "这个媒体库的 index.js 已不在本地，请重新校验脚本或删除后重新添加", retryable: false)
            }
            SharedCredentialStore.migrateIfNeeded(rootURL: repository.rootURL, libraries: libraries)
            SharedCredentialStore.applyShared(rootURL: repository.rootURL, libraryID: library.id)
            let scriptURL = repository.scriptURL(for: library.id)
            let configURL = repository.configURL(for: library.id)
            let hasConfig = bundle.configData != nil && FileManager.default.fileExists(atPath: configURL.path)
            let profile = repository.nodeProfileDirectory(for: library.id)
            let transport = LocalNodeTransport(
                scriptPath: scriptURL.path,
                configPath: hasConfig ? configURL.path : nil,
                profileDirectory: profile.path
            )
            let client = OpenAPIClient(transport: transport)
            let config = try await client.fetchConfig()
            let runtimePort = await NodeHostClient.shared.runningBundlePort()
            guard runtimePort > 0 else {
                throw SourceFailure(kind: .runtime, title: "本机脚本没有启动", message: "脚本已加载，但没有返回本地服务端口。请重试，或重新校验脚本。", retryable: true)
            }
            var updated = library
            updated.config = config
            updated.metadata = config.metadata ?? updated.metadata
            updated.lastConnectedAt = Date()
            updated.updatedAt = Date()
            if updated.metadata != nil {
                let identity = LibraryNameResolver.resolve(
                    manualName: updated.manualName,
                    manualEmoji: updated.manualEmoji,
                    preferMetadata: updated.preferLibraryMetadata,
                    metadata: updated.metadata,
                    fallbackName: updated.isLocalImport ? "本地猫源" : updated.hostLabel
                )
                updated.displayName = identity.name
                updated.emoji = identity.emoji
            }
            let site = ActiveSession.defaultSite(in: config, preferredKey: updated.activeSiteKey)
            updated.activeSiteKey = site?.key
            return ActiveSession(libraryID: updated.id, library: updated, client: client, config: config, runtimePort: runtimePort, selectedSiteID: site?.id)
        }
    }

    // MARK: - Site switching

    func chooseSite(_ site: OpenSite) async {
        guard let session else { return }
        session.resetForNewSite(site)
        if let index = libraries.firstIndex(where: { $0.id == session.libraryID }) {
            libraries[index].activeSiteKey = site.key
            libraries[index].updatedAt = Date()
            session.library = libraries[index]
            try? repository.saveLibraries(libraries)
        }
        log(.info, stage: "站点", message: "已切换到 \(site.name)", detail: site.api)
        await session.loadSelectedSite()
    }

    // MARK: - Inspectors (used by connect & source settings)

    func inspectCatPaw(rawInput: String) async -> CatPawInspection {
        log(.info, stage: "检测", message: "开始检测 CatPaw 入口", detail: rawInput)
        let started = Date()
        let result = await CatPawInspector.inspect(rawInput: rawInput)
        let elapsed = Int(Date().timeIntervalSince(started) * 1000)
        if let failure = result.failure {
            log(.error, stage: "检测", message: "检测未通过：\(failure.title)", detail: [failure.localizedSummary, failure.detail].compactMap { $0 }.joined(separator: "\n"), durationMs: elapsed)
        } else if let package = result.package {
            var parts = ["\(result.planSummary)", formattedBytes(package.approval.scriptBytes)]
            parts.append(package.approval.checksumVerified ? "MD5 一致" : "未提供 MD5，已记录 SHA-256")
            parts.append("脚本校验通过，尚未运行")
            log(.success, stage: "检测", message: "CatPaw 脚本校验通过（尚未运行）", detail: parts.joined(separator: " · "), durationMs: elapsed)
        }
        return result
    }

    func inspectOpen(rawInput: String, forcedOpenMode: Bool = false) async -> OpenInspection {
        log(.info, stage: "检测", message: "开始检测 Open 服务", detail: rawInput)
        let started = Date()
        let result = await OpenServiceInspector.inspect(rawInput: rawInput, forcedOpenMode: forcedOpenMode)
        let elapsed = Int(Date().timeIntervalSince(started) * 1000)
        if let failure = result.failure {
            log(.error, stage: "检测", message: "Open 服务检测未通过：\(failure.title)", detail: [failure.localizedSummary, failure.detail].compactMap { $0 }.joined(separator: "\n"), durationMs: elapsed)
        } else if let config = result.config {
            log(.success, stage: "检测", message: "Open 服务 /config 读取成功", detail: "\(config.videoSites.count) 个视频站点 · \(result.endpoint?.configURL ?? "")", durationMs: elapsed)
        }
        return result
    }

    func inspectLocalFile(url: URL) -> CatPawInspection {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let name = url.lastPathComponent
        let lower = name.lowercased()
        let result: CatPawInspection

        if lower.hasSuffix(".config.js") {
            result = CatPawInspection(
                package: nil,
                steps: [.failure("检查本地文件", detail: "请选择 index.js 或 dist.zip，配置文件会从同目录自动读取")],
                failure: SourceFailure(kind: .invalidInput, title: "请选择 index.js 或 dist.zip", message: "index.config.js 是可选配置，不能单独作为脚本导入"),
                normalizedInput: name,
                planSummary: "本地文件 · \(name)",
                host: name
            )
        } else if lower.hasSuffix(".zip") {
            do {
                let data = try Data(contentsOf: url)
                result = CatPawInspector.inspectLocalArchive(data: data, filename: name)
            } catch {
                result = CatPawInspection(
                    package: nil,
                    steps: [.failure("读取本地文件", detail: error.localizedDescription)],
                    failure: SourceFailure(kind: .invalidInput, title: "无法读取本地文件", message: error.localizedDescription),
                    normalizedInput: name,
                    planSummary: "本地压缩包 · \(name)",
                    host: name
                )
            }
        } else if lower.hasSuffix(".js") || lower.hasSuffix(".mjs") {
            do {
                let data = try Data(contentsOf: url)
                let sibling = url.deletingLastPathComponent().appendingPathComponent("index.config.js")
                let configData = try? Data(contentsOf: sibling)
                result = CatPawInspector.inspectLocalScript(scriptData: data, configData: configData, filename: name)
            } catch {
                result = CatPawInspection(
                    package: nil,
                    steps: [.failure("读取本地文件", detail: error.localizedDescription)],
                    failure: SourceFailure(kind: .invalidInput, title: "无法读取本地文件", message: error.localizedDescription),
                    normalizedInput: name,
                    planSummary: "本地脚本 · \(name)",
                    host: name
                )
            }
        } else {
            result = CatPawInspection(
                package: nil,
                steps: [.failure("检查本地文件", detail: "只支持 .zip 分发包或 .js 脚本文件")],
                failure: SourceFailure(kind: .invalidInput, title: "不支持的文件类型", message: "请选择 CatPaw dist.zip（压缩包）或 index.js（脚本文件）"),
                normalizedInput: name,
                planSummary: "本地文件 · \(name)",
                host: name
            )
        }

        if let failure = result.failure {
            log(.error, stage: "本地导入", message: "本地文件检测未通过", detail: failure.localizedSummary)
        } else if let package = result.package {
            log(.success, stage: "本地导入", message: "本地猫源包检测通过（尚未运行）", detail: "\(result.planSummary) · \(formattedBytes(package.approval.scriptBytes))")
        }
        return result
    }

    // MARK: - Creating libraries

    func createOpenLibrary(inspection: OpenInspection, manualName: String?, manualEmoji: String?, preferMetadata: Bool) async throws -> MediaLibrary {
        guard let config = inspection.config, let endpoint = inspection.endpoint else {
            throw inspection.failure ?? SourceFailure.invalidInput("Open 服务检测尚未通过")
        }
        guard let base = URL(string: endpoint.baseURL), let configURL = URL(string: endpoint.configURL) else {
            throw SourceFailure.invalidInput("Open 服务地址无效")
        }
        let cleanName = trimmed(manualName)
        let cleanEmoji = normalizedEmoji(manualEmoji)
        let identity = LibraryNameResolver.resolve(
            manualName: cleanName,
            manualEmoji: cleanEmoji,
            preferMetadata: preferMetadata,
            metadata: config.metadata,
            fallbackName: endpoint.host
        )
        let site = ActiveSession.defaultSite(in: config, preferredKey: nil)
        let library = MediaLibrary(
            kind: .openService,
            displayName: identity.name,
            emoji: identity.emoji,
            inputURL: inspection.normalizedInput,
            manualName: cleanName,
            manualEmoji: cleanEmoji,
            preferLibraryMetadata: preferMetadata,
            endpoint: endpoint,
            metadata: config.metadata,
            config: config,
            activeSiteKey: site?.key,
            lastConnectedAt: Date()
        )
        libraries.insert(library, at: 0)
        activeLibraryID = library.id
        persistActiveLibrary(library.id)
        try? repository.saveLibraries(libraries)

        let client = OpenAPIClient(transport: URLSessionTransport(baseURL: base, configURL: configURL))
        let session = ActiveSession(libraryID: library.id, library: library, client: client, config: config, runtimePort: nil, selectedSiteID: site?.id)
        self.session = session
        activationError = nil
        isActivating = false
        path = []
        var metaParts: [String] = ["Open 服务", endpoint.configURL, "\(config.videoSites.count) 个站点"]
        if identity.usedLibraryMetadata { metaParts.append("优先使用媒体库元数据") }
        log(.success, stage: "连接", message: "\(library.displayName) 已保存并连接", detail: metaParts.joined(separator: " · "))
        Task { @MainActor in await session.loadSelectedSite() }
        return library
    }

    func createCatPawLibrary(inspection: CatPawInspection, manualName: String?, manualEmoji: String?, preferMetadata: Bool) async throws -> MediaLibrary {
        guard let package = inspection.package else {
            throw inspection.failure ?? SourceFailure.invalidInput("CatPaw 脚本检测尚未通过")
        }
        let cleanName = trimmed(manualName)
        let cleanEmoji = normalizedEmoji(manualEmoji)
        let origin = package.approval.origin
        let isRemote = origin == .remoteChecksum || origin == .remoteScript || origin == .remoteArchive
        let fallbackName: String
        if isRemote {
            fallbackName = inspection.host ?? "猫源媒体库"
        } else if origin == .localArchive {
            fallbackName = "本地猫源包"
        } else {
            fallbackName = "本地猫源脚本"
        }
        let identity = LibraryNameResolver.resolve(
            manualName: cleanName,
            manualEmoji: cleanEmoji,
            preferMetadata: preferMetadata,
            metadata: nil,
            fallbackName: fallbackName
        )
        let id = UUID()
        var approval = package.approval
        approval.trustedAt = Date()
        let inputURL: String? = isRemote ? (package.approval.checksumURL ?? package.approval.sourceURL ?? inspection.normalizedInput) : nil
        let library = MediaLibrary(
            id: id,
            kind: .catPaw,
            displayName: identity.name,
            emoji: identity.emoji,
            inputURL: inputURL,
            manualName: cleanName,
            manualEmoji: cleanEmoji,
            preferLibraryMetadata: preferMetadata,
            endpoint: nil,
            metadata: nil,
            script: approval,
            config: nil,
            activeSiteKey: nil,
            lastConnectedAt: nil
        )

        let previousActiveID = activeLibraryID
        let previousSession = session
        let previousLibraries = libraries

        do {
            try repository.saveBundle(for: id, scriptData: package.scriptData, configData: package.configData)
        } catch {
            throw SourceFailure(kind: .runtime, title: "保存脚本失败", message: "无法把脚本写入应用数据目录：\(error.localizedDescription)")
        }

        libraries.insert(library, at: 0)
        activeLibraryID = id
        persistActiveLibrary(id)
        try? repository.saveLibraries(libraries)
        log(.info, stage: "脚本", message: "已确认信任脚本并保存", detail: "SHA-256 \(approval.scriptSHA256.prefix(20))… · \(formattedBytes(approval.scriptBytes)) · 准备在本机运行")

        do {
            let newSession = try await buildSession(for: library)
            if let index = libraries.firstIndex(where: { $0.id == id }) {
                libraries[index] = newSession.library
                try? repository.saveLibraries(libraries)
            }
            session = newSession
            activationError = nil
            isActivating = false
            path = []
            log(.success, stage: "连接", message: "\(newSession.library.displayName) 已保存并连接", detail: "本机 Node 运行时 · \(newSession.sites.count) 个站点 · \(newSession.selectedSite?.name ?? "")")
            Task { @MainActor in await newSession.loadSelectedSite() }
            return newSession.library
        } catch {
            // Roll back the new library so a failed first run never leaves a broken entry behind.
            libraries = previousLibraries
            activeLibraryID = previousActiveID
            persistActiveLibrary(previousActiveID)
            try? repository.saveLibraries(libraries)
            repository.removeLibraryFiles(for: id)
            session = previousSession
            let failure = (error as? SourceFailure) ?? SourceFailure(kind: .script, title: "猫源脚本运行失败", message: error.readableMessage)
            log(.error, stage: "脚本", message: "猫源脚本首次运行失败", detail: [failure.localizedSummary, failure.detail].compactMap { $0 }.joined(separator: "\n"))
            throw failure
        }
    }

    // MARK: - Source settings

    func updateLibrarySettings(id: UUID, manualName: String?, manualEmoji: String?, preferMetadata: Bool) {
        guard let index = libraries.firstIndex(where: { $0.id == id }) else { return }
        var library = libraries[index]
        library.manualName = trimmed(manualName)
        library.manualEmoji = normalizedEmoji(manualEmoji)
        library.preferLibraryMetadata = preferMetadata
        let metadata = library.metadata ?? library.config?.metadata
        let identity = LibraryNameResolver.resolve(
            manualName: library.manualName,
            manualEmoji: library.manualEmoji,
            preferMetadata: preferMetadata,
            metadata: metadata,
            fallbackName: library.isLocalImport ? "本地猫源" : library.hostLabel
        )
        library.displayName = identity.name
        library.emoji = identity.emoji
        library.updatedAt = Date()
        libraries[index] = library
        if session?.libraryID == id {
            session?.library = library
        }
        try? repository.saveLibraries(libraries)
        log(.info, stage: "媒体库", message: "已更新 \(library.displayName) 的显示设置", detail: identity.usedLibraryMetadata ? "正在优先使用媒体库元数据" : "使用自定义简称与图标")
    }

    func deleteLibrary(id: UUID) async {
        guard let index = libraries.firstIndex(where: { $0.id == id }) else { return }
        if pinnedCloudLibraryID == id { setPinnedCloudLibrary(nil) }
        let removed = libraries[index]
        let wasActive = activeLibraryID == id
        if removed.kind == .catPaw {
            let others = libraries.filter { $0.kind == .catPaw && $0.id != id }.map(\.id)
            SharedCredentialStore.capture(rootURL: repository.rootURL, libraryID: id, otherLibraryIDs: others)
        }
        libraries.remove(at: index)
        repository.removeLibraryFiles(for: id)
        history.removeAll { $0.libraryID == id }
        try? repository.saveHistory(history)
        favorites.removeAll { $0.libraryID == id }
        try? repository.saveFavorites(favorites)
        log(.warning, stage: "媒体库", message: "已删除媒体库 \(removed.displayName)")
        if wasActive {
            session = nil
            activationError = nil
            isActivating = false
            activeLibraryID = libraries.first?.id
            persistActiveLibrary(activeLibraryID)
            try? repository.saveLibraries(libraries)
            if let next = activeLibraryID {
                await activateLibrary(id: next)
            } else {
                path = []
            }
        } else {
            try? repository.saveLibraries(libraries)
        }
    }

    /// Replaces the local script bundle after the user trusts an updated checksum/fingerprint. Rolls back on failure.
    func replaceCatPawBundle(libraryID: UUID, inspection: CatPawInspection) async throws -> MediaLibrary {
        guard let package = inspection.package else {
            throw inspection.failure ?? SourceFailure.invalidInput("脚本检测尚未通过")
        }
        guard let index = libraries.firstIndex(where: { $0.id == libraryID }) else {
            throw SourceFailure(kind: .invalidInput, title: "媒体库不存在", message: "该媒体库可能已被删除")
        }
        let previousLibrary = libraries[index]
        let previousBundle = repository.loadBundle(for: libraryID)
        let origin = package.approval.origin
        let isRemote = origin == .remoteChecksum || origin == .remoteScript || origin == .remoteArchive
        var approval = package.approval
        approval.trustedAt = Date()
        var updated = previousLibrary
        updated.script = approval
        if isRemote {
            updated.inputURL = package.approval.checksumURL ?? package.approval.sourceURL ?? inspection.normalizedInput
        }
        updated.updatedAt = Date()
        let identity = LibraryNameResolver.resolve(
            manualName: updated.manualName,
            manualEmoji: updated.manualEmoji,
            preferMetadata: updated.preferLibraryMetadata,
            metadata: updated.metadata,
            fallbackName: updated.isLocalImport ? "本地猫源" : updated.hostLabel
        )
        updated.displayName = identity.name
        updated.emoji = identity.emoji

        do {
            try repository.saveBundle(for: libraryID, scriptData: package.scriptData, configData: package.configData)
        } catch {
            throw SourceFailure(kind: .runtime, title: "保存脚本失败", message: error.localizedDescription)
        }
        libraries[index] = updated
        try? repository.saveLibraries(libraries)
        log(.info, stage: "脚本", message: "已确认新的脚本指纹并保存", detail: "SHA-256 \(approval.scriptSHA256.prefix(20))… · \(formattedBytes(approval.scriptBytes))")

        do {
            let newSession = try await buildSession(for: updated)
            libraries[index] = newSession.library
            try? repository.saveLibraries(libraries)
            let wasActive = activeLibraryID == libraryID
            if wasActive {
                session = newSession
                activationError = nil
                log(.success, stage: "连接", message: "\(newSession.library.displayName) 已更新并重新连接", detail: "\(newSession.sites.count) 个站点")
                Task { @MainActor in await newSession.loadSelectedSite() }
            }
            return newSession.library
        } catch {
            libraries[index] = previousLibrary
            if let previousBundle {
                try? repository.saveBundle(for: libraryID, scriptData: previousBundle.scriptData, configData: previousBundle.configData)
            }
            try? repository.saveLibraries(libraries)
            let failure = (error as? SourceFailure) ?? SourceFailure(kind: .script, title: "新脚本运行失败", message: error.readableMessage)
            log(.error, stage: "脚本", message: "新脚本运行失败，已恢复上一个版本", detail: [failure.localizedSummary, failure.detail].compactMap { $0 }.joined(separator: "\n"))
            throw failure
        }
    }

    // MARK: - History & external playback

    func resumePosition(for route: MediaRoute, line: PlayLine, episode: Episode) -> Double? {
        guard let session else { return nil }
        guard let entry = history.first(where: {
            $0.libraryID == session.libraryID && $0.siteKey == route.siteKey && $0.itemID == route.item.id &&
                $0.lineFlag == line.flag && $0.episodeID == episode.episodeID
        }) else { return nil }
        guard let progress = entry.progressSeconds, progress >= 5 else { return nil }
        if entry.completed == true { return nil }
        if let duration = entry.durationSeconds, duration > 0, progress >= duration - 15 { return nil }
        return progress
    }

    @discardableResult
    private func upsertHistory(_ incoming: PlaybackHistoryEntry) -> PlaybackHistoryEntry {
        var entry = incoming
        if let index = history.firstIndex(where: {
            $0.libraryID == entry.libraryID && $0.siteKey == entry.siteKey && $0.itemID == entry.itemID &&
                $0.lineFlag == entry.lineFlag && $0.episodeID == entry.episodeID
        }) {
            let existing = history[index]
            entry.id = existing.id
            entry.progressSeconds = existing.progressSeconds
            entry.durationSeconds = existing.durationSeconds
            entry.completed = existing.completed
            entry.progressSource = existing.progressSource
            entry.progressUpdatedAt = existing.progressUpdatedAt
            history.remove(at: index)
        }
        history.insert(entry, at: 0)
        if history.count > 80 {
            history.removeLast(history.count - 80)
        }
        try? repository.saveHistory(history)
        return entry
    }

    private func makeHistoryEntry(
        session: ActiveSession,
        site: OpenSite,
        route: MediaRoute,
        line: PlayLine,
        episode: Episode,
        mediaURL: String,
        optionName: String?,
        playerID: String?,
        playerName: String?,
        requestID: String?
    ) -> PlaybackHistoryEntry {
        PlaybackHistoryEntry(
            libraryID: session.libraryID,
            libraryName: session.library.displayName,
            siteKey: site.key,
            siteName: site.name,
            itemID: route.item.id,
            itemTitle: route.item.title,
            posterURL: route.item.poster,
            lineFlag: line.flag,
            lineName: line.name,
            episodeName: episode.name,
            episodeID: episode.episodeID,
            mediaURL: mediaURL,
            optionName: optionName,
            playedAt: Date(),
            playerID: playerID,
            playerName: playerName,
            requestID: requestID
        )
    }

    func launchPlayer(
        player: ExternalPlayerID,
        queue: [PlayerHandoffItem],
        route: MediaRoute,
        line: PlayLine
    ) async -> PlayerLaunchOutcome {
        guard let first = queue.first else { return .failure("没有可播放的剧集") }
        guard let session else { return .failure("当前没有已连接的媒体库") }
        guard let site = session.sites.first(where: { $0.key == route.siteKey }) ?? session.selectedSite else {
            return .failure("找不到条目所属的站点，请返回后重试")
        }
        guard ExternalPlayerAdapter.isInstalled(player) else {
            return .failure("未检测到 \(player.displayName)。请先在 App Store 安装，或使用“系统分享”交给已安装的播放器。")
        }
        let requestID = UUID()
        let callbackBase = ExternalPlayerAdapter.callbackURLs(requestID: requestID, player: player)
        let launchItems = queue.enumerated().map { index, item in
            PlayerLaunchItem(
                mediaURL: item.mediaURL,
                filename: item.filename,
                startPosition: index == 0 ? item.startPosition : nil,
                subtitleURL: player == .infuse ? item.subtitleURL : nil
            )
        }
        let request = PlayerLaunchRequest(
            items: launchItems,
            requestID: requestID,
            callbackBase: callbackBase
        )
        guard let launchURL = ExternalPlayerAdapter.buildURL(for: player, request: request) else {
            return .failure("无法构造 \(player.displayName) 的调用地址")
        }
        // Keep the embedded Node media proxy alive after the external player takes over the screen. Without this iOS
        // suspends TurboHub and the player reports "Server is not responding" when reading the loopback URL.
        let keepAliveOK = PlaybackKeepAlive.shared.start(reason: player.displayName)
        let opened = await ExternalPlayerAdapter.open(launchURL)
        guard opened else {
            PlaybackKeepAlive.shared.stop()
            log(.error, stage: "外部播放", message: "无法打开 \(player.displayName)", detail: messageForOpenFailure(player))
            return .failure(messageForOpenFailure(player))
        }
        let templates = queue.map { item in
            makeHistoryEntry(
                session: session,
                site: site,
                route: route,
                line: line,
                episode: item.episode,
                mediaURL: item.sourceURL,
                optionName: item.optionName,
                playerID: player.rawValue,
                playerName: player.displayName,
                requestID: requestID.uuidString
            )
        }
        let firstEntry = upsertHistory(templates[0])
        let pendingEntries = queue.enumerated().map { index, item in
            PendingPlaybackEntry(handoffURL: item.mediaURL, entry: index == 0 ? firstEntry : templates[index])
        }
        storePendingPlayback(requestID: requestID, entries: pendingEntries)
        let sourceHost = URL(string: first.sourceURL)?.host ?? "本地/相对地址"
        var detailParts = [
            route.item.title,
            first.episode.name,
            line.name,
            "来源 \(sourceHost)",
            "本机代理 \(URL(string: first.mediaURL)?.host ?? "127.0.0.1")"
        ]
        if queue.count > 1 {
            detailParts.append("连播 \(queue.count) 集")
        }
        if !keepAliveOK, let message = PlaybackKeepAlive.shared.lastMessage {
            detailParts.append(message)
        }
        if player == .infuse {
            detailParts.append("等待回调进度")
        } else {
            detailParts.append("已附带回调参数，若返回 position 则记录")
        }
        log(.success, stage: "外部播放", message: "已交给 \(player.displayName)", detail: detailParts.joined(separator: " · "))
        return .success
    }

    /// Rex receives temporary proxy addresses, never cloud credentials.
    func launchRex(
        task: RexBridge.PlaybackTask,
        route: MediaRoute,
        line: PlayLine,
        episode: Episode,
        optionName: String?
    ) async -> PlayerLaunchOutcome {
        guard let session else { return .failure("当前没有已连接的媒体库") }
        guard let site = session.sites.first(where: { $0.key == route.siteKey }) ?? session.selectedSite else {
            return .failure("找不到条目所属的站点，请返回后重试")
        }
        guard let firstEpisode = task.episodes.first else { return .failure("没有可发送的剧集") }
        guard ExternalPlayerAdapter.isInstalled(.rex) else {
            return .failure("未检测到 Rex。请先在 App Store 安装 Rex，再在“外部播放器 → Rex”导入 TurboHub 桥接模块。")
        }
        let token = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8))
        guard let payload = RexBridge.payloadJSON(for: task, token: token),
              let launchURL = RexBridge.handoffURL(payload: payload, token: token) else {
            return .failure("播放任务无法编码，未发送给 Rex")
        }
        let keepAlive = PlaybackKeepAlive.shared.start(reason: "Rex")
        let opened = await RexBridge.open(launchURL)
        guard opened else {
            if keepAlive { PlaybackKeepAlive.shared.stop() }
            log(.error, stage: "外部播放", message: "无法唤起 Rex", detail: "请检查模块安装状态")
            return .failure("无法唤起 Rex。请确认已安装 Rex，并已在“外部播放器 → Rex”导入 TurboHub 桥接模块。")
        }
        let entry = upsertHistory(
            makeHistoryEntry(
                session: session,
                site: site,
                route: route,
                line: line,
                episode: episode,
                mediaURL: firstEpisode.url,
                optionName: optionName,
                playerID: ExternalPlayerID.rex.rawValue,
                playerName: ExternalPlayerID.rex.displayName,
                requestID: nil
            )
        )
        _ = entry
        log(.success, stage: "外部播放", message: "已发送到 Rex 桥接模块", detail: [
            route.item.title,
            episode.name,
            line.name,
            "临时本机代理",
            "载荷 \(payload.count) 字符",
            "在 Rex 内打开「最近发送」播放",
            "仅记录已发送，不写进度"
        ].joined(separator: " · "))
        return .success
    }

    private func storePendingPlayback(requestID: UUID, entries: [PendingPlaybackEntry]) {
        let key = requestID.uuidString
        pendingPlayback[key] = entries
        pendingPlaybackOrder.removeAll { $0 == key }
        pendingPlaybackOrder.append(key)
        while pendingPlaybackOrder.count > 6 {
            let oldest = pendingPlaybackOrder.removeFirst()
            pendingPlayback.removeValue(forKey: oldest)
        }
    }

    /// Creates a TurboHub-owned loopback URL that proxies the resolved media URL through the embedded Node host,
    /// injecting cloud-drive headers, preserving Range/HEAD and rewriting HLS playlists.
    func makePlaybackProxyURL(target: String, headers: [String: String], filename: String) async throws -> URL {
        do {
            let url = try await NodeHostClient.shared.registerMedia(target: target, headers: headers, filename: filename)
            let host = URL(string: target)?.host ?? "本地/相对地址"
            log(.info, stage: "播放代理", message: "已创建本机播放代理", detail: "\(filename) · 来源 \(host) · 请求头 \(headers.count) 项")
            return url
        } catch {
            let failure = (error as? SourceFailure) ?? SourceFailure(kind: .runtime, title: "本机播放代理不可用", message: error.readableMessage)
            log(.error, stage: "播放代理", message: failure.title, detail: [failure.localizedSummary, failure.detail].compactMap { $0 }.joined(separator: "\n"))
            throw failure
        }
    }

    private func messageForOpenFailure(_ player: ExternalPlayerID) -> String {
        switch player {
        case .infuse: return "无法打开 Infuse。请确认已安装支持 URL Scheme 的 Infuse 8.4.7 或更新版本。"
        case .senplayer: return "无法打开 SenPlayer。请确认已安装最新版 SenPlayer，且版本支持 senplayer://x-callback-url/play。"
        case .rex: return "无法打开 Rex。请确认已安装 Rex，并已在“外部播放器 → Rex”导入 TurboHub 桥接模块。"
        }
    }

    func recordShareOrCopy(mediaURL: String, optionName: String?, route: MediaRoute, line: PlayLine, episode: Episode, playerName: String) {
        guard let session, let site = session.sites.first(where: { $0.key == route.siteKey }) ?? session.selectedSite else { return }
        let entry = makeHistoryEntry(
            session: session,
            site: site,
            route: route,
            line: line,
            episode: episode,
            mediaURL: mediaURL,
            optionName: optionName,
            playerID: "handoff",
            playerName: playerName,
            requestID: nil
        )
        upsertHistory(entry)
        log(.info, stage: "外部播放", message: "已通过\(playerName)交出地址", detail: "\(route.item.title) · \(episode.name) · \(line.name) · 不承诺回传进度")
    }

    func handleCallback(url: URL) -> Bool {
        guard let event = PlayerCallbackParser.parse(url) else { return false }
        PlaybackKeepAlive.shared.stop()
        let playerName = event.player?.displayName ?? "外部播放器"
        guard let requestID = event.requestID else {
            log(.warning, stage: "回调", message: "收到缺少 request-id 的播放回调", detail: url.absoluteString)
            return true
        }
        let key = requestID.uuidString
        let pending = pendingPlayback.removeValue(forKey: key)
        pendingPlaybackOrder.removeAll { $0 == key }

        var targetEntry: PlaybackHistoryEntry?
        if let pending {
            if let lastPlayed = event.lastPlayedURL,
               let matched = pending.first(where: { Self.mediaURLsMatch($0.handoffURL, lastPlayed) }) {
                targetEntry = matched.entry
            } else if pending.count == 1 {
                targetEntry = pending[0].entry
            } else if event.lastPlayedURL != nil {
                log(.warning, stage: "回调", message: "连播回调没有匹配到具体剧集，按首集处理", detail: "\(playerName) · \(event.lastPlayedURL ?? "")")
            }
        }
        if targetEntry == nil, let index = history.firstIndex(where: { $0.requestID == key }) {
            targetEntry = history[index]
        }
        guard let template = targetEntry else {
            log(.warning, stage: "回调", message: "收到未匹配的播放回调", detail: "\(playerName) · \(key)")
            return true
        }
        let existingIndex = history.firstIndex(where: {
            $0.libraryID == template.libraryID && $0.siteKey == template.siteKey &&
                $0.itemID == template.itemID && $0.lineFlag == template.lineFlag &&
                $0.episodeID == template.episodeID
        })
        switch event.kind {
        case .success:
            if let position = event.position {
                var entry = existingIndex.map { history[$0] } ?? template
                entry.progressSeconds = max(0, position)
                if let duration = event.duration { entry.durationSeconds = duration }
                entry.completed = event.finished
                entry.progressSource = playerName
                entry.progressUpdatedAt = Date()
                entry.playedAt = Date()
                if let existingIndex {
                    history[existingIndex] = entry
                } else {
                    history.insert(entry, at: 0)
                    if history.count > 80 {
                        history.removeLast(history.count - 80)
                    }
                }
                try? repository.saveHistory(history)
                let text = formattedTime(position)
                var detailParts = ["position=\(Int(position))s", "source=\(playerName)"]
                if let duration = event.duration { detailParts.append("duration=\(Int(duration))s") }
                if let finished = event.finished { detailParts.append("status=\(finished ? "finished" : "stopped")") }
                log(.success, stage: "回调", message: "已记录 \(entry.itemTitle) · \(entry.episodeName) 的播放进度", detail: detailParts.joined(separator: " · "))
                if event.finished == true {
                    showBanner("已记录看完：\(entry.episodeName)（\(playerName)）", kind: .success)
                } else {
                    showBanner("已记录播放进度 \(text)：\(entry.episodeName)（\(playerName)）", kind: .success)
                }
            } else {
                log(.info, stage: "回调", message: "收到 \(playerName) 的返回回调，但接口没有提供播放位置", detail: "不写入进度 · request-id=\(key)")
                showBanner("已从 \(playerName) 返回（未回传播放进度）", kind: .info)
            }
        case .error:
            let message = event.errorMessage ?? "播放器报告播放失败"
            log(.error, stage: "回调", message: "\(playerName) 报告播放失败", detail: "\(message) · request-id=\(key)")
            showBanner("\(playerName) 播放失败：\(message)", kind: .error)
        case .cancel:
            log(.info, stage: "回调", message: "\(playerName) 取消了播放", detail: "request-id=\(key)")
        }
        return true
    }

    private static func mediaURLsMatch(_ lhs: String, _ rhs: String) -> Bool {
        let left = lhs.trimmingCharacters(in: .whitespacesAndNewlines)
        let right = rhs.trimmingCharacters(in: .whitespacesAndNewlines)
        if left == right { return true }
        if let decodedLeft = left.removingPercentEncoding,
           let decodedRight = right.removingPercentEncoding,
           decodedLeft == decodedRight {
            return true
        }
        return false
    }

    private func formattedTime(_ seconds: Double) -> String {
        let total = Int(max(0, seconds))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }

    func openHistoryEntry(_ entry: PlaybackHistoryEntry) async {
        if activeLibraryID != entry.libraryID || session?.libraryID != entry.libraryID {
            await activateLibrary(id: entry.libraryID)
        }
        guard let session else { return }
        if let site = session.sites.first(where: { $0.key == entry.siteKey }) {
            if session.selectedSiteID != site.id {
                await chooseSite(site)
            }
            let route = MediaRoute(siteKey: site.key, item: MediaItem(id: entry.itemID, title: entry.itemTitle, poster: entry.posterURL))
            if !path.contains(.detail(route)) {
                path.append(.detail(route))
            }
        } else {
            showBanner("这个条目所属的站点已不在当前配置里", kind: .error)
        }
    }

    // MARK: - Aggregate search navigation

    /// Switches to the library and site that produced an aggregate search hit, then opens its detail page.
    func openAggregateSearchHit(_ hit: AggregateSearchHit) async {
        await openSavedItem(libraryID: hit.libraryID, siteKey: hit.siteKey, item: hit.item)
    }

    /// Opens one saved collection item after switching to its library and site.
    func openCollectionItem(_ entry: MediaCollectionItem) async {
        await openSavedItem(libraryID: entry.libraryID, siteKey: entry.siteKey, item: entry.mediaItem)
    }

    private func openSavedItem(libraryID: UUID, siteKey: String, item: MediaItem) async {
        let switchedLibrary = session?.libraryID != libraryID || activeLibraryID != libraryID
        if switchedLibrary {
            await activateLibrary(id: libraryID, loadSite: false)
        }
        guard let session, session.libraryID == libraryID else {
            showBanner("无法连接这个条目所属的媒体库", kind: .error)
            return
        }
        var switchedSite = false
        if session.selectedSite?.key != siteKey {
            guard let site = session.sites.first(where: { $0.key == siteKey }) else {
                showBanner("这个条目所属的站点已不在媒体库配置里", kind: .error)
                return
            }
            session.resetForNewSite(site)
            if let index = libraries.firstIndex(where: { $0.id == libraryID }) {
                libraries[index].activeSiteKey = site.key
                libraries[index].updatedAt = Date()
                session.library = libraries[index]
                try? repository.saveLibraries(libraries)
            }
            log(.info, stage: "站点", message: "已切换到 \(site.name)", detail: site.api)
            switchedSite = true
        }
        if switchedSite || switchedLibrary {
            let target = session
            Task { @MainActor in
                await target.loadSelectedSite()
            }
        }
        if item.isConfigCenterEntry {
            if let url = session.websiteURL {
                path.append(.webCenter(url))
            } else {
                showBanner("这是源配置中心入口，但当前没有可用的本机 /website 地址", kind: .info)
            }
            return
        }
        guard let site = session.sites.first(where: { $0.key == siteKey }) else {
            showBanner("这个条目所属的站点已不在媒体库配置里", kind: .error)
            return
        }
        let route = MediaRoute(siteKey: site.key, item: item)
        if !path.contains(.detail(route)) {
            path.append(.detail(route))
        }
    }

    /// After aggregate search touches another CatPaw bundle, switch the embedded Node runtime back to the active
    /// library so its poster origin and local website keep working.
    func restoreActiveCatPawRuntimeIfNeeded(for libraryID: UUID) async {
        guard let session, session.libraryID == libraryID, session.library.kind == .catPaw else { return }
        if let config = try? await session.client.fetchConfig() {
            session.config = config
        }
        let port = await NodeHostClient.shared.runningBundlePort()
        if port > 0 {
            session.runtimePort = port
        }
    }

    // MARK: - Cloud accounts

    private var cloudRuntimeLibraries: [MediaLibrary] {
        libraries.filter { $0.kind == .catPaw && repository.loadBundle(for: $0.id) != nil }
    }

    func cloudRuntimeLibrary() -> MediaLibrary? {
        if let pinned = libraries.first(where: { $0.id == pinnedCloudLibraryID && $0.kind == .catPaw }),
           repository.loadBundle(for: pinned.id) != nil {
            return pinned
        }
        if let preferred = preferredCloudSource(), repository.loadBundle(for: preferred.id) != nil {
            return preferred
        }
        if let current = session?.library, current.kind == .catPaw, repository.loadBundle(for: current.id) != nil {
            return current
        }
        if let active = activeLibrary, active.kind == .catPaw, repository.loadBundle(for: active.id) != nil {
            return active
        }
        return cloudRuntimeLibraries.first
    }

    var cloudRuntimeLibraryName: String? { cloudRuntimeLibrary()?.displayName }

    /// The 9280 CatPaw source is the account/login source the user relies on; use it when it is installed and
    /// nothing else has been pinned, even if another CatPaw source happens to be the active browse source.
    private func preferredCloudSource() -> MediaLibrary? {
        libraries.first { library in
            library.kind == .catPaw && (library.inputURL ?? "").contains("9280.kstore.vip")
        }
    }

    /// Only bundles that register `/website/api/credentials` can serve the account API. Several community bundles
    /// show a web config centre without it, so the account page asks a capable source instead of failing with a raw
    /// 404 from whichever source happens to be active.
    func cloudCredentialLibrary() -> MediaLibrary? {
        if let pinned = libraries.first(where: { $0.id == pinnedCloudLibraryID && $0.kind == .catPaw }),
           repository.loadBundle(for: pinned.id) != nil {
            return pinned
        }
        if let preferred = preferredCloudSource(), repository.loadBundle(for: preferred.id) != nil {
            return preferred
        }
        let capable = cloudRuntimeLibraries.filter { library in
            guard let bundle = repository.loadBundle(for: library.id),
                  let script = String(data: bundle.scriptData, encoding: .utf8) else { return false }
            // Loader shells (like the 9280 cat source) download the real bundle at runtime, so they do not contain
            // the account route in the small local script yet still serve it once running.
            return script.contains("/website/api/credentials") || script.contains("catpaw-shell")
        }
        if let session, session.library.kind == .catPaw, capable.contains(where: { $0.id == session.libraryID }) {
            return session.library
        }
        if let activeLibrary, activeLibrary.kind == .catPaw, capable.contains(where: { $0.id == activeLibrary.id }) {
            return activeLibrary
        }
        return capable.first
    }

    func syncSharedCredentialsFromActiveProfile() {
        if let session, session.library.kind == .catPaw {
            syncSharedCredentials(from: session.libraryID)
        } else if let library = cloudRuntimeLibrary() {
            syncSharedCredentials(from: library.id)
        }
    }

    func cloudRuntimeWebsiteURL() async -> URL? {
        guard cloudRuntimeLibrary() != nil else { return nil }
        let port = await NodeHostClient.shared.runningBundlePort()
        guard port > 0 else { return nil }
        return URL(string: "http://127.0.0.1:\(port)/website")
    }

    private func syncSharedCredentials(from libraryID: UUID) {
        guard libraries.contains(where: { $0.id == libraryID && $0.kind == .catPaw }) else { return }
        let others = libraries.filter { $0.kind == .catPaw && $0.id != libraryID }.map(\.id)
        SharedCredentialStore.capture(rootURL: repository.rootURL, libraryID: libraryID, otherLibraryIDs: others)
    }

    private func cloudBundleContext(for library: MediaLibrary) throws -> (script: String, config: String?, profile: String) {
        guard repository.loadBundle(for: library.id) != nil else {
            throw SourceFailure(kind: .script, title: "找不到猫源脚本", message: "请先添加或重新连接一个猫源订阅")
        }
        let scriptURL = repository.scriptURL(for: library.id)
        let configURL = repository.configURL(for: library.id)
        let hasConfig = FileManager.default.fileExists(atPath: configURL.path)
        let profileURL = repository.nodeProfileDirectory(for: library.id)
        try? FileManager.default.createDirectory(at: profileURL, withIntermediateDirectories: true)
        return (scriptURL.path, hasConfig ? configURL.path : nil, profileURL.path)
    }

    private func cloudWebRequest(method: String, path: String, body: JSONValue? = nil, timeout: TimeInterval = 25, syncAfter: Bool = false) async throws -> JSONValue {
        // Prefer a source whose script declares the account route; otherwise still try the running source once so an
        // obfuscated bundle that does implement it is not wrongly reported as unsupported.
        guard let library = cloudCredentialLibrary() ?? cloudRuntimeLibrary() else {
            throw SourceFailure(
                kind: .notConfigured,
                title: "还没有猫源订阅",
                message: "先添加一个猫源订阅；网盘账号中心会借用它的运行环境登录，并自动同步到之后添加的每个猫源。"
            )
        }
        if let current = session?.library, current.kind == .catPaw, current.id != library.id {
            syncSharedCredentials(from: current.id)
        }
        if session?.libraryID != library.id {
            SharedCredentialStore.migrateIfNeeded(rootURL: repository.rootURL, libraries: libraries)
            SharedCredentialStore.applyShared(rootURL: repository.rootURL, libraryID: library.id)
        }
        let context = try cloudBundleContext(for: library)
        let response: TransportResponse
        do {
            response = try await NodeHostClient.shared.requestWebAPI(
                scriptPath: context.script,
                configPath: context.config,
                profileDirectory: context.profile,
                method: method,
                path: path,
                body: body,
                timeout: timeout
            )
        } catch {
            let failure = (error as? SourceFailure) ?? SourceFailure(kind: .runtime, title: "网盘账号服务不可用", message: error.readableMessage, retryable: true)
            log(.error, stage: "网盘账号", message: "调用配置中心接口失败", detail: "\(method) \(path) · \(failure.localizedSummary)")
            throw failure
        }
        let json = (try? JSONValue.parse(response.data)) ?? .null
        guard (200...299).contains(response.status) else {
            let message = json["message"]?.text ?? json["error"]?.text ?? json["msg"]?.text ?? OpenConfigParser.bodyPreview(response.data)
            throw SourceFailure(kind: .runtime, title: "网盘接口返回错误", message: message, detail: "HTTP \(response.status) · \(method) \(path)", status: response.status)
        }
        if syncAfter {
            syncSharedCredentials(from: library.id)
        }
        return json
    }

    func fetchCloudCredentials() async throws -> JSONValue {
        let json = try await cloudWebRequest(method: "GET", path: "/website/api/credentials", timeout: 30)
        guard json["code"]?.int == 0, let data = json["data"] else {
            let message = json["msg"]?.text ?? json["message"]?.text ?? "没有读取到网盘登录状态"
            throw SourceFailure(kind: .protocolViolation, title: "网盘登录状态异常", message: message)
        }
        return data
    }

    func startCloudLogin(provider: String) async throws -> CloudLoginTask {
        let json = try await cloudWebRequest(
            method: "POST",
            path: "/website/api/login/start",
            body: .object(["provider": .string(provider)]),
            timeout: 35
        )
        guard let taskId = json["taskId"]?.text, !taskId.isEmpty else {
            let message = json["msg"]?.text ?? json["message"]?.text ?? "没有获取到登录二维码"
            throw SourceFailure(kind: .runtime, title: "获取二维码失败", message: message)
        }
        let message = json["msg"]?.text ?? "请使用手机 App 扫码登录"
        let qrImage = json["qrImage"]?.text ?? json["qrImage"]?.string
        let qrURL = json["qrUrl"]?.text ?? json["qrURL"]?.text
        log(.info, stage: "网盘账号", message: "已生成登录二维码", detail: "\(provider) · \(message)")
        return CloudLoginTask(provider: provider, taskId: taskId, message: message, qrImageDataURL: qrImage, qrURL: qrURL)
    }

    func pollCloudLogin(provider: String, taskId: String) async throws -> CloudLoginPollResult {
        let json = try await cloudWebRequest(
            method: "POST",
            path: "/website/api/login/poll",
            body: .object([
                "provider": .string(provider),
                "taskId": .string(taskId)
            ]),
            timeout: 35
        )
        let terminal = json["terminal"]?.bool ?? false
        let status = (json["status"]?.text ?? (terminal ? "success" : "waiting")).lowercased()
        let message = json["msg"]?.text ?? json["message"]?.text ?? ""
        let result = CloudLoginPollResult(terminal: terminal, status: status, message: message)
        if result.succeeded, let library = cloudRuntimeLibrary() {
            syncSharedCredentials(from: library.id)
            await refreshCloudPlayCache()
            log(.success, stage: "网盘账号", message: "登录成功并已同步到所有猫源", detail: "\(provider) · \(message)")
        }
        return result
    }

    func cancelCloudLogin(taskId: String) async {
        _ = try? await cloudWebRequest(
            method: "POST",
            path: "/website/api/login/cancel",
            body: .object(["taskId": .string(taskId)]),
            timeout: 10
        )
    }

    func saveCloudCredential(path: String, values: [String: String]) async throws {
        let body = JSONValue.object(values.mapValues { .string($0) })
        let json = try await cloudWebRequest(method: "PUT", path: path, body: body, timeout: 35, syncAfter: true)
        log(.info, stage: "网盘账号", message: json["msg"]?.text ?? "已保存网盘登录信息", detail: path)
        await refreshCloudPlayCache()
    }

    func deleteCloudCredential(path: String) async throws {
        let json = try await cloudWebRequest(method: "DELETE", path: path, timeout: 35, syncAfter: true)
        log(.info, stage: "网盘账号", message: json["msg"]?.text ?? "已清除网盘登录信息", detail: path)
        await refreshCloudPlayCache()
    }

    /// CatPaw bundles cache resolved play links in memory with no expiry, and the cache key does not include
    /// the account cookie. After credentials change, restart the bundle so stale dlinks (for example Baidu
    /// links signed under an older session) are never returned again.
    private func refreshCloudPlayCache() async {
        guard let library = cloudCredentialLibrary() ?? cloudRuntimeLibrary(),
              let context = try? cloudBundleContext(for: library) else { return }
        do {
            let port = try await NodeHostClient.shared.reloadBundle(
                scriptPath: context.script,
                configPath: context.config,
                profileDirectory: context.profile
            )
            if let session, session.libraryID == library.id {
                if port > 0 { session.runtimePort = port }
                await session.client.resetInitializedSites()
            }
            log(.info, stage: "网盘账号", message: "已清空猫源取链缓存，旧播放链接会重新解析", detail: "\(library.displayName) · 端口 \(port)")
        } catch {
            log(.error, stage: "网盘账号", message: "清空猫源取链缓存失败", detail: error.readableMessage)
        }
    }

    // MARK: - Diagnostics helpers

    func clearDiagnostics() {
        diagnostics.removeAll()
        try? repository.saveDiagnostics(diagnostics)
    }

    func diagnosticsText() -> String {
        let formatter = ISO8601DateFormatter()
        return diagnostics.reversed().map { event in
            var line = "[\(formatter.string(from: event.timestamp))] [\(event.level.rawValue.uppercased())] [\(event.stage)] \(event.message)"
            if let duration = event.durationMs { line += " (\(duration) ms)" }
            if let detail = event.detail, !detail.isEmpty {
                line += "\n  " + detail.replacingOccurrences(of: "\n", with: "\n  ")
            }
            return line
        }.joined(separator: "\n")
    }
}
