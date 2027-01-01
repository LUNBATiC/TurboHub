import Foundation
import Observation
import SharedCore

@MainActor
@Observable
final class ActiveSession {
    let libraryID: UUID
    let client: OpenAPIClient
    var library: MediaLibrary
    var config: OpenConfig
    var runtimePort: Int?
    var selectedSiteID: String?

    // Browse state
    var home: HomeFeed?
    var selectedCategoryID: String?
    var selectedFilters: [String: String] = [:]
    var items: [MediaItem] = []
    var currentPage = 1
    var pageCount = 1
    var total: Int?
    var isLoading = false
    var isLoadingMore = false
    var loadError: SourceFailure?
    var loadMoreError: SourceFailure?
    var hasLoadedSite = false
    var isResolvingConfigCenter = false

    // Search state
    var searchQuery = ""
    var submittedQuery = ""
    var searchItems: [MediaItem] = []
    var searchPage = 1
    var searchPageCount = 1
    var searchTotal: Int?
    var searchLoading = false
    var searchLoadingMore = false
    var searchError: SourceFailure?
    var searchLoadMoreError: SourceFailure?
    var hasSearched = false

    private var siteGeneration = 0
    private var searchGeneration = 0

    init(libraryID: UUID, library: MediaLibrary, client: OpenAPIClient, config: OpenConfig, runtimePort: Int? = nil, selectedSiteID: String?) {
        self.libraryID = libraryID
        self.library = library
        self.client = client
        self.config = config
        self.runtimePort = runtimePort
        self.selectedSiteID = selectedSiteID
    }

    // MARK: - Derived

    var sites: [OpenSite] { config.videoSites }
    var selectedSite: OpenSite? { sites.first { $0.id == selectedSiteID } }
    var selectedSiteName: String { selectedSite?.name ?? "未选择站点" }
    var selectedCategory: MediaCategory? {
        guard let selectedCategoryID else { return nil }
        return home?.categories.first { $0.id == selectedCategoryID }
    }
    var filterGroups: [FilterGroup] {
        guard let selectedCategoryID else { return [] }
        return home?.filtersByCategory[selectedCategoryID] ?? []
    }
    var sectionTitle: String {
        if let selectedCategory { return selectedCategory.name }
        return hasLoadedSite ? "推荐" : "正在读取"
    }
    var loadingTitle: String {
        if let selectedCategory { return selectedCategory.name }
        return "站点内容"
    }
    var totalCount: Int { total ?? items.count }
    var hasMore: Bool { selectedCategoryID != nil && currentPage < pageCount }
    var posterOrigin: String? {
        if let runtimePort { return "http://127.0.0.1:\(runtimePort)" }
        return library.endpoint?.baseURL
    }
    var websiteURL: URL? {
        if let runtimePort { return URL(string: "http://127.0.0.1:\(runtimePort)/website") }
        return nil
    }
    var hasActiveFilters: Bool { !selectedFilters.isEmpty }

    static func defaultSite(in config: OpenConfig, preferredKey: String?) -> OpenSite? {
        if let preferredKey, let match = config.videoSites.first(where: { $0.key == preferredKey }) {
            return match
        }
        let candidates = config.videoSites.filter { $0.searchable && !$0.isConfigCenter }
        if candidates.isEmpty {
            return config.videoSites.first { !$0.isConfigCenter } ?? config.videoSites.first
        }
        // Prefer share/cloud-directory sites that are normally browsable without extra login; fall back to config order.
        func score(_ site: OpenSite) -> Int {
            let name = site.name.lowercased()
            let key = site.key.lowercased()
            var value = 0
            if name.contains("分享") { value += 6 }
            if key.contains("share") { value += 4 }
            if name.contains("原盘") { value += 3 }
            if name.contains("大包") { value += 2 }
            if name.contains("4k") { value += 1 }
            if name.contains("蓝光") { value += 1 }
            if site.isIndex { value -= 2 }
            return value
        }
        var best: OpenSite?
        var bestScore = Int.min
        for site in candidates {
            let value = score(site)
            if value > bestScore {
                best = site
                bestScore = value
            }
        }
        return best ?? candidates.first
    }

    // MARK: - Site loading

    func resetForNewSite(_ site: OpenSite) {
        selectedSiteID = site.id
        siteGeneration += 1
        home = nil
        selectedCategoryID = nil
        selectedFilters = [:]
        items = []
        currentPage = 1
        pageCount = 1
        total = nil
        loadError = nil
        loadMoreError = nil
        hasLoadedSite = false
        isLoading = false
        isLoadingMore = false
        resetSearchState()
    }

    func loadSelectedSite() async {
        guard let site = selectedSite else {
            loadError = SourceFailure(kind: .protocolViolation, title: "没有可用站点", message: "该媒体库的配置里没有视频站点，请检查来源或在设置中更新")
            hasLoadedSite = true
            return
        }
        siteGeneration += 1
        let generation = siteGeneration
        isLoading = true
        isLoadingMore = false
        loadError = nil
        loadMoreError = nil
        hasLoadedSite = false
        home = nil
        selectedCategoryID = nil
        selectedFilters = [:]
        items = []
        currentPage = 1
        pageCount = 1
        total = nil
        resetSearchState()

        do {
            let feed = try await client.home(site: site)
            guard generation == siteGeneration else { return }
            home = feed
            if let first = feed.categories.first {
                selectedCategoryID = first.id
                selectedFilters = [:]
                isLoading = false
                await fetchCategoryPage(1, append: false, generation: generation)
                guard generation == siteGeneration else { return }
                if items.isEmpty, !feed.items.isEmpty {
                    // The site returned home content but its first category is empty: show the home list instead.
                    selectedCategoryID = nil
                    items = feed.items
                    total = feed.items.count
                    currentPage = 1
                    pageCount = 1
                    loadError = nil
                }
            } else {
                items = feed.items
                total = feed.items.count
                pageCount = 1
                currentPage = 1
                isLoading = false
            }
            guard generation == siteGeneration else { return }
            hasLoadedSite = true
        } catch let failure as SourceFailure {
            guard generation == siteGeneration else { return }
            isLoading = false
            loadError = failure
            hasLoadedSite = true
        } catch {
            guard generation == siteGeneration else { return }
            isLoading = false
            loadError = SourceFailure(kind: .transport, title: "读取首页失败", message: error.readableMessage, retryable: true)
            hasLoadedSite = true
        }
    }

    func selectCategory(_ category: MediaCategory) async {
        guard selectedCategoryID != category.id else { return }
        selectedCategoryID = category.id
        selectedFilters = [:]
        siteGeneration += 1
        let generation = siteGeneration
        items = []
        currentPage = 1
        pageCount = 1
        total = nil
        loadError = nil
        loadMoreError = nil
        hasLoadedSite = true
        await fetchCategoryPage(1, append: false, generation: generation)
    }

    /// Shows the optional `list` returned alongside the home classes, matching Momo's "推荐" section.
    func showHomeFeatured() async {
        guard let feed = home, !feed.items.isEmpty else { return }
        siteGeneration += 1
        selectedCategoryID = nil
        selectedFilters = [:]
        items = feed.items
        total = feed.items.count
        currentPage = 1
        pageCount = 1
        loadError = nil
        loadMoreError = nil
        isLoading = false
        isLoadingMore = false
        hasLoadedSite = true
    }

    func clearAllFilters() async {
        guard !selectedFilters.isEmpty else { return }
        selectedFilters = [:]
        guard selectedCategoryID != nil else { return }
        siteGeneration += 1
        let generation = siteGeneration
        items = []
        currentPage = 1
        pageCount = 1
        total = nil
        loadError = nil
        loadMoreError = nil
        hasLoadedSite = true
        await fetchCategoryPage(1, append: false, generation: generation)
    }

    func setFilter(key: String, value: String) async {
        if value.isEmpty {
            selectedFilters.removeValue(forKey: key)
        } else {
            selectedFilters[key] = value
        }
        guard selectedCategoryID != nil else { return }
        siteGeneration += 1
        let generation = siteGeneration
        items = []
        currentPage = 1
        pageCount = 1
        total = nil
        loadError = nil
        loadMoreError = nil
        hasLoadedSite = true
        await fetchCategoryPage(1, append: false, generation: generation)
    }

    func refreshCurrent() async {
        if selectedCategoryID != nil {
            siteGeneration += 1
            let generation = siteGeneration
            loadError = nil
            loadMoreError = nil
            hasLoadedSite = true
            await fetchCategoryPage(1, append: false, generation: generation)
        } else {
            await loadSelectedSite()
        }
    }

    func loadMore() async {
        guard selectedCategoryID != nil, !isLoading, !isLoadingMore, currentPage < pageCount, loadError == nil else { return }
        let generation = siteGeneration
        await fetchCategoryPage(currentPage + 1, append: true, generation: generation)
    }

    private func fetchCategoryPage(_ page: Int, append: Bool, generation: Int) async {
        guard let site = selectedSite, let categoryID = selectedCategoryID else { return }
        if append {
            isLoadingMore = true
            loadMoreError = nil
        } else {
            isLoading = true
            loadError = nil
            loadMoreError = nil
        }
        do {
            let result = try await client.category(site: site, categoryID: categoryID, page: page, filters: selectedFilters)
            guard generation == siteGeneration else { return }
            if append {
                var seen = Set(items.map(\.id))
                let fresh = result.items.filter { seen.insert($0.id).inserted }
                items.append(contentsOf: fresh)
            } else {
                var seen = Set<String>()
                items = result.items.filter { seen.insert($0.id).inserted }
            }
            currentPage = max(page, result.page)
            pageCount = max(currentPage, result.pageCount)
            if let serverTotal = result.total {
                total = serverTotal
            } else {
                total = items.count
            }
        } catch let failure as SourceFailure {
            guard generation == siteGeneration else { return }
            if append { loadMoreError = failure } else { loadError = failure }
        } catch {
            guard generation == siteGeneration else { return }
            let failure = SourceFailure(kind: .transport, title: "读取分类失败", message: error.readableMessage, retryable: true)
            if append { loadMoreError = failure } else { loadError = failure }
        }
        if generation == siteGeneration {
            if append { isLoadingMore = false } else { isLoading = false }
        }
    }

    /// Removes a cached config-center item when the caller knows the local website address.
    func isConfigCenter(_ item: MediaItem) -> Bool {
        item.isConfigCenterEntry
    }

    // MARK: - Search

    private func resetSearchState() {
        searchGeneration += 1
        searchQuery = ""
        submittedQuery = ""
        searchItems = []
        searchPage = 1
        searchPageCount = 1
        searchTotal = nil
        searchLoading = false
        searchLoadingMore = false
        searchError = nil
        searchLoadMoreError = nil
        hasSearched = false
    }

    func submitSearch(_ raw: String) async {
        let keyword = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        searchQuery = keyword
        searchGeneration += 1
        let generation = searchGeneration
        searchItems = []
        searchPage = 1
        searchPageCount = 1
        searchTotal = nil
        searchError = nil
        searchLoadMoreError = nil
        searchLoadingMore = false
        guard !keyword.isEmpty else {
            submittedQuery = ""
            hasSearched = false
            searchLoading = false
            return
        }
        submittedQuery = keyword
        hasSearched = true
        guard let site = selectedSite else {
            searchError = SourceFailure(kind: .protocolViolation, title: "没有可用站点", message: "请先选择一个站点")
            return
        }
        guard site.searchable else {
            searchError = SourceFailure(kind: .unsupported, title: "当前站点不支持搜索", message: "站点“\(site.name)”没有开启搜索。请点击上方的站点名称，换一个支持搜索的站点。")
            return
        }
        searchLoading = true
        do {
            let page = try await client.search(site: site, query: keyword, page: 1, quick: false)
            guard generation == searchGeneration else { return }
            searchItems = page.items
            searchPage = max(1, page.page)
            searchPageCount = max(searchPage, page.pageCount)
            searchTotal = page.total ?? page.items.count
            searchLoading = false
        } catch let failure as SourceFailure {
            guard generation == searchGeneration else { return }
            searchError = failure
            searchLoading = false
        } catch {
            guard generation == searchGeneration else { return }
            searchError = SourceFailure(kind: .transport, title: "搜索失败", message: error.readableMessage, retryable: true)
            searchLoading = false
        }
    }

    func loadMoreSearch() async {
        guard !searchLoading, !searchLoadingMore, !submittedQuery.isEmpty, searchPage < searchPageCount, let site = selectedSite, site.searchable else { return }
        let generation = searchGeneration
        searchLoadingMore = true
        searchLoadMoreError = nil
        do {
            let page = try await client.search(site: site, query: submittedQuery, page: searchPage + 1, quick: false)
            guard generation == searchGeneration else { return }
            var seen = Set(searchItems.map(\.id))
            searchItems.append(contentsOf: page.items.filter { seen.insert($0.id).inserted })
            searchPage = max(searchPage + 1, page.page)
            searchPageCount = max(searchPage, page.pageCount)
            if let total = page.total { searchTotal = total }
        } catch let failure as SourceFailure {
            guard generation == searchGeneration else { return }
            searchLoadMoreError = failure
        } catch {
            guard generation == searchGeneration else { return }
            searchLoadMoreError = SourceFailure(kind: .transport, title: "加载更多失败", message: error.readableMessage, retryable: true)
        }
        if generation == searchGeneration { searchLoadingMore = false }
    }

    func clearSearch() {
        searchGeneration += 1
        searchQuery = ""
        submittedQuery = ""
        searchItems = []
        searchPage = 1
        searchPageCount = 1
        searchTotal = nil
        searchError = nil
        searchLoadMoreError = nil
        searchLoading = false
        searchLoadingMore = false
        hasSearched = false
    }
}
