import Foundation
import SwiftUI

// MARK: - TMDB models

struct TMDBSelection: Codable, Equatable {
    var id: Int
    var mediaType: String
}

/// Poster/backdrop/logo data resolved from TMDB for one library item.
/// The TV app keeps these on disk so a poster wall can be painted before the site answers.
struct TMDBCachedMetadata: Codable, Equatable {
    var selection: TMDBSelection
    var title: String
    var originalTitle: String?
    var mediaType: String
    var year: String?
    var rating: Double?
    var overview: String?
    var posterURL: String?
    var backdropURL: String?
    var logoURL: String?
    var genres: [String]
    var posterCandidates: [String]
    var backdropCandidates: [String]
    var imdbID: String? = nil
    var doubanRating: Double? = nil
    var imdbRating: Double? = nil
    var rtRating: Int? = nil
    var ratingsUpdatedAt: Date? = nil
    var updatedAt: Date

    var isTV: Bool { mediaType == "tv" }
}

/// User-made artwork/matching overrides. A poster pasted or picked by hand always wins over TMDB's own choice.
struct TMDBOverride: Codable, Equatable {
    var selection: TMDBSelection?
    var posterURL: String?
    var backdropURL: String?
    var title: String?
    var overview: String?
    var updatedAt: Date = Date()

    var hasCustomArtwork: Bool {
        [posterURL, backdropURL].contains { value in
            guard let value else { return false }
            return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    var isEmpty: Bool {
        selection == nil && !hasCustomArtwork &&
            (title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) &&
            (overview?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }
}

struct TMDBSearchResult: Identifiable, Equatable {
    let id: Int
    let mediaType: String
    let title: String
    let originalTitle: String?
    let year: String?
    let posterURL: String?
    let overview: String?

    var typeLabel: String { mediaType == "tv" ? "剧集" : "电影" }
}

struct TMDBSeasonSummary: Identifiable, Equatable {
    let seasonNumber: Int
    let name: String
    let episodeCount: Int
    var id: Int { seasonNumber }
}

struct TMDBEpisode: Identifiable, Equatable {
    let seasonNumber: Int
    let episodeNumber: Int
    let title: String?
    let overview: String?
    let stillURL: String?
    let runtime: Int?
    let airDate: String?
    var id: String { "\(seasonNumber)|\(episodeNumber)" }
}

// MARK: - Extra ratings (豆瓣 / IMDb / 烂番茄)

struct TMDBExtraRatings: Codable, Equatable {
    var douban: Double?
    var imdb: Double?
    var rottentomatoes: Int?
    var updatedAt: Date = Date()

    var isEmpty: Bool { douban == nil && imdb == nil && rottentomatoes == nil }
}

enum TMDBRatingsFetcher {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 16
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    private static let ua = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36"

    static func fetch(title: String, originalTitle: String?, year: String?, imdbID: String?) async -> TMDBExtraRatings {
        async let douban = doubanRating(title: title, originalTitle: originalTitle, year: year)
        async let imdb = imdbRating(imdbID: imdbID)
        async let rt = rottentomatoesRating(title: originalTitle ?? title, year: year)
        return await TMDBExtraRatings(douban: douban, imdb: imdb, rottentomatoes: rt)
    }

    // MARK: Douban

    private static func doubanRating(title: String, originalTitle: String?, year: String?) async -> Double? {
        let queries = [TMDBService.cleanTitle(title), originalTitle ?? "", title].filter { !$0.isEmpty }
        for query in queries {
            guard let escaped = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                  let url = URL(string: "https://movie.douban.com/j/subject_suggest?q=\(escaped)"),
                  let json = await getJSON(url, headers: ["Referer": "https://movie.douban.com/", "User-Agent": ua]),
                  let entries = json.array else { continue }
            let normalizedYear = year?.isEmpty == false ? year : nil
            let normalized = normalize(query)
            let matched = entries.first { entry in
                let entryYear = entry["year"]?.text ?? ""
                let entryTitle = normalize(entry["title"]?.text ?? "")
                let entrySub = normalize(entry["sub_title"]?.text ?? "")
                let titleMatches = entryTitle == normalized || entrySub == normalized || normalized.contains(entryTitle) || entryTitle.contains(normalized)
                let yearMatches = normalizedYear == nil || entryYear == normalizedYear
                return titleMatches && yearMatches
            } ?? entries.first { entry in
                normalize(entry["title"]?.text ?? "") == normalized
            }
            guard let id = matched?["id"]?.text, !id.isEmpty else { continue }
            if let abstract = await getJSON(
                URL(string: "https://movie.douban.com/j/subject_abstract?subject_id=\(id)")!,
                headers: ["Referer": "https://movie.douban.com/", "User-Agent": ua]
            ), let rate = abstract["subject"]?["rate"]?.text, let value = Double(rate), value > 0 {
                return value
            }
            return nil
        }
        return nil
    }

    // MARK: IMDb

    private static func imdbRating(imdbID: String?) async -> Double? {
        guard let imdbID, imdbID.hasPrefix("tt") else { return nil }
        guard let url = URL(string: "https://api.graphql.imdb.com/") else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 10
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(ua, forHTTPHeaderField: "User-Agent")
        request.setValue("imdb-web-next", forHTTPHeaderField: "x-imdb-client-name")
        request.httpBody = try? JSONSerialization.data(withJSONObject: [
            "query": "query { title(id: \"\(imdbID)\") { ratingsSummary { aggregateRating } } }"
        ])
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let json = try? JSONValue.parse(data) else { return nil }
            return json["data"]?["title"]?["ratingsSummary"]?["aggregateRating"]?.double
        } catch { return nil }
    }

    // MARK: Rotten Tomatoes

    private static func rottentomatoesRating(title: String, year: String?) async -> Int? {
        let cleaned = TMDBService.cleanTitle(title)
        guard !cleaned.isEmpty, let escaped = cleaned.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let searchURL = URL(string: "https://www.rottentomatoes.com/search?search=\(escaped)") else { return nil }
        guard let html = await getText(searchURL, headers: ["User-Agent": ua]) else { return nil }
        let slugs = matches(#"/m/([a-z0-9_]+)"#, in: html)
        for slug in unique(slugs).prefix(3) {
            guard let pageURL = URL(string: "https://www.rottentomatoes.com/m/\(slug)"),
                  let page = await getText(pageURL, headers: ["User-Agent": ua]) else { continue }
            if let score = matches(#""scorePercent"\s*:\s*"(\d+)%""#, in: page).first, let value = Int(score) {
                return value
            }
            if let score = matches(#"(\d+)%\s*Tomatometer"#, in: page).first, let value = Int(score) {
                return value
            }
        }
        return nil
    }

    // MARK: Helpers

    private static func getJSON(_ url: URL, headers: [String: String]) async -> JSONValue? {
        guard let data = await getData(url, headers: headers) else { return nil }
        return try? JSONValue.parse(data)
    }

    private static func getText(_ url: URL, headers: [String: String]) async -> String? {
        guard let data = await getData(url, headers: headers) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func getData(_ url: URL, headers: [String: String]) async -> Data? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return nil }
            return data
        } catch { return nil }
    }

    private static func matches(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, options: [], range: range).compactMap { match in
            guard match.numberOfRanges > 1, let r = Range(match.range(at: 1), in: text) else { return nil }
            return String(text[r])
        }
    }

    private static func unique(_ values: [String]) -> [String] {
        var seen: Set<String> = []
        return values.filter { seen.insert($0).inserted }
    }

    private static func normalize(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: #"[^a-z0-9\u4e00-\u9fa5]"#, with: "", options: .regularExpression)
    }
}

struct TMDBCastMember: Identifiable, Equatable {
    let id: Int
    let name: String
    let character: String?
    let profileURL: String?
}

struct TMDBCrewMember: Identifiable, Equatable {
    let id: Int
    let name: String
    let department: String?
    let job: String?
    let profileURL: String?
}

struct TMDBDetails: Equatable {
    let selection: TMDBSelection
    let title: String
    let originalTitle: String?
    let mediaType: String
    let year: String?
    let rating: Double?
    let overview: String?
    let posterURL: String?
    let backdropURL: String?
    let logoURL: String?
    let genres: [String]
    let seasons: [TMDBSeasonSummary]
    let selectedSeason: Int
    let episodes: [TMDBEpisode]
    let cast: [TMDBCastMember]
    let crew: [TMDBCrewMember]
    let imdbID: String?
    let posterCandidates: [String]
    let backdropCandidates: [String]

    func episode(number: Int) -> TMDBEpisode? {
        episodes.first { $0.episodeNumber == number }
    }
}

// MARK: - Match override store

enum TMDBMatchStore {
    private static func fileURL(rootURL: URL) -> URL {
        rootURL.appendingPathComponent("TMDB", isDirectory: true).appendingPathComponent("matches.json")
    }

    static func matchesFileURL(rootURL: URL) -> URL {
        fileURL(rootURL: rootURL)
    }

    private static func key(siteKey: String, itemID: String) -> String {
        "\(siteKey)|\(itemID)"
    }

    static func all(rootURL: URL) -> [String: TMDBSelection] {
        loadAll(rootURL: rootURL)
    }

    static func selection(rootURL: URL, siteKey: String, itemID: String) -> TMDBSelection? {
        if let override = TMDBOverrideStore.override(rootURL: rootURL, siteKey: siteKey, itemID: itemID),
           let selected = override.selection {
            return selected
        }
        return loadAll(rootURL: rootURL)[key(siteKey: siteKey, itemID: itemID)]
    }

    static func save(_ selection: TMDBSelection, rootURL: URL, siteKey: String, itemID: String) {
        var dict = loadAll(rootURL: rootURL)
        dict[key(siteKey: siteKey, itemID: itemID)] = selection
        write(dict, rootURL: rootURL)
    }

    static func clear(rootURL: URL, siteKey: String, itemID: String) {
        var dict = loadAll(rootURL: rootURL)
        dict.removeValue(forKey: key(siteKey: siteKey, itemID: itemID))
        write(dict, rootURL: rootURL)
        // The manual match lives in the override file for the TV poster editor; drop just that field and keep
        // any custom poster the user picked by hand.
        if var override = TMDBOverrideStore.override(rootURL: rootURL, siteKey: siteKey, itemID: itemID),
           override.selection != nil {
            override.selection = nil
            override.updatedAt = Date()
            if override.isEmpty {
                TMDBOverrideStore.clear(rootURL: rootURL, siteKey: siteKey, itemID: itemID)
            } else {
                TMDBOverrideStore.save(override, rootURL: rootURL, siteKey: siteKey, itemID: itemID)
            }
        }
    }

    private static func loadAll(rootURL: URL) -> [String: TMDBSelection] {
        guard let data = try? Data(contentsOf: fileURL(rootURL: rootURL)),
              let dict = try? JSONDecoder().decode([String: TMDBSelection].self, from: data) else { return [:] }
        return dict
    }

    private static func write(_ dict: [String: TMDBSelection], rootURL: URL) {
        let url = fileURL(rootURL: rootURL)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(dict) {
            try? data.write(to: url, options: .atomic)
        }
    }
}

// MARK: - Custom poster / artwork overrides

enum TMDBOverrideStore {
    static func key(siteKey: String, itemID: String) -> String {
        "\(siteKey)|\(itemID)"
    }

    static func fileURL(rootURL: URL) -> URL {
        rootURL.appendingPathComponent("TMDB", isDirectory: true).appendingPathComponent("overrides.json")
    }

    static func all(rootURL: URL) -> [String: TMDBOverride] {
        guard let data = try? Data(contentsOf: fileURL(rootURL: rootURL)),
              let dict = try? JSONDecoder().decode([String: TMDBOverride].self, from: data) else { return [:] }
        return dict
    }

    static func override(rootURL: URL, siteKey: String, itemID: String) -> TMDBOverride? {
        all(rootURL: rootURL)[key(siteKey: siteKey, itemID: itemID)]
    }

    static func save(_ override: TMDBOverride, rootURL: URL, siteKey: String, itemID: String) {
        var dict = all(rootURL: rootURL)
        dict[key(siteKey: siteKey, itemID: itemID)] = override
        write(dict, rootURL: rootURL)
    }

    static func clear(rootURL: URL, siteKey: String, itemID: String) {
        var dict = all(rootURL: rootURL)
        dict.removeValue(forKey: key(siteKey: siteKey, itemID: itemID))
        write(dict, rootURL: rootURL)
    }

    static func clearAll(rootURL: URL) {
        try? FileManager.default.removeItem(at: fileURL(rootURL: rootURL))
    }

    private static func write(_ dict: [String: TMDBOverride], rootURL: URL) {
        let url = fileURL(rootURL: rootURL)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(dict) {
            try? data.write(to: url, options: .atomic)
        }
    }
}

// MARK: - TMDB metadata cache

enum TMDBMetadataCache {
    static func fileURL(rootURL: URL) -> URL {
        rootURL.appendingPathComponent("TMDB", isDirectory: true).appendingPathComponent("cache.json")
    }

    static func all(rootURL: URL) -> [String: TMDBCachedMetadata] {
        guard let data = try? Data(contentsOf: fileURL(rootURL: rootURL)),
              let dict = try? JSONDecoder().decode([String: TMDBCachedMetadata].self, from: data) else { return [:] }
        return dict
    }

    static func write(_ dict: [String: TMDBCachedMetadata], rootURL: URL) {
        let url = fileURL(rootURL: rootURL)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(dict) {
            try? data.write(to: url, options: .atomic)
        }
    }

    static func clearAll(rootURL: URL) {
        try? FileManager.default.removeItem(at: fileURL(rootURL: rootURL))

    }

    static func isFresh(_ entry: TMDBCachedMetadata, maxAge: TimeInterval = 60 * 60 * 24 * 30) -> Bool {
        Date().timeIntervalSince(entry.updatedAt) < maxAge
    }
}

// MARK: - TMDB service

enum TMDBService {
    private static let imageBase = "https://image.tmdb.org/t/p/"
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 20
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    /// A key typed in Settings wins; a bundled key from `ENCRYPTED_KEYS.plist` is the fallback.
    static var apiKey: String? {
        if let stored = TMDBKeyStore.apiKey { return stored }
        guard let bundled = ApiKeyManager.shared.get(key: "TMDB_API_KEY")?
            .trimmingCharacters(in: .whitespacesAndNewlines), !bundled.isEmpty else { return nil }
        return bundled
    }

    static var hasAPIKey: Bool { apiKey != nil }

    static func cleanTitle(_ raw: String) -> String {
        var text = raw
        let patterns = [
            #"(?i)\b(S\d{1,2}E\d{1,3}|S\d{1,2}|E\d{1,3})\b"#,
            #"第\s*[0-9零一二三四五六七八九十百]+\s*[季部]"#,
            #"(?i)\b(REMUX|BluRay|WEB[- ]?DL|HDR10?|DV|DoVi|4K|8K|2160P|1080P|HEVC|X265|X264|Atmos|DTS|H\.?264|H\.?265)\b"#,
            #"(?i)(国语|粤语|中字|中英|双语|简繁|内封|外挂|全集|完结|更新至.*|第\s*\d+\s*集)"#
        ]
        for pattern in patterns {
            text = text.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        }
        text = text.replacingOccurrences(of: #"[\[\(【（].*?[\]\)】）]"#, with: " ", options: .regularExpression)
        return text.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
    }

    static func seasonHint(from title: String) -> Int? {
        let patterns = [#"第\s*(\d{1,2})\s*季"#, #"(?i)\bS(\d{1,2})\b"#]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: []),
               let match = regex.firstMatch(in: title, options: [], range: NSRange(title.startIndex..<title.endIndex, in: title)),
               match.numberOfRanges >= 2,
               let range = Range(match.range(at: 1), in: title),
               let value = Int(title[range]) {
                return value
            }
        }
        return nil
    }

    static func imageURL(path: String?, width: String = "w780") -> String? {
        guard let path, !path.isEmpty else { return nil }
        if path.hasPrefix("http") { return path }
        return imageBase + width + path
    }

    static func search(query: String, year: String? = nil) async -> [TMDBSearchResult] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var items = [URLQueryItem(name: "query", value: trimmed), URLQueryItem(name: "language", value: "zh-CN"), URLQueryItem(name: "include_adult", value: "false"), URLQueryItem(name: "page", value: "1")]
        if let year, year.count == 4, Int(year) != nil {
            // multi search has no year filter; keep year for ranking only
        }
        guard let json = await request(path: "/search/multi", queryItems: items) else { return [] }
        let results = json["results"]?.array ?? []
        return results.compactMap { entry in
            guard let id = entry["id"]?.int else { return nil }
            let mediaType = entry["media_type"]?.text ?? ""
            guard mediaType == "movie" || mediaType == "tv" else { return nil }
            let title = entry["title"]?.text ?? entry["name"]?.text ?? ""
            guard !title.isEmpty else { return nil }
            let date = entry["release_date"]?.text ?? entry["first_air_date"]?.text ?? ""
            return TMDBSearchResult(
                id: id,
                mediaType: mediaType,
                title: title,
                originalTitle: entry["original_title"]?.text ?? entry["original_name"]?.text,
                year: date.count >= 4 ? String(date.prefix(4)) : nil,
                posterURL: imageURL(path: entry["poster_path"]?.text, width: "w342"),
                overview: entry["overview"]?.text
            )
        }
    }

    static func autoMatch(title: String, year: String?, preferTV: Bool) async -> TMDBSelection? {
        let query = cleanTitle(title)
        var results = await search(query: query, year: year)
        if results.isEmpty { results = await search(query: title, year: year) }
        guard !results.isEmpty else { return nil }
        let normalizedTitle = normalize(title)
        let scored = results.map { result -> (TMDBSearchResult, Int) in
            var score = 0
            let candidate = normalize(result.title)
            if candidate == normalizedTitle { score += 80 }
            else if normalizedTitle.contains(candidate) || candidate.contains(normalizedTitle) { score += 45 }
            if let year, result.year == year { score += 25 }
            if preferTV && result.mediaType == "tv" { score += 18 }
            if !preferTV && result.mediaType == "movie" { score += 10 }
            return (result, score)
        }.sorted { $0.1 > $1.1 }
        guard let best = scored.first, best.1 > 0 else { return nil }
        return TMDBSelection(id: best.0.id, mediaType: best.0.mediaType)
    }

    static func fetchDetails(selection: TMDBSelection, season: Int) async -> TMDBDetails? {
        let detailPath = "/\(selection.mediaType)/\(selection.id)"
        let items = [
            URLQueryItem(name: "language", value: "zh-CN"),
            URLQueryItem(name: "append_to_response", value: "images,credits,external_ids"),
            URLQueryItem(name: "include_image_language", value: "zh,en,null")
        ]
        guard let json = await request(path: detailPath, queryItems: items) else { return nil }
        let title = json["title"]?.text ?? json["name"]?.text ?? ""
        let date = json["release_date"]?.text ?? json["first_air_date"]?.text ?? ""
        let images = json["images"]?.object
        let logos = images?["logos"]?.array ?? []
        let logoPath = (logos.first { ($0["iso_639_1"]?.text ?? "") == "zh" }
            ?? logos.first { ($0["iso_639_1"]?.text ?? "") == "en" }
            ?? logos.first)?["file_path"]?.text
        let backdropPath = json["backdrop_path"]?.text ?? images?["backdrops"]?.array?.first?["file_path"]?.text
        let posterPath = json["poster_path"]?.text
        let genres = (json["genres"]?.array ?? []).compactMap { $0["name"]?.text }
        let cast = (json["credits"]?["cast"]?.array ?? []).compactMap { member -> TMDBCastMember? in
            guard let id = member["id"]?.int, let name = member["name"]?.text else { return nil }
            return TMDBCastMember(
                id: id,
                name: name,
                character: member["character"]?.text,
                profileURL: imageURL(path: member["profile_path"]?.text, width: "w185")
            )
        }
        let crew = (json["credits"]?["crew"]?.array ?? []).compactMap { member -> TMDBCrewMember? in
            guard let id = member["id"]?.int, let name = member["name"]?.text else { return nil }
            return TMDBCrewMember(
                id: id,
                name: name,
                department: member["department"]?.text,
                job: member["job"]?.text,
                profileURL: imageURL(path: member["profile_path"]?.text, width: "w185")
            )
        }
        var seasons: [TMDBSeasonSummary] = []
        var episodes: [TMDBEpisode] = []
        var chosenSeason = season
        if selection.mediaType == "tv" {
            seasons = (json["seasons"]?.array ?? []).compactMap { entry in
                guard let number = entry["season_number"]?.int else { return nil }
                return TMDBSeasonSummary(
                    seasonNumber: number,
                    name: entry["name"]?.text ?? "第 \(number) 季",
                    episodeCount: entry["episode_count"]?.int ?? 0
                )
            }.filter { $0.seasonNumber >= 0 }
            if !seasons.isEmpty, !seasons.contains(where: { $0.seasonNumber == chosenSeason }) {
                chosenSeason = seasons.first?.seasonNumber ?? 1
            }
            if let seasonJson = await request(path: "/tv/\(selection.id)/season/\(chosenSeason)", queryItems: [URLQueryItem(name: "language", value: "zh-CN")]) {
                episodes = (seasonJson["episodes"]?.array ?? []).compactMap { entry in
                    guard let number = entry["episode_number"]?.int else { return nil }
                    return TMDBEpisode(
                        seasonNumber: entry["season_number"]?.int ?? chosenSeason,
                        episodeNumber: number,
                        title: entry["name"]?.text,
                        overview: entry["overview"]?.text,
                        stillURL: imageURL(path: entry["still_path"]?.text, width: "w780"),
                        runtime: entry["runtime"]?.int,
                        airDate: entry["air_date"]?.text
                    )
                }
            }
        }
        return TMDBDetails(
            selection: selection,
            title: title,
            originalTitle: json["original_title"]?.text ?? json["original_name"]?.text,
            mediaType: selection.mediaType,
            year: date.count >= 4 ? String(date.prefix(4)) : nil,
            rating: json["vote_average"]?.double,
            overview: json["overview"]?.text,
            posterURL: imageURL(path: posterPath, width: "w500"),
            backdropURL: imageURL(path: backdropPath, width: "w1280"),
            logoURL: imageURL(path: logoPath, width: "w500"),
            genres: genres,
            seasons: seasons,
            selectedSeason: chosenSeason,
            episodes: episodes,
            cast: cast,
            crew: crew,
            imdbID: json["imdb_id"]?.text ?? json["external_ids"]?["imdb_id"]?.text,
            posterCandidates: (images?["posters"]?.array ?? []).compactMap { imageURL(path: $0["file_path"]?.text, width: "w780") },
            backdropCandidates: (images?["backdrops"]?.array ?? []).compactMap { imageURL(path: $0["file_path"]?.text, width: "w1280") }
        )
    }

    /// Lightweight metadata for poster walls: no seasons, episodes or credits, but every poster/backdrop image.
    static func fetchSummaryMetadata(selection: TMDBSelection) async -> TMDBCachedMetadata? {
        let items = [
            URLQueryItem(name: "language", value: "zh-CN"),
            URLQueryItem(name: "append_to_response", value: "images"),
            URLQueryItem(name: "include_image_language", value: "zh,en,null")
        ]
        guard let json = await request(path: "/\(selection.mediaType)/\(selection.id)", queryItems: items) else { return nil }
        return summaryMetadata(from: json, selection: selection)
    }

    static func resolveSummaryMetadata(title: String, year: String?, preferTV: Bool, selection: TMDBSelection? = nil) async -> TMDBCachedMetadata? {
        let chosen: TMDBSelection?
        if let selection {
            chosen = selection
        } else {
            chosen = await autoMatch(title: title, year: year, preferTV: preferTV)
        }
        guard let chosen else { return nil }
        return await fetchSummaryMetadata(selection: chosen)
    }

    static func summaryMetadata(from details: TMDBDetails) -> TMDBCachedMetadata {
        TMDBCachedMetadata(
            selection: details.selection,
            title: details.title,
            originalTitle: details.originalTitle,
            mediaType: details.mediaType,
            year: details.year,
            rating: details.rating,
            overview: details.overview,
            posterURL: details.posterURL,
            backdropURL: details.backdropURL,
            logoURL: details.logoURL,
            genres: details.genres,
            posterCandidates: details.posterCandidates,
            backdropCandidates: details.backdropCandidates,
            imdbID: details.imdbID,
            updatedAt: Date()
        )
    }

    private static func summaryMetadata(from json: JSONValue, selection: TMDBSelection) -> TMDBCachedMetadata? {
        let title = json["title"]?.text ?? json["name"]?.text ?? ""
        guard !title.isEmpty else { return nil }
        let date = json["release_date"]?.text ?? json["first_air_date"]?.text ?? ""
        let images = json["images"]?.object
        let logos = images?["logos"]?.array ?? []
        let logoPath = (logos.first { ($0["iso_639_1"]?.text ?? "") == "zh" }
            ?? logos.first { ($0["iso_639_1"]?.text ?? "") == "en" }
            ?? logos.first)?["file_path"]?.text
        let backdropPath = json["backdrop_path"]?.text ?? images?["backdrops"]?.array?.first?["file_path"]?.text
        return TMDBCachedMetadata(
            selection: selection,
            title: title,
            originalTitle: json["original_title"]?.text ?? json["original_name"]?.text,
            mediaType: selection.mediaType,
            year: date.count >= 4 ? String(date.prefix(4)) : nil,
            rating: json["vote_average"]?.double,
            overview: json["overview"]?.text,
            posterURL: imageURL(path: json["poster_path"]?.text, width: "w500"),
            backdropURL: imageURL(path: backdropPath, width: "w1280"),
            logoURL: imageURL(path: logoPath, width: "w500"),
            genres: (json["genres"]?.array ?? []).compactMap { $0["name"]?.text },
            posterCandidates: (images?["posters"]?.array ?? []).compactMap { imageURL(path: $0["file_path"]?.text, width: "w780") },
            backdropCandidates: (images?["backdrops"]?.array ?? []).compactMap { imageURL(path: $0["file_path"]?.text, width: "w1280") },
            imdbID: json["imdb_id"]?.text ?? json["external_ids"]?["imdb_id"]?.text,
            updatedAt: Date()
        )
    }

    private static func request(path: String, queryItems: [URLQueryItem]) async -> JSONValue? {
        guard let key = apiKey else { return nil }
        var components = URLComponents(string: "https://api.themoviedb.org/3" + path)
        var items = queryItems
        items.append(URLQueryItem(name: "api_key", value: key))
        components?.queryItems = items
        guard let url = components?.url else { return nil }
        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return nil }
            return try JSONValue.parse(data)
        } catch {
            return nil
        }
    }

    private static func normalize(_ text: String) -> String {
        text.lowercased()
            .replacingOccurrences(of: #"[^a-z0-9\u4e00-\u9fa5]"#, with: "", options: .regularExpression)
    }
}

struct TMDBPickerSheet: View {
    let rootURL: URL
    let siteKey: String
    let itemID: String
    let initialQuery: String
    let current: TMDBSelection?
    let onSelect: (TMDBSelection?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [TMDBSearchResult] = []
    @State private var isSearching = false
    @State private var errorMessage: String?
    @State private var hasKey = TMDBService.hasAPIKey

    var body: some View {
        ZStack {
            AmbientBackground(style: .plain).ignoresSafeArea()
            VStack(spacing: 14) {
                Capsule()
                    .fill(Color.white.opacity(0.22))
                    .frame(width: 38, height: 5)
                    .padding(.top, 8)
                HStack {
                    Text("TMDB 匹配")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(Color.thText)
                    Spacer()
                    Button {
                        onSelect(nil)
                        dismiss()
                    } label: {
                        Text("恢复自动匹配")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(Color.thAccent)
                            .padding(.horizontal, 11)
                            .frame(height: 32)
                            .glassPill(selected: true)
                    }
                    .buttonStyle(.plain)
                }

                if !hasKey {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("需要 TMDB API Key")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(Color.thText)
                        Text("在 TurboHub 的“设置 → 影片元数据”里填写 TMDB API Key；可到 https://www.themoviedb.org/settings/api 免费创建。保存后回到本页即可搜索并手动选择正确影片。")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Color.thSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14)
                    .glassCard(radius: 18)
                } else {
                    HStack(spacing: 8) {
                        TextField("输入片名重新搜索", text: $query)
                            .textFieldStyle(.plain)
                            .foregroundStyle(Color.thText)
                            .padding(.horizontal, 13)
                            .frame(height: 44)
                            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8))
                            .autocorrectionDisabled()
                            .submitLabel(.search)
                            .onSubmit { Task { await search() } }
                        Button {
                            Task { await search() }
                        } label: {
                            HStack(spacing: 5) {
                                if isSearching { ProgressView().tint(Color(hex: 0x1D1408)).scaleEffect(0.7) }
                                Text("搜索").font(.system(size: 13.5, weight: .bold))
                            }
                            .foregroundStyle(Color(hex: 0x1D1408))
                            .padding(.horizontal, 15)
                            .frame(height: 44)
                            .background(Color.thAccent, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(isSearching)
                    }
                    if let errorMessage {
                        Text(errorMessage)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color.thRed)
                    }
                    ScrollView(showsIndicators: false) {
                        LazyVStack(spacing: 9) {
                            ForEach(results) { result in
                                Button {
                                    onSelect(TMDBSelection(id: result.id, mediaType: result.mediaType))
                                    dismiss()
                                } label: {
                                    HStack(alignment: .top, spacing: 11) {
                                        TMDBImageView(urlString: result.posterURL, contentMode: .fill, accentPlaceholder: true)
                                            .frame(width: 54, height: 80)
                                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                        VStack(alignment: .leading, spacing: 4) {
                                            HStack(spacing: 6) {
                                                Text(result.title)
                                                    .font(.system(size: 15, weight: .bold))
                                                    .foregroundStyle(Color.thText)
                                                    .lineLimit(2)
                                                InfoBadge(text: result.typeLabel, color: result.mediaType == "tv" ? .thAccent : .thBlue)
                                            }
                                            if let original = result.originalTitle, original != result.title {
                                                Text(original)
                                                    .font(.system(size: 12))
                                                    .foregroundStyle(Color.thSecondary)
                                                    .lineLimit(1)
                                            }
                                            Text([result.year, current?.id == result.id ? "当前匹配" : nil].compactMap { $0 }.joined(separator: " · "))
                                                .font(.system(size: 11.5, weight: .medium))
                                                .foregroundStyle(Color.thTertiary)
                                            if let overview = result.overview, !overview.isEmpty {
                                                Text(overview)
                                                    .font(.system(size: 11.5))
                                                    .foregroundStyle(Color.thSecondary)
                                                    .lineLimit(2)
                                            }
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .glassCard(radius: 16)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.bottom, 24)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18)
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
        .task {
            hasKey = TMDBService.hasAPIKey
            if query.isEmpty { query = initialQuery }
            if hasKey && results.isEmpty { await search() }
        }
    }

    @MainActor
    private func search() async {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return }
        isSearching = true
        errorMessage = nil
        defer { isSearching = false }
        let found = await TMDBService.search(query: keyword)
        results = found
        if found.isEmpty { errorMessage = "没有找到匹配结果，可以换片名或去掉季数再搜" }
    }
}

// MARK: - Remote image

struct TMDBImageView: View {
    let urlString: String?
    var contentMode: ContentMode = .fill
    var accentPlaceholder: Bool = false

    var body: some View {
        if let urlString, let url = URL(string: urlString) {
            AsyncImage(url: url, transaction: Transaction(animation: .easeInOut(duration: 0.2))) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().aspectRatio(contentMode: contentMode)
                case .failure:
                    placeholder
                case .empty:
                    placeholder
                @unknown default:
                    placeholder
                }
            }
        } else {
            placeholder
        }
    }

    private var placeholder: some View {
        ZStack {
            Color.white.opacity(0.05)
            if accentPlaceholder {
                Image(systemName: "photo")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(Color.thTertiary)
            }
        }
    }
}
