import Foundation
import Observation
import SharedCore

// MARK: - Models

enum AggregateSearchSiteStatus: Equatable {
    case waiting
    case running
    case succeeded
    case failed
}

struct AggregateSearchSite: Identifiable {
    let id: String
    let libraryID: UUID
    let libraryName: String
    let libraryEmoji: String
    let siteKey: String
    let siteName: String
    let posterOrigin: String?
    var status: AggregateSearchSiteStatus
    var elapsedMs: Int?
    var items: [MediaItem]
    var total: Int?
    var page: Int
    var pageCount: Int
    var isLoadingMore: Bool
    var loadMoreError: SourceFailure?
    var error: SourceFailure?

    var isRunning: Bool { status == .waiting || status == .running }
    var resultCount: Int { total ?? items.count }
}

struct AggregateSearchHit: Identifiable, Sendable {
    let id: String
    let libraryID: UUID
    let libraryName: String
    let libraryEmoji: String
    let siteID: String
    let siteKey: String
    let siteName: String
    let posterOrigin: String?
    let item: MediaItem
}

struct AggregateSearchGroup: Identifiable {
    let id: String
    let title: String
    let hits: [AggregateSearchHit]

    var primary: AggregateSearchHit? { hits.first }
    var sourceCount: Int { Set(hits.map(\.siteID)).count }
}

struct RecentSearchSite: Codable, Hashable, Identifiable, Sendable {
    let libraryID: UUID
    var libraryName: String
    var siteKey: String
    var siteName: String
    var lastUsedAt: Date

    var id: String { "\(libraryID.uuidString)|\(siteKey)" }
}

private struct AggregateSearchPreferences: Codable {
    var history: [String] = []
    var recentSites: [RecentSearchSite] = []
}

private struct AggregateSearchTarget: Sendable {
    let id: String
    let libraryID: UUID
    let libraryName: String
    let libraryEmoji: String
    let siteKey: String
    let siteName: String
    let site: OpenSite
    let posterOrigin: String?
    let client: OpenAPIClient
    let usesLocalRuntime: Bool
}

private actor AggregateSearchRuntimeGate {
    private var busy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func acquire() async {
        if !busy {
            busy = true
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    func release() {
        if waiters.isEmpty {
            busy = false
        } else {
            waiters.removeFirst().resume()
        }
    }
}

// MARK: - Aggregate search

@MainActor
@Observable
final class AggregateSearchModel {
    private(set) var submittedQuery = ""
    private(set) var sites: [AggregateSearchSite] = []
    private(set) var hasSearched = false
    var selectedSiteFilterID: String?
    var mergeSameTitle = false
    private(set) var history: [String] = []
    private(set) var recentSites: [RecentSearchSite] = []
    private(set) var lastError: String?

    @ObservationIgnored private let preferencesURL: URL
    @ObservationIgnored private var searchGeneration = 0
    @ObservationIgnored private var targets: [String: AggregateSearchTarget] = [:]
    @ObservationIgnored private var searchTasks: [Task<Void, Never>] = []
    @ObservationIgnored private let runtimeGate = AggregateSearchRuntimeGate()
    @ObservationIgnored private var shouldRestoreActiveRuntime = false
    @ObservationIgnored private var activeCatPawLibraryID: UUID?

    init(rootURL: URL) {
        self.preferencesURL = rootURL.appendingPathComponent("search-preferences.json")
        let preferences = Self.loadPreferences(from: preferencesURL)
        self.history = preferences.history
        self.recentSites = preferences.recentSites
    }

    // MARK: Derived state

    var isSearching: Bool { sites.contains(where: \.isRunning) }
    var completedCount: Int { sites.filter { !$0.isRunning }.count }
    var successCount: Int { sites.filter { $0.status == .succeeded }.count }
    var failedCount: Int { sites.filter { $0.status == .failed }.count }
    var failedSites: [AggregateSearchSite] { sites.filter { $0.status == .failed } }
    var totalResultCount: Int { sites.reduce(0) { $0 + $1.items.count } }

    var visibleSites: [AggregateSearchSite] {
        guard let selectedSiteFilterID else { return sites }
        return sites.filter { $0.id == selectedSiteFilterID }
    }

    var visibleSitesWithResults: [AggregateSearchSite] {
        visibleSites.filter { !$0.items.isEmpty }
    }

    var visibleHits: [AggregateSearchHit] {
        visibleSites.flatMap { site in
            site.items.map { hit(for: site, item: $0) }
        }
    }

    var mergedGroups: [AggregateSearchGroup] {
        var order: [String] = []
        var buckets: [String: [AggregateSearchHit]] = [:]
        for hit in visibleHits {
            let normalized = Self.normalizedTitle(hit.item.title)
            let key = normalized.isEmpty ? hit.id : normalized
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(hit)
        }
        return order.compactMap { key in
            guard let hits = buckets[key], let first = hits.first else { return nil }
            return AggregateSearchGroup(id: key, title: first.item.title, hits: hits)
        }
    }

    func hit(for site: AggregateSearchSite, item: MediaItem) -> AggregateSearchHit {
        AggregateSearchHit(
            id: "\(site.id)|\(item.id)",
            libraryID: site.libraryID,
            libraryName: site.libraryName,
            libraryEmoji: site.libraryEmoji,
            siteID: site.id,
            siteKey: site.siteKey,
            siteName: site.siteName,
            posterOrigin: site.posterOrigin,
            item: item
        )
    }

    static func normalizedTitle(_ raw: String) -> String {
        let lowered = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .widthInsensitive], locale: .current)
            .lowercased()
        let scalars = lowered.unicodeScalars.filter { scalar in
            !CharacterSet.whitespacesAndNewlines.contains(scalar)
                && !CharacterSet.punctuationCharacters.contains(scalar)
                && !CharacterSet.symbols.contains(scalar)
        }
        return String(String.UnicodeScalarView(scalars))
    }

    static func elapsedText(_ ms: Int?) -> String {
        guard let ms, ms >= 0 else { return "" }
        if ms < 1000 { return "\(ms) ms" }
        return String(format: "%.2f s", Double(ms) / 1000.0)
    }

    // MARK: Search lifecycle

    func submit(_ raw: String, app: AppModel, focusing recent: RecentSearchSite? = nil) {
        let keyword = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return }
        cancelActiveTasks()
        searchGeneration += 1
        let generation = searchGeneration
        submittedQuery = keyword
        hasSearched = true
        selectedSiteFilterID = nil
        lastError = nil
        shouldRestoreActiveRuntime = false
        activeCatPawLibraryID = nil
        recordHistory(keyword)

        let plans = buildPlans(app: app)
        targets = Dictionary(uniqueKeysWithValues: plans.map { ($0.id, $0) })
        guard !plans.isEmpty else {
            sites = []
            lastError = app.libraries.isEmpty
                ? "还没有添加媒体库"
                : "没有找到开启搜索的站点，请先在媒体库中添加或检查站点配置"
            return
        }

        sites = plans.map { target in
            AggregateSearchSite(
                id: target.id,
                libraryID: target.libraryID,
                libraryName: target.libraryName,
                libraryEmoji: target.libraryEmoji,
                siteKey: target.siteKey,
                siteName: target.siteName,
                posterOrigin: target.posterOrigin,
                status: .waiting,
                elapsedMs: nil,
                items: [],
                total: nil,
                page: 1,
                pageCount: 1,
                isLoadingMore: false,
                loadMoreError: nil,
                error: nil
            )
        }

        if let recent,
           let match = sites.first(where: { $0.libraryID == recent.libraryID && $0.siteKey == recent.siteKey }) {
            selectedSiteFilterID = match.id
            recordRecentSite(match)
        }

        let grouped = Dictionary(grouping: plans, by: \.libraryID)
        let coordinator = Task { [weak self] in
            guard let self else { return }
            await withTaskGroup(of: Void.self) { group in
                for libraryTargets in grouped.values {
                    let usesRuntime = libraryTargets.contains(where: \.usesLocalRuntime)
                    if usesRuntime {
                        group.addTask { [weak self] in
                            guard let self else { return }
                            await self.runtimeGate.acquire()
                            await self.runLibrary(libraryTargets, generation: generation, keyword: keyword)
                            await self.runtimeGate.release()
                        }
                    } else {
                        group.addTask { [weak self] in
                            await self?.runLibrary(libraryTargets, generation: generation, keyword: keyword)
                        }
                    }
                }
            }
            await self.finishSearch(generation: generation, app: app)
        }
        searchTasks.append(coordinator)
    }

    func retrySite(_ siteID: String, app: AppModel) {
        guard let target = targets[siteID], let index = sites.firstIndex(where: { $0.id == siteID }) else { return }
        guard searchGeneration > 0, !submittedQuery.isEmpty else { return }
        let current = sites[index]
        guard current.status == .failed else { return }
        let generation = searchGeneration
        let keyword = submittedQuery

        sites[index].status = .running
        sites[index].error = nil
        sites[index].elapsedMs = nil
        sites[index].items = []
        sites[index].total = nil
        sites[index].page = 1
        sites[index].pageCount = 1
        sites[index].isLoadingMore = false
        sites[index].loadMoreError = nil

        let task = Task { [weak self] in
            guard let self else { return }
            let gated = target.usesLocalRuntime
            if gated { await self.runtimeGate.acquire() }
            await self.runSite(target, generation: generation, keyword: keyword)
            if gated { await self.runtimeGate.release() }
            await self.restoreRuntimeIfQuiet(target: target, generation: generation, app: app)
        }
        searchTasks.append(task)
    }

    func loadMore(siteID: String, app: AppModel) {
        guard let target = targets[siteID], let index = sites.firstIndex(where: { $0.id == siteID }) else { return }
        let current = sites[index]
        guard current.status == .succeeded, !current.isLoadingMore, current.page < current.pageCount, !submittedQuery.isEmpty else { return }
        let generation = searchGeneration
        let keyword = submittedQuery
        let nextPage = current.page + 1
        sites[index].isLoadingMore = true
        sites[index].loadMoreError = nil

        let task = Task { [weak self] in
            guard let self else { return }
            let gated = target.usesLocalRuntime
            if gated { await self.runtimeGate.acquire() }
            do {
                let page = try await target.client.search(site: target.site, query: keyword, page: nextPage, quick: false)
                if gated { await self.runtimeGate.release() }
                guard generation == self.searchGeneration else { return }
                let items = self.deduplicated(page.items)
                self.updateSite(siteID) { site in
                    var seen = Set(site.items.map(\.id))
                    site.items.append(contentsOf: items.filter { seen.insert($0.id).inserted })
                    site.page = max(nextPage, page.page)
                    site.pageCount = max(site.page, page.pageCount)
                    if let total = page.total { site.total = total }
                    site.isLoadingMore = false
                    site.loadMoreError = nil
                }
            } catch let failure as SourceFailure {
                if gated { await self.runtimeGate.release() }
                guard generation == self.searchGeneration else { return }
                self.updateSite(siteID) { site in
                    site.isLoadingMore = false
                    site.loadMoreError = failure
                }
            } catch {
                if gated { await self.runtimeGate.release() }
                guard generation == self.searchGeneration else { return }
                self.updateSite(siteID) { site in
                    site.isLoadingMore = false
                    site.loadMoreError = SourceFailure(kind: .transport, title: "加载更多失败", message: error.readableMessage, retryable: true)
                }
            }
            await self.restoreRuntimeIfQuiet(target: target, generation: generation, app: app)
        }
        searchTasks.append(task)
    }

    func clearSearch() {
        cancelActiveTasks()
        searchGeneration += 1
        submittedQuery = ""
        hasSearched = false
        sites = []
        targets = [:]
        selectedSiteFilterID = nil
        lastError = nil
        shouldRestoreActiveRuntime = false
        activeCatPawLibraryID = nil
    }

    // MARK: History & recent sites

    func selectSiteFilter(_ siteID: String?) {
        selectedSiteFilterID = siteID
        if let siteID, let site = sites.first(where: { $0.id == siteID }) {
            recordRecentSite(site)
        }
    }

    func recordRecentSite(_ site: AggregateSearchSite) {
        recordRecentSite(
            libraryID: site.libraryID,
            libraryName: site.libraryName,
            siteKey: site.siteKey,
            siteName: site.siteName
        )
    }

    func recordRecentSite(_ hit: AggregateSearchHit) {
        recordRecentSite(
            libraryID: hit.libraryID,
            libraryName: hit.libraryName,
            siteKey: hit.siteKey,
            siteName: hit.siteName
        )
    }

    func clearHistory() {
        history = []
        persistPreferences()
    }

    func siteID(for recent: RecentSearchSite) -> String? {
        sites.first(where: { $0.libraryID == recent.libraryID && $0.siteKey == recent.siteKey })?.id
    }

    private func recordRecentSite(libraryID: UUID, libraryName: String, siteKey: String, siteName: String) {
        let entry = RecentSearchSite(
            libraryID: libraryID,
            libraryName: libraryName,
            siteKey: siteKey,
            siteName: siteName,
            lastUsedAt: Date()
        )
        recentSites.removeAll { $0.libraryID == libraryID && $0.siteKey == siteKey }
        recentSites.insert(entry, at: 0)
        if recentSites.count > 12 {
            recentSites.removeLast(recentSites.count - 12)
        }
        persistPreferences()
    }

    private func recordHistory(_ keyword: String) {
        history.removeAll { $0.caseInsensitiveCompare(keyword) == .orderedSame }
        history.insert(keyword, at: 0)
        if history.count > 20 {
            history.removeLast(history.count - 20)
        }
        persistPreferences()
    }

    private func persistPreferences() {
        let preferences = AggregateSearchPreferences(history: history, recentSites: recentSites)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(preferences) else { return }
        try? FileManager.default.createDirectory(at: preferencesURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: preferencesURL, options: .atomic)
    }

    private static func loadPreferences(from url: URL) -> AggregateSearchPreferences {
        guard let data = try? Data(contentsOf: url) else { return AggregateSearchPreferences() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(AggregateSearchPreferences.self, from: data)) ?? AggregateSearchPreferences()
    }

    // MARK: Planning

    @MainActor
    private func buildPlans(app: AppModel) -> [AggregateSearchTarget] {
        let activeSession = app.session
        let activeLibraryID = activeSession?.libraryID ?? app.activeLibraryID
        let activeIsCatPaw = activeSession?.library.kind == .catPaw
        activeCatPawLibraryID = activeIsCatPaw ? activeSession?.libraryID : nil
        var searchedOtherCatPaw = false
        var plans: [AggregateSearchTarget] = []
        var didMigrateCredentials = false

        for library in app.libraries {
            var config: OpenConfig?
            var client: OpenAPIClient?
            var posterOrigin: String?
            var usesLocalRuntime = false

            if let session = activeSession, session.libraryID == library.id {
                config = session.config
                client = session.client
                posterOrigin = session.posterOrigin
                usesLocalRuntime = library.kind == .catPaw
            } else {
                config = library.config
                switch library.kind {
                case .openService:
                    guard let endpoint = library.endpoint,
                          let base = URL(string: endpoint.baseURL),
                          let configURL = URL(string: endpoint.configURL) else { continue }
                    client = OpenAPIClient(transport: URLSessionTransport(baseURL: base, configURL: configURL))
                    posterOrigin = endpoint.baseURL
                case .catPaw:
                    guard library.config != nil,
                          let bundle = app.repository.loadBundle(for: library.id) else { continue }
                    if !didMigrateCredentials {
                        SharedCredentialStore.migrateIfNeeded(rootURL: app.repository.rootURL, libraries: app.libraries)
                        didMigrateCredentials = true
                    }
                    SharedCredentialStore.applyShared(rootURL: app.repository.rootURL, libraryID: library.id)
                    let scriptURL = app.repository.scriptURL(for: library.id)
                    let configURL = app.repository.configURL(for: library.id)
                    let hasConfig = bundle.configData != nil && FileManager.default.fileExists(atPath: configURL.path)
                    let profile = app.repository.nodeProfileDirectory(for: library.id)
                    let transport = LocalNodeTransport(
                        scriptPath: scriptURL.path,
                        configPath: hasConfig ? configURL.path : nil,
                        profileDirectory: profile.path
                    )
                    client = OpenAPIClient(transport: transport)
                    usesLocalRuntime = true
                    if activeIsCatPaw && library.id != activeLibraryID {
                        searchedOtherCatPaw = true
                    }
                }
            }

            guard let config, let client else { continue }
            let searchableSites = config.videoSites.filter { $0.searchable && !$0.isConfigCenter }
            for site in searchableSites {
                let targetID = "\(library.id.uuidString)|\(site.id)"
                plans.append(
                    AggregateSearchTarget(
                        id: targetID,
                        libraryID: library.id,
                        libraryName: library.displayName,
                        libraryEmoji: library.emoji,
                        siteKey: site.key,
                        siteName: site.name,
                        site: site,
                        posterOrigin: posterOrigin,
                        client: client,
                        usesLocalRuntime: usesLocalRuntime
                    )
                )
            }
        }

        shouldRestoreActiveRuntime = activeIsCatPaw && searchedOtherCatPaw
        return plans
    }

    // MARK: Execution

    @MainActor
    private func runLibrary(_ libraryTargets: [AggregateSearchTarget], generation: Int, keyword: String) async {
        await withTaskGroup(of: Void.self) { group in
            for target in libraryTargets {
                group.addTask { [weak self] in
                    await self?.runSite(target, generation: generation, keyword: keyword)
                }
            }
        }
    }

    @MainActor
    private func runSite(_ target: AggregateSearchTarget, generation: Int, keyword: String) async {
        guard generation == searchGeneration, !Task.isCancelled else { return }
        updateSite(target.id) { site in
            site.status = .running
            site.error = nil
            site.elapsedMs = nil
        }
        let started = Date()
        do {
            let page = try await target.client.search(site: target.site, query: keyword, page: 1, quick: false)
            let elapsed = Int(Date().timeIntervalSince(started) * 1000)
            guard generation == searchGeneration, !Task.isCancelled else { return }
            let items = deduplicated(page.items)
            updateSite(target.id) { site in
                site.status = .succeeded
                site.elapsedMs = elapsed
                site.items = items
                site.total = page.total ?? items.count
                site.page = max(1, page.page)
                site.pageCount = max(site.page, page.pageCount)
                site.error = nil
                site.loadMoreError = nil
            }
        } catch let failure as SourceFailure {
            guard generation == searchGeneration else { return }
            let elapsed = Int(Date().timeIntervalSince(started) * 1000)
            updateSite(target.id) { site in
                site.status = .failed
                site.elapsedMs = elapsed
                site.error = failure
            }
        } catch {
            guard generation == searchGeneration else { return }
            let elapsed = Int(Date().timeIntervalSince(started) * 1000)
            updateSite(target.id) { site in
                site.status = .failed
                site.elapsedMs = elapsed
                site.error = SourceFailure(kind: .transport, title: "搜索失败", message: error.readableMessage, retryable: true)
            }
        }
    }

    @MainActor
    private func finishSearch(generation: Int, app: AppModel) async {
        guard generation == searchGeneration, !isSearching else { return }
        guard shouldRestoreActiveRuntime, let libraryID = activeCatPawLibraryID else { return }
        shouldRestoreActiveRuntime = false
        await app.restoreActiveCatPawRuntimeIfNeeded(for: libraryID)
    }

    @MainActor
    private func restoreRuntimeIfQuiet(target: AggregateSearchTarget, generation: Int, app: AppModel) async {
        guard generation == searchGeneration, !isSearching, target.usesLocalRuntime else { return }
        guard let session = app.session, session.library.kind == .catPaw, session.libraryID != target.libraryID else { return }
        await app.restoreActiveCatPawRuntimeIfNeeded(for: session.libraryID)
    }

    private func cancelActiveTasks() {
        for task in searchTasks { task.cancel() }
        searchTasks.removeAll()
    }

    private func updateSite(_ id: String, _ mutate: (inout AggregateSearchSite) -> Void) {
        guard let index = sites.firstIndex(where: { $0.id == id }) else { return }
        mutate(&sites[index])
    }

    private func deduplicated(_ items: [MediaItem]) -> [MediaItem] {
        var seen = Set<String>()
        return items.filter { seen.insert($0.id).inserted }
    }
}
