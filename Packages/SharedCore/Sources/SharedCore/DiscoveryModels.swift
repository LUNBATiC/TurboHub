import Foundation

public struct LibraryMetadata: Codable, Hashable, Sendable {
    public var name: String?
    public var emoji: String?
    public var iconURL: String?

    public init(name: String? = nil, emoji: String? = nil, iconURL: String? = nil) {
        self.name = name
        self.emoji = emoji
        self.iconURL = iconURL
    }

    public var isEmpty: Bool {
        (name?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) &&
            (emoji?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) &&
            (iconURL?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }
}

public struct OpenSite: Codable, Hashable, Identifiable, Sendable {
    public var key: String
    public var name: String
    public var api: String
    public var type: Int
    public var searchable: Bool
    public var quickSearch: Bool
    public var filterable: Bool
    public var isIndex: Bool
    public var raw: [String: JSONValue]?

    public init(
        key: String,
        name: String,
        api: String,
        type: Int = 3,
        searchable: Bool = true,
        quickSearch: Bool = false,
        filterable: Bool = false,
        isIndex: Bool = false,
        raw: [String: JSONValue]? = nil
    ) {
        self.key = key
        self.name = name
        self.api = api
        self.type = type
        self.searchable = searchable
        self.quickSearch = quickSearch
        self.filterable = filterable
        self.isIndex = isIndex
        self.raw = raw
    }

    public var id: String { key + "|" + api }

    public var isConfigCenter: Bool {
        let loweredKey = key.lowercased()
        return loweredKey.contains("baseset") || loweredKey.contains("configcenter") ||
            name.contains("配置") || name.contains("设置中心")
    }

    public var isSearchable: Bool { searchable }

    private enum CodingKeys: String, CodingKey {
        case key, name, api, type, searchable, quickSearch, filterable, isIndex, raw
    }
}

public struct OpenConfig: Codable, Hashable, Sendable {
    public var videoSites: [OpenSite]
    public var allSiteCount: Int
    public var metadata: LibraryMetadata?
    public var rawSectionNames: [String]

    public init(videoSites: [OpenSite], allSiteCount: Int, metadata: LibraryMetadata? = nil, rawSectionNames: [String] = ["video"]) {
        self.videoSites = videoSites
        self.allSiteCount = allSiteCount
        self.metadata = metadata
        self.rawSectionNames = rawSectionNames
    }

    public var searchableSites: [OpenSite] { videoSites.filter(\.searchable) }
}

public struct MediaCategory: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

public struct FilterOption: Codable, Hashable, Identifiable, Sendable {
    public var value: String
    public var label: String
    public var id: String { value + "|" + label }

    public init(value: String, label: String) {
        self.value = value
        self.label = label
    }
}

public struct FilterGroup: Codable, Hashable, Identifiable, Sendable {
    public var key: String
    public var name: String
    public var options: [FilterOption]
    public var id: String { key }

    public init(key: String, name: String, options: [FilterOption]) {
        self.key = key
        self.name = name
        self.options = options
    }
}

public struct MediaItem: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var poster: String?
    public var remarks: String?
    public var year: String?
    public var area: String?
    public var typeName: String?
    public var actor: String?
    public var director: String?
    public var content: String?
    public var tag: String?

    public init(
        id: String,
        title: String,
        poster: String? = nil,
        remarks: String? = nil,
        year: String? = nil,
        area: String? = nil,
        typeName: String? = nil,
        actor: String? = nil,
        director: String? = nil,
        content: String? = nil,
        tag: String? = nil
    ) {
        self.id = id
        self.title = title
        self.poster = poster
        self.remarks = remarks
        self.year = year
        self.area = area
        self.typeName = typeName
        self.actor = actor
        self.director = director
        self.content = content
        self.tag = tag
    }

    public var isConfigCenterEntry: Bool {
        id == "config-center" || tag?.lowercased() == "config-center" ||
            title.contains("配置中心") || title.contains("扫码配置")
    }
}

public struct HomeFeed: Codable, Hashable, Sendable {
    public var categories: [MediaCategory]
    public var filtersByCategory: [String: [FilterGroup]]
    public var items: [MediaItem]

    public init(categories: [MediaCategory] = [], filtersByCategory: [String: [FilterGroup]] = [:], items: [MediaItem] = []) {
        self.categories = categories
        self.filtersByCategory = filtersByCategory
        self.items = items
    }
}

public struct MediaPage: Codable, Hashable, Sendable {
    public var page: Int
    public var pageCount: Int
    public var total: Int?
    public var limit: Int?
    public var items: [MediaItem]

    public init(page: Int = 1, pageCount: Int = 1, total: Int? = nil, limit: Int? = nil, items: [MediaItem] = []) {
        self.page = page
        self.pageCount = pageCount
        self.total = total
        self.limit = limit
        self.items = items
    }

    public var hasMore: Bool { page < pageCount }
}

public struct Episode: Codable, Hashable, Identifiable, Sendable {
    public var name: String
    public var episodeID: String
    public var id: String { name + "|" + episodeID }

    public init(name: String, episodeID: String) {
        self.name = name
        self.episodeID = episodeID
    }
}

public struct PlayLine: Codable, Hashable, Identifiable, Sendable {
    public var index: Int
    public var flag: String
    public var name: String
    public var episodes: [Episode]

    public var id: String { "\(index)|\(flag)" }

    public init(index: Int, flag: String, name: String, episodes: [Episode]) {
        self.index = index
        self.flag = flag
        self.name = name
        self.episodes = episodes
    }
}

public struct MediaDetail: Codable, Hashable, Sendable {
    public var item: MediaItem
    public var lines: [PlayLine]
    public var configCenterURL: String?
    public var hasPlayableLines: Bool { !lines.isEmpty }

    public init(item: MediaItem, lines: [PlayLine] = [], configCenterURL: String? = nil) {
        self.item = item
        self.lines = lines
        self.configCenterURL = configCenterURL
    }
}

public struct PlayOption: Codable, Hashable, Identifiable, Sendable {
    public var name: String
    public var url: String
    public var id: String { name + "|" + url }

    public init(name: String, url: String) {
        self.name = name
        self.url = url
    }
}

public struct PlayResolution: Codable, Hashable, Sendable {
    public var parse: Int
    public var options: [PlayOption]
    public var headers: [String: String]
    public var isWebPage: Bool
    public var format: String?

    public init(parse: Int = 0, options: [PlayOption], headers: [String: String] = [:], isWebPage: Bool = false, format: String? = nil) {
        self.parse = parse
        self.options = options
        self.headers = headers
        self.isWebPage = isWebPage
        self.format = format
    }

    public var primaryOption: PlayOption? { options.first }
}

public enum FavoriteScope: String, Codable, Hashable, Sendable {
    case title
    case line
    case episode
}

public struct MediaFavorite: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var libraryID: UUID
    public var libraryName: String
    public var siteKey: String
    public var siteName: String
    public var itemID: String
    public var itemTitle: String
    public var posterURL: String?
    public var remarks: String?
    public var scope: FavoriteScope
    public var lineFlag: String?
    public var lineName: String?
    public var episodeID: String?
    public var episodeName: String?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        libraryID: UUID,
        libraryName: String,
        siteKey: String,
        siteName: String,
        itemID: String,
        itemTitle: String,
        posterURL: String? = nil,
        remarks: String? = nil,
        scope: FavoriteScope,
        lineFlag: String? = nil,
        lineName: String? = nil,
        episodeID: String? = nil,
        episodeName: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.libraryID = libraryID
        self.libraryName = libraryName
        self.siteKey = siteKey
        self.siteName = siteName
        self.itemID = itemID
        self.itemTitle = itemTitle
        self.posterURL = posterURL
        self.remarks = remarks
        self.scope = scope
        self.lineFlag = lineFlag
        self.lineName = lineName
        self.episodeID = episodeID
        self.episodeName = episodeName
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var scopeLabel: String {
        switch scope {
        case .title: return "整部影片"
        case .line: return lineName.map { "线路 · \($0)" } ?? "指定线路"
        case .episode:
            let ep = episodeName ?? "指定剧集"
            return lineName.map { "\(ep) · \($0)" } ?? ep
        }
    }
}

public struct MediaCollectionItem: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var libraryID: UUID
    public var libraryName: String
    public var siteKey: String
    public var siteName: String
    public var itemID: String
    public var itemTitle: String
    public var posterURL: String?
    public var posterOrigin: String?
    public var remarks: String?
    public var year: String?
    public var addedAt: Date

    public init(
        id: UUID = UUID(),
        libraryID: UUID,
        libraryName: String,
        siteKey: String,
        siteName: String,
        itemID: String,
        itemTitle: String,
        posterURL: String? = nil,
        posterOrigin: String? = nil,
        remarks: String? = nil,
        year: String? = nil,
        addedAt: Date = Date()
    ) {
        self.id = id
        self.libraryID = libraryID
        self.libraryName = libraryName
        self.siteKey = siteKey
        self.siteName = siteName
        self.itemID = itemID
        self.itemTitle = itemTitle
        self.posterURL = posterURL
        self.posterOrigin = posterOrigin
        self.remarks = remarks
        self.year = year
        self.addedAt = addedAt
    }

    public var mediaItem: MediaItem {
        MediaItem(id: itemID, title: itemTitle, poster: posterURL, remarks: remarks, year: year)
    }
}

public struct MediaCollection: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var icon: String
    public var summary: String?
    public var items: [MediaCollectionItem]
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        icon: String = "🎬",
        summary: String? = nil,
        items: [MediaCollectionItem] = [],
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.icon = icon
        self.summary = summary
        self.items = items
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct PlaybackHistoryEntry: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var libraryID: UUID
    public var libraryName: String
    public var siteKey: String
    public var siteName: String
    public var itemID: String
    public var itemTitle: String
    public var posterURL: String?
    public var lineFlag: String
    public var lineName: String
    public var episodeName: String
    public var episodeID: String
    public var mediaURL: String
    public var optionName: String?
    public var playedAt: Date
    public var playerID: String?
    public var playerName: String?
    public var requestID: String?
    public var progressSeconds: Double?
    public var durationSeconds: Double?
    public var completed: Bool?
    public var progressSource: String?
    public var progressUpdatedAt: Date?

    public init(
        id: UUID = UUID(),
        libraryID: UUID,
        libraryName: String,
        siteKey: String,
        siteName: String,
        itemID: String,
        itemTitle: String,
        posterURL: String? = nil,
        lineFlag: String,
        lineName: String,
        episodeName: String,
        episodeID: String,
        mediaURL: String,
        optionName: String? = nil,
        playedAt: Date = Date(),
        playerID: String? = nil,
        playerName: String? = nil,
        requestID: String? = nil,
        progressSeconds: Double? = nil,
        durationSeconds: Double? = nil,
        completed: Bool? = nil,
        progressSource: String? = nil,
        progressUpdatedAt: Date? = nil
    ) {
        self.id = id
        self.libraryID = libraryID
        self.libraryName = libraryName
        self.siteKey = siteKey
        self.siteName = siteName
        self.itemID = itemID
        self.itemTitle = itemTitle
        self.posterURL = posterURL
        self.lineFlag = lineFlag
        self.lineName = lineName
        self.episodeName = episodeName
        self.episodeID = episodeID
        self.mediaURL = mediaURL
        self.optionName = optionName
        self.playedAt = playedAt
        self.playerID = playerID
        self.playerName = playerName
        self.requestID = requestID
        self.progressSeconds = progressSeconds
        self.durationSeconds = durationSeconds
        self.completed = completed
        self.progressSource = progressSource
        self.progressUpdatedAt = progressUpdatedAt
    }

    public var resumeFraction: Double? {
        guard let progressSeconds, let durationSeconds, durationSeconds > 0 else { return nil }
        return min(1, max(0, progressSeconds / durationSeconds))
    }
}
