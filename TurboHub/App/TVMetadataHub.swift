import Foundation
import Observation
import SharedCore

/// One library item remembered for the TV poster wall.
struct TVPosterWallEntry: Codable, Hashable, Identifiable {
    var key: String
    var siteKey: String
    var siteName: String?
    var item: MediaItem
    var lastSeenAt: Date
    var category: String? = nil
    var libraryID: UUID? = nil
    var libraryName: String? = nil

    var id: String { key }
}

/// Keeps TMDB artwork and the user's poster overrides on the Apple TV.
///
/// Site data always comes first: an item's own poster, title, year and synopsis are shown as the source
/// provides them. TMDB metadata only fills gaps (missing poster/overview) or replaces a field when the user
/// manually matches a TMDB title or saves a custom poster. Metadata is resolved in the background (a few at
/// a time, cached for 30 days), custom posters are written to `TMDB/overrides.json`, and the poster wall is
/// rebuilt from every item the app has seen. `revision` changes whenever artwork changes, which is what makes
/// SwiftUI repaint the wall live.
@MainActor
@Observable
final class TVMetadataHub {
    let rootURL: URL

    private(set) var cache: [String: TMDBCachedMetadata]
    private(set) var overrides: [String: TMDBOverride]
    private(set) var wallEntries: [String: TVPosterWallEntry]
    private(set) var ratings: [String: TMDBExtraRatings]

    var revision = 0
    var artworkRevision = 0
    var overrideRevision = 0
    var focusedPosterURL: String?
    var isSyncing = false
    var syncDone = 0
    var syncTotal = 0
    var lastSyncError: String?

    @ObservationIgnored private var legacyMatches: [String: TMDBSelection]
    @ObservationIgnored private var queue: [EnrichJob] = []
    @ObservationIgnored private var queuedKeys: Set<String> = []
    @ObservationIgnored private var activeJobs = 0
    @ObservationIgnored private var cachePersistTask: Task<Void, Never>?
    @ObservationIgnored private var wallPersistTask: Task<Void, Never>?
    @ObservationIgnored private var ratingsPersistTask: Task<Void, Never>?
    @ObservationIgnored private let maxConcurrent = 3
    @ObservationIgnored private var cacheGeneration = 0

    private struct EnrichJob {
        let key: String
        let siteKey: String
        let item: MediaItem
        let force: Bool
    }

    init(rootURL: URL = LibraryRepository.defaultRootURL()) {
        self.rootURL = rootURL
        self.cache = TMDBMetadataCache.all(rootURL: rootURL)
        self.overrides = TMDBOverrideStore.all(rootURL: rootURL)
        self.wallEntries = Self.loadWall(rootURL: rootURL)
        self.ratings = Self.loadRatings(rootURL: rootURL)
        self.legacyMatches = TMDBMatchStore.all(rootURL: rootURL)
    }

    // MARK: - Keys & lookups

    func key(siteKey: String, itemID: String) -> String {
        "\(siteKey)|\(itemID)"
    }

    func focusPoster(_ url: String?) {
        if focusedPosterURL != url {
            focusedPosterURL = url
        }
    }

    /// Re-reads TMDB overrides/cache after a cloud restore replaced the files on disk.
    func reloadFromDisk() {
        queue.removeAll()
        queuedKeys.removeAll()
        cacheGeneration &+= 1
        cache = TMDBMetadataCache.all(rootURL: rootURL)
        overrides = TMDBOverrideStore.all(rootURL: rootURL)
        wallEntries = Self.loadWall(rootURL: rootURL)
        ratings = Self.loadRatings(rootURL: rootURL)
        legacyMatches = TMDBMatchStore.all(rootURL: rootURL)
        revision &+= 1
        artworkRevision &+= 1
        overrideRevision &+= 1
    }

    func cached(siteKey: String, itemID: String) -> TMDBCachedMetadata? {
        cache[key(siteKey: siteKey, itemID: itemID)]
    }

    func override(siteKey: String, itemID: String) -> TMDBOverride? {
        overrides[key(siteKey: siteKey, itemID: itemID)]
    }

    func selection(siteKey: String, itemID: String) -> TMDBSelection? {
        let k = key(siteKey: siteKey, itemID: itemID)
        return overrides[k]?.selection ?? legacyMatches[k] ?? cache[k]?.selection
    }

    func hasMatch(siteKey: String, itemID: String) -> Bool {
        cache[key(siteKey: siteKey, itemID: itemID)] != nil
    }

    func isCustomized(siteKey: String, itemID: String) -> Bool {
        let value = overrides[key(siteKey: siteKey, itemID: itemID)]
        return value?.hasCustomArtwork == true
    }

    /// True when the user picked a TMDB match by hand (on this device or saved earlier on the phone).
    /// Only then does TMDB metadata take priority over the site's own poster and text.
    func hasManualSelection(siteKey: String, itemID: String) -> Bool {
        let k = key(siteKey: siteKey, itemID: itemID)
        return overrides[k]?.selection != nil || legacyMatches[k] != nil
    }

    // MARK: - Resolved artwork

    func posterURL(for item: MediaItem, siteKey: String) -> String? {
        let k = key(siteKey: siteKey, itemID: item.id)
        if let custom = nonEmpty(overrides[k]?.posterURL) { return custom }
        if hasManualSelection(siteKey: siteKey, itemID: item.id), let tmdb = nonEmpty(cache[k]?.posterURL) { return tmdb }
        return nonEmpty(item.poster) ?? nonEmpty(cache[k]?.posterURL)
    }

    func backdropURL(for item: MediaItem, siteKey: String) -> String? {
        let k = key(siteKey: siteKey, itemID: item.id)
        if let custom = nonEmpty(overrides[k]?.backdropURL) { return custom }
        if hasManualSelection(siteKey: siteKey, itemID: item.id), let tmdb = nonEmpty(cache[k]?.backdropURL) { return tmdb }
        return nonEmpty(item.poster) ?? nonEmpty(cache[k]?.backdropURL)
    }

    func displayTitle(for item: MediaItem, siteKey: String) -> String {
        let k = key(siteKey: siteKey, itemID: item.id)
        if let custom = nonEmpty(overrides[k]?.title) { return custom }
        if hasManualSelection(siteKey: siteKey, itemID: item.id), let tmdb = nonEmpty(cache[k]?.title) { return tmdb }
        if let original = nonEmpty(item.title) { return original }
        return nonEmpty(cache[k]?.title) ?? item.title
    }

    func displayOverview(for item: MediaItem, siteKey: String) -> String? {
        let k = key(siteKey: siteKey, itemID: item.id)
        if let custom = nonEmpty(overrides[k]?.overview) { return custom }
        if hasManualSelection(siteKey: siteKey, itemID: item.id), let tmdb = nonEmpty(cache[k]?.overview) { return tmdb }
        return nonEmpty(item.content) ?? nonEmpty(cache[k]?.overview)
    }

    func displayYear(for item: MediaItem, siteKey: String) -> String? {
        let k = key(siteKey: siteKey, itemID: item.id)
        if hasManualSelection(siteKey: siteKey, itemID: item.id), let tmdb = nonEmpty(cache[k]?.year) { return tmdb }
        return nonEmpty(item.year) ?? nonEmpty(cache[k]?.year)
    }

    func displayRating(for item: MediaItem, siteKey: String) -> Double? {
        let value = cache[key(siteKey: siteKey, itemID: item.id)]?.rating
        guard let value, value > 0 else { return nil }
        return value
    }

    func displayGenres(for item: MediaItem, siteKey: String) -> [String] {
        cache[key(siteKey: siteKey, itemID: item.id)]?.genres ?? []
    }

    func displayLogoURL(for item: MediaItem, siteKey: String) -> String? {
        let k = key(siteKey: siteKey, itemID: item.id)
        // The site's own title text wins unless the user matched TMDB by hand or the site title is missing.
        guard hasManualSelection(siteKey: siteKey, itemID: item.id) || nonEmpty(item.title) == nil else { return nil }
        return nonEmpty(cache[k]?.logoURL)
    }

    func displayCategory(for entry: TVPosterWallEntry) -> String? {
        nonEmpty(entry.category) ?? nonEmpty(entry.item.typeName) ?? nonEmpty(entry.siteName)
    }

    func displayRemarks(for item: MediaItem) -> String? {
        nonEmpty(item.remarks)
    }

    func artworkCandidates(siteKey: String, itemID: String) -> (posters: [String], backdrops: [String]) {
        guard let cached = cache[key(siteKey: siteKey, itemID: itemID)] else { return ([], []) }
        return (cached.posterCandidates, cached.backdropCandidates)
    }

    func ratings(for siteKey: String, itemID: String) -> TMDBExtraRatings? {
        ratings[key(siteKey: siteKey, itemID: itemID)]
    }

    /// Fetches 豆瓣 / IMDb / 烂番茄 ratings best-effort. Missing platforms simply stay hidden.
    func refreshRatings(item: MediaItem, siteKey: String, originalTitle: String?, imdbID: String?) async {
        let k = key(siteKey: siteKey, itemID: item.id)
        let existing = ratings[k]
        let resolvedIMDb = imdbID ?? cache[k]?.imdbID
        if let existing, Date().timeIntervalSince(existing.updatedAt) < 60 * 60 * 24 * 7 {
            let complete = existing.douban != nil && existing.imdb != nil && existing.rottentomatoes != nil
            let hasNewIMDb = existing.imdb == nil && resolvedIMDb != nil
            if complete || !hasNewIMDb { return }
        }
        let fetched = await TMDBRatingsFetcher.fetch(
            title: item.title,
            originalTitle: originalTitle ?? cache[k]?.originalTitle,
            year: item.year ?? cache[k]?.year,
            imdbID: resolvedIMDb
        )
        ratings[k] = TMDBExtraRatings(
            douban: fetched.douban ?? existing?.douban,
            imdb: fetched.imdb ?? existing?.imdb,
            rottentomatoes: fetched.rottentomatoes ?? existing?.rottentomatoes
        )
        scheduleRatingsPersist()
        revision &+= 1
    }

    var cachedCount: Int { cache.count }
    var overriddenCount: Int { overrides.values.filter(\.hasCustomArtwork).count }
    var wallCount: Int { wallEntries.count }

    // MARK: - Tracking items

    /// Remembers every item the user sees and starts resolving its TMDB poster in the background.
    func register(items: [MediaItem], siteKey: String, siteName: String?, category: String? = nil, libraryID: UUID? = nil, libraryName: String? = nil) {
        guard !items.isEmpty else { return }
        var changed = false
        let now = Date()
        let normalizedCategory = nonEmpty(category)
        for item in items where !item.isConfigCenterEntry {
            let k = key(siteKey: siteKey, itemID: item.id)
            if var entry = wallEntries[k] {
                var dirty = false
                if entry.item != item || entry.siteName != siteName || entry.siteKey != siteKey {
                    entry.item = item
                    entry.siteKey = siteKey
                    entry.siteName = siteName
                    dirty = true
                }
                if let normalizedCategory, entry.category != normalizedCategory {
                    entry.category = normalizedCategory
                    dirty = true
                }
                if let libraryID, entry.libraryID != libraryID {
                    entry.libraryID = libraryID
                    dirty = true
                }
                if let libraryName, entry.libraryName != libraryName {
                    entry.libraryName = libraryName
                    dirty = true
                }
                entry.lastSeenAt = now
                wallEntries[k] = entry
                if dirty { changed = true }
            } else {
                wallEntries[k] = TVPosterWallEntry(
                    key: k,
                    siteKey: siteKey,
                    siteName: siteName,
                    item: item,
                    lastSeenAt: now,
                    category: normalizedCategory,
                    libraryID: libraryID,
                    libraryName: libraryName
                )
                changed = true
            }
        }
        if wallEntries.count > 800 {
            let overflow = wallEntries.values.sorted { $0.lastSeenAt < $1.lastSeenAt }.prefix(wallEntries.count - 800)
            for entry in overflow { wallEntries.removeValue(forKey: entry.key) }
            changed = true
        }
        if changed {
            scheduleWallPersist()
            revision &+= 1
        }
        enrich(items: items, siteKey: siteKey, force: false)
    }

    func register(item: MediaItem, siteKey: String, siteName: String?, category: String? = nil, libraryID: UUID? = nil, libraryName: String? = nil) {
        register(items: [item], siteKey: siteKey, siteName: siteName, category: category, libraryID: libraryID, libraryName: libraryName)
    }

    // MARK: - Background metadata

    /// Force-refreshes every remembered item (the "刷新海报数据" action on the wall and metadata screen).
    func refreshAll() {
        guard TMDBService.hasAPIKey else {
            lastSyncError = "还没有填写 TMDB API Key"
            return
        }
        syncDone = 0
        syncTotal = 0
        let entries = wallEntries.values.sorted { $0.lastSeenAt > $1.lastSeenAt }.prefix(400)
        for entry in entries {
            enqueue(item: entry.item, siteKey: entry.siteKey, force: true, resetProgress: false)
        }
        if syncTotal == 0 {
            syncTotal = queue.count + activeJobs
        }
    }

    func refresh(item: MediaItem, siteKey: String) {
        enqueue(item: item, siteKey: siteKey, force: true, resetProgress: false)
    }

    func clearCache() {
        cachePersistTask?.cancel()
        cacheGeneration &+= 1
        cache.removeAll()
        TMDBMetadataCache.clearAll(rootURL: rootURL)
        revision &+= 1
        artworkRevision &+= 1
    }

    /// Clears every cache this hub owns: TMDB metadata cache, ratings, the poster wall collection and
    /// downloaded poster images. Custom posters, custom titles and manual matches are user data and stay.
    func clearAllCaches() {
        queue.removeAll()
        queuedKeys.removeAll()
        cachePersistTask?.cancel()
        wallPersistTask?.cancel()
        ratingsPersistTask?.cancel()
        cacheGeneration &+= 1
        cache.removeAll()
        wallEntries.removeAll()
        ratings.removeAll()
        TMDBMetadataCache.clearAll(rootURL: rootURL)
        Self.remove(Self.wallFileURL(rootURL: rootURL))
        Self.remove(Self.ratingsFileURL(rootURL: rootURL))
        URLCache.shared.removeAllCachedResponses()
        lastSyncError = nil
        syncDone = 0
        syncTotal = 0
        revision &+= 1
        artworkRevision &+= 1
    }

    private static func remove(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
    }

    func clearOverrides() {
        overrides.removeAll()
        TMDBOverrideStore.clearAll(rootURL: rootURL)
        revision &+= 1
        artworkRevision &+= 1
    }

    private func enrich(items: [MediaItem], siteKey: String, force: Bool) {
        guard TMDBService.hasAPIKey else { return }
        for item in items where !item.isConfigCenterEntry {
            enqueue(item: item, siteKey: siteKey, force: force, resetProgress: false)
        }
    }

    private func enqueue(item: MediaItem, siteKey: String, force: Bool, resetProgress: Bool) {
        let k = key(siteKey: siteKey, itemID: item.id)
        if !force, let cached = cache[k], TMDBMetadataCache.isFresh(cached), cached.selection.id > 0 {
            return
        }
        if queuedKeys.contains(k) { return }
        queuedKeys.insert(k)
        queue.append(EnrichJob(key: k, siteKey: siteKey, item: item, force: force))
        if resetProgress {
            syncDone = 0
            syncTotal = queue.count + activeJobs
        } else {
            syncTotal = max(syncTotal, syncDone + queue.count + activeJobs)
        }
        pump()
    }

    private func pump() {
        guard TMDBService.hasAPIKey else { return }
        while activeJobs < maxConcurrent, !queue.isEmpty {
            let job = queue.removeFirst()
            activeJobs += 1
            isSyncing = true
            Task { [weak self] in
                await self?.process(job)
            }
        }
        if activeJobs == 0 && queue.isEmpty {
            isSyncing = false
            syncDone = syncTotal
        }
    }

    private func process(_ job: EnrichJob) async {
        defer {
            activeJobs -= 1
            queuedKeys.remove(job.key)
            syncDone += 1
            if activeJobs == 0 && queue.isEmpty {
                isSyncing = false
                syncDone = syncTotal
            }
            pump()
        }
        if !job.force, let cached = cache[job.key], TMDBMetadataCache.isFresh(cached), cached.selection.id > 0 {
            return
        }
        let selection = overrides[job.key]?.selection
            ?? legacyMatches[job.key]
            ?? cache[job.key]?.selection
        let preferTV = isLikelySeries(item: job.item)
        let generation = cacheGeneration
        guard let metadata = await TMDBService.resolveSummaryMetadata(
            title: job.item.title,
            year: job.item.year,
            preferTV: preferTV,
            selection: selection
        ) else {
            return
        }
        guard generation == cacheGeneration else { return }
        cache[job.key] = metadata
        scheduleCachePersist()
        lastSyncError = nil
        revision &+= 1
    }

    private func isLikelySeries(item: MediaItem) -> Bool {
        if item.typeName?.contains("剧") == true || item.typeName?.lowercased().contains("tv") == true { return true }
        if item.title.contains("季") || item.title.contains("集") { return true }
        if let remarks = item.remarks, remarks.contains("集") || remarks.contains("全") { return true }
        return false
    }

    // MARK: - Manual overrides

    /// Saves a manual match or custom artwork and immediately repaints every poster using it.
    func updateOverride(siteKey: String, itemID: String, mutate: (inout TMDBOverride) -> Void) {
        let k = key(siteKey: siteKey, itemID: itemID)
        var value = overrides[k] ?? TMDBOverride()
        mutate(&value)
        value.updatedAt = Date()
        if value.isEmpty {
            overrides.removeValue(forKey: k)
            TMDBOverrideStore.clear(rootURL: rootURL, siteKey: siteKey, itemID: itemID)
        } else {
            overrides[k] = value
            TMDBOverrideStore.save(value, rootURL: rootURL, siteKey: siteKey, itemID: itemID)
        }
        artworkRevision &+= 1
        overrideRevision &+= 1
        revision &+= 1
    }

    func clearOverride(siteKey: String, itemID: String) {
        let k = key(siteKey: siteKey, itemID: itemID)
        overrides.removeValue(forKey: k)
        TMDBOverrideStore.clear(rootURL: rootURL, siteKey: siteKey, itemID: itemID)
        legacyMatches.removeValue(forKey: k)
        TMDBMatchStore.clear(rootURL: rootURL, siteKey: siteKey, itemID: itemID)
        artworkRevision &+= 1
        overrideRevision &+= 1
        revision &+= 1
    }

    /// Stores the details the editor just fetched, so the grid and the detail page share one poster immediately.
    func importDetails(_ details: TMDBDetails, item: MediaItem, siteKey: String, manualSelection: Bool) {
        let k = key(siteKey: siteKey, itemID: item.id)
        cache[k] = TMDBService.summaryMetadata(from: details)
        if manualSelection {
            var value = overrides[k] ?? TMDBOverride()
            value.selection = details.selection
            value.updatedAt = Date()
            overrides[k] = value
            TMDBOverrideStore.save(value, rootURL: rootURL, siteKey: siteKey, itemID: item.id)
            legacyMatches[k] = details.selection
            TMDBMatchStore.save(details.selection, rootURL: rootURL, siteKey: siteKey, itemID: item.id)
        }
        if let entry = wallEntries[k] {
            var updated = entry
            updated.item = item
            updated.lastSeenAt = Date()
            wallEntries[k] = updated
            scheduleWallPersist()
        }
        scheduleCachePersist()
        artworkRevision &+= 1
        if manualSelection { overrideRevision &+= 1 }
        revision &+= 1
    }

    func clearSelection(siteKey: String, itemID: String, refresh: Bool = true) {
        let k = key(siteKey: siteKey, itemID: itemID)
        legacyMatches.removeValue(forKey: k)
        TMDBMatchStore.clear(rootURL: rootURL, siteKey: siteKey, itemID: itemID)
        var value = overrides[k] ?? TMDBOverride()
        value.selection = nil
        value.updatedAt = Date()
        if value.isEmpty {
            overrides.removeValue(forKey: k)
            TMDBOverrideStore.clear(rootURL: rootURL, siteKey: siteKey, itemID: itemID)
        } else {
            overrides[k] = value
            TMDBOverrideStore.save(value, rootURL: rootURL, siteKey: siteKey, itemID: itemID)
        }
        cache.removeValue(forKey: k)
        scheduleCachePersist()
        artworkRevision &+= 1
        overrideRevision &+= 1
        revision &+= 1
        if refresh, let item = wallEntries[k]?.item {
            self.refresh(item: item, siteKey: siteKey)
        }
    }

    // MARK: - Persistence

    private func scheduleCachePersist() {
        cachePersistTask?.cancel()
        cachePersistTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled, let self else { return }
            TMDBMetadataCache.write(self.cache, rootURL: self.rootURL)
        }
    }

    private func scheduleWallPersist() {
        wallPersistTask?.cancel()
        wallPersistTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled, let self else { return }
            Self.saveWall(self.wallEntries, rootURL: self.rootURL)
        }
    }

    private static func wallFileURL(rootURL: URL) -> URL {
        rootURL.appendingPathComponent("TMDB", isDirectory: true).appendingPathComponent("wall.json")
    }

    private static func ratingsFileURL(rootURL: URL) -> URL {
        rootURL.appendingPathComponent("TMDB", isDirectory: true).appendingPathComponent("ratings.json")
    }

    private func scheduleRatingsPersist() {
        ratingsPersistTask?.cancel()
        ratingsPersistTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled, let self else { return }
            let url = Self.ratingsFileURL(rootURL: self.rootURL)
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let data = try? JSONEncoder().encode(self.ratings) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    private static func loadRatings(rootURL: URL) -> [String: TMDBExtraRatings] {
        guard let data = try? Data(contentsOf: ratingsFileURL(rootURL: rootURL)),
              let dict = try? JSONDecoder().decode([String: TMDBExtraRatings].self, from: data) else { return [:] }
        return dict
    }

    private static func loadWall(rootURL: URL) -> [String: TVPosterWallEntry] {
        guard let data = try? Data(contentsOf: wallFileURL(rootURL: rootURL)),
              let dict = try? JSONDecoder().decode([String: TVPosterWallEntry].self, from: data) else { return [:] }
        return dict
    }

    private static func saveWall(_ entries: [String: TVPosterWallEntry], rootURL: URL) {
        let url = wallFileURL(rootURL: rootURL)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(entries) {
            try? data.write(to: url, options: .atomic)
        }
    }

    private func nonEmpty(_ value: String?) -> String? {
        guard let text = value?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }
}
