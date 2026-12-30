import Foundation

public enum OpenConfigParser {

    // MARK: - Config

    public static func parseConfig(_ data: Data) throws -> OpenConfig {
        let json: JSONValue
        do {
            json = try JSONValue.parse(data)
        } catch {
            throw SourceFailure.decoding("返回内容不是有效 JSON", detail: bodyPreview(data))
        }
        return try parseConfig(json, preview: bodyPreview(data))
    }

    public static func parseConfig(_ json: JSONValue, preview: String? = nil) throws -> OpenConfig {
        var rawSites: [JSONValue]?
        var sectionNames: [String] = []
        var totalSites = 0

        if let array = json.array {
            rawSites = array
            totalSites = array.count
            sectionNames = ["video"]
        } else if let object = json.object {
            let sectionKeys = ["video", "read", "comic", "music", "pan"]
            for key in sectionKeys {
                if let sites = object[key]?["sites"]?.array {
                    totalSites += sites.count
                    if !sites.isEmpty { sectionNames.append(key) }
                }
            }
            if let videoSites = object["video"]?["sites"]?.array {
                rawSites = videoSites
            } else if let directSites = object["sites"]?.array {
                rawSites = directSites
                totalSites = max(totalSites, directSites.count)
            } else if object["video"]?.object != nil {
                rawSites = []
            }
            if sectionNames.isEmpty { sectionNames = ["video"] }
        }

        guard let rawSites else {
            throw SourceFailure.protocolViolation(
                "响应中没有 video.sites 或 sites 列表",
                detail: preview
            )
        }

        var videoSites: [OpenSite] = []
        var seenKeys: Set<String> = []
        for (index, raw) in rawSites.enumerated() {
            guard let site = parseSite(raw, index: index) else { continue }
            if site.type < 0 || site.type >= 10 { continue }
            if seenKeys.contains(site.id) { continue }
            seenKeys.insert(site.id)
            videoSites.append(site)
        }

        let metadata = parseLibraryMetadata(from: json)
        return OpenConfig(
            videoSites: videoSites,
            allSiteCount: max(totalSites, videoSites.count),
            metadata: metadata,
            rawSectionNames: sectionNames
        )
    }

    private static func parseSite(_ raw: JSONValue, index: Int) -> OpenSite? {
        guard let object = raw.object else { return nil }
        if let enabled = object["enable"]?.bool, enabled == false { return nil }

        let key = nonEmpty(object["key"]?.text) ?? nonEmpty(object["name"]?.text) ?? nonEmpty(object["api"]?.text) ?? "site-\(index)"
        let name = nonEmpty(object["name"]?.text) ?? key
        let type = object["type"]?.int ?? 3

        let rawAPI = nonEmpty(object["api"]?.text)
        let api: String
        if let rawAPI {
            if rawAPI.lowercased().hasPrefix("http://") || rawAPI.lowercased().hasPrefix("https://") {
                api = rawAPI
            } else if rawAPI.hasPrefix("/") {
                api = rawAPI
            } else {
                api = "/" + rawAPI
            }
        } else {
            api = "/spider/\(key)/\(type)"
        }

        let searchable: Bool
        if let value = object["searchable"] {
            searchable = value.bool ?? true
        } else {
            searchable = true
        }

        return OpenSite(
            key: key,
            name: name,
            api: api,
            type: type,
            searchable: searchable,
            quickSearch: object["quickSearch"]?.bool ?? false,
            filterable: object["filterable"]?.bool ?? false,
            isIndex: object["indexs"]?.bool ?? false,
            raw: object
        )
    }

    private static func parseLibraryMetadata(from json: JSONValue) -> LibraryMetadata? {
        guard let object = json.object else { return nil }
        var metadata = LibraryMetadata()

        let containers = ["library", "meta", "metadata"].compactMap { object[$0]?.object }
        for container in containers {
            if metadata.name == nil {
                metadata.name = nonEmpty(container["name"]?.text) ?? nonEmpty(container["title"]?.text) ?? nonEmpty(container["displayName"]?.text)
            }
            if metadata.emoji == nil, let candidate = emojiCandidate(container["emoji"]?.text ?? container["icon"]?.text) {
                metadata.emoji = candidate
            }
            if metadata.iconURL == nil {
                metadata.iconURL = httpString(container["iconURL"]?.text ?? container["icon_url"]?.text ?? container["logo"]?.text ?? container["icon"]?.text)
            }
        }

        if metadata.name == nil {
            metadata.name = nonEmpty(object["libraryName"]?.text) ?? nonEmpty(object["title"]?.text) ?? nonEmpty(object["name"]?.text)
        }
        if metadata.emoji == nil, let candidate = emojiCandidate(object["emoji"]?.text) {
            metadata.emoji = candidate
        }
        if metadata.iconURL == nil {
            metadata.iconURL = httpString(object["iconURL"]?.text ?? object["icon_url"]?.text ?? object["logo"]?.text)
        }

        return metadata.isEmpty ? nil : metadata
    }

    // MARK: - Home

    public static func parseHome(_ data: Data) throws -> HomeFeed {
        let json: JSONValue
        do {
            json = try JSONValue.parse(data)
        } catch {
            throw SourceFailure.decoding("home 接口返回的不是有效 JSON", detail: bodyPreview(data))
        }
        guard let object = json.object ?? (json.array != nil ? ["list": json] : nil) else {
            throw SourceFailure.decoding("home 接口返回格式异常", detail: bodyPreview(data))
        }

        var categories: [MediaCategory] = []
        var seenCategoryIDs: Set<String> = []
        if let rawClasses = object["class"]?.array {
            for raw in rawClasses {
                guard let item = raw.object,
                      let typeID = nonEmpty(item["type_id"]?.text) ?? nonEmpty(item["id"]?.text) else { continue }
                if seenCategoryIDs.contains(typeID) { continue }
                seenCategoryIDs.insert(typeID)
                let name = nonEmpty(item["type_name"]?.text) ?? nonEmpty(item["name"]?.text) ?? typeID
                categories.append(MediaCategory(id: typeID, name: name))
            }
        }

        var filtersByCategory: [String: [FilterGroup]] = [:]
        if let rawFilters = object["filters"]?.object {
            for (categoryID, value) in rawFilters {
                let groups = parseFilterGroups(value)
                if !groups.isEmpty { filtersByCategory[categoryID] = groups }
            }
        }

        let items = parseItems(object["list"])
        return HomeFeed(categories: categories, filtersByCategory: filtersByCategory, items: items)
    }

    private static func parseFilterGroups(_ raw: JSONValue) -> [FilterGroup] {
        guard let array = raw.array else { return [] }
        var groups: [FilterGroup] = []
        var seenKeys: Set<String> = []
        for entry in array.prefix(20) {
            guard let object = entry.object,
                  let key = nonEmpty(object["key"]?.text),
                  !seenKeys.contains(key) else { continue }
            let name = nonEmpty(object["label"]?.text) ?? nonEmpty(object["name"]?.text) ?? key
            var options: [FilterOption] = []
            var seenValues: Set<String> = []

            if let rawOptions = object["options"]?.array {
                for raw in rawOptions.prefix(50) {
                    if let option = raw.object {
                        guard let value = option["value"]?.text ?? option["v"]?.text else { continue }
                        let label = nonEmpty(option["label"]?.text) ?? nonEmpty(option["name"]?.text) ?? (value.isEmpty ? "全部" : value)
                        if seenValues.contains(value) { continue }
                        seenValues.insert(value)
                        options.append(FilterOption(value: value, label: label))
                    } else if let text = raw.text {
                        if seenValues.contains(text) { continue }
                        seenValues.insert(text)
                        options.append(FilterOption(value: text, label: text.isEmpty ? "全部" : text))
                    }
                }
            } else if let rawOptions = object["value"]?.array {
                for raw in rawOptions.prefix(50) {
                    guard let option = raw.object,
                          let value = option["v"]?.text else { continue }
                    let label = nonEmpty(option["n"]?.text) ?? (value.isEmpty ? "全部" : value)
                    if seenValues.contains(value) { continue }
                    seenValues.insert(value)
                    options.append(FilterOption(value: value, label: label))
                }
            }

            guard !options.isEmpty else { continue }
            seenKeys.insert(key)
            groups.append(FilterGroup(key: key, name: name, options: options))
        }
        return groups
    }

    // MARK: - Page

    public static func parsePage(_ data: Data) throws -> MediaPage {
        let json: JSONValue
        do {
            json = try JSONValue.parse(data)
        } catch {
            throw SourceFailure.decoding("列表接口返回的不是有效 JSON", detail: bodyPreview(data))
        }
        if let array = json.array {
            return MediaPage(page: 1, pageCount: 1, total: array.count, items: parseItems(.array(array)))
        }
        guard let object = json.object else {
            throw SourceFailure.decoding("列表接口返回格式异常", detail: bodyPreview(data))
        }
        let page = max(1, object["page"]?.int ?? 1)
        let pageCount = max(page, object["pagecount"]?.int ?? object["pageCount"]?.int ?? page)
        let total = object["total"]?.int
        let limit = object["limit"]?.int
        return MediaPage(
            page: page,
            pageCount: pageCount,
            total: total,
            limit: limit,
            items: parseItems(object["list"])
        )
    }

    private static func parseItems(_ value: JSONValue?) -> [MediaItem] {
        guard let array = value?.array else { return [] }
        return array.compactMap(parseItem)
    }

    private static func parseItem(_ raw: JSONValue) -> MediaItem? {
        guard let object = raw.object else { return nil }
        guard let id = nonEmpty(object["vod_id"]?.text) ?? nonEmpty(object["id"]?.text) ?? nonEmpty(object["vod_key"]?.text) else {
            return nil
        }
        let title = nonEmpty(object["vod_name"]?.text) ?? nonEmpty(object["name"]?.text) ?? nonEmpty(object["title"]?.text) ?? "未命名"
        var poster = nonEmpty(object["vod_pic"]?.text) ?? nonEmpty(object["pic"]?.text) ?? nonEmpty(object["poster"]?.text) ?? nonEmpty(object["cover"]?.text)
        if let rawPoster = poster {
            if rawPoster.hasPrefix("//") {
                poster = "https:" + rawPoster
            } else if rawPoster.lowercased().hasPrefix("http://") || rawPoster.lowercased().hasPrefix("https://") {
                poster = rawPoster
            } else {
                poster = nonEmpty(rawPoster)
            }
        }
        let remarks = nonEmpty(object["vod_remarks"]?.text) ?? nonEmpty(object["remarks"]?.text) ?? nonEmpty(object["note"]?.text)
        let year = nonEmpty(object["vod_year"]?.text) ?? nonEmpty(object["year"]?.text)
        let area = nonEmpty(object["vod_area"]?.text) ?? nonEmpty(object["area"]?.text)
        let typeName = nonEmpty(object["type_name"]?.text) ?? nonEmpty(object["typeName"]?.text)
        let actor = nonEmpty(object["vod_actor"]?.text) ?? nonEmpty(object["actor"]?.text)
        let director = nonEmpty(object["vod_director"]?.text) ?? nonEmpty(object["director"]?.text)
        let rawContent = object["vod_content"]?.text ?? object["content"]?.text ?? object["desp"]?.text ?? object["description"]?.text
        let content = rawContent.map(cleanHTML)
        let tag = nonEmpty(object["vod_tag"]?.text) ?? nonEmpty(object["tag"]?.text)
        return MediaItem(
            id: id,
            title: title,
            poster: poster,
            remarks: remarks,
            year: year,
            area: area,
            typeName: typeName,
            actor: actor,
            director: director,
            content: content,
            tag: tag
        )
    }

    // MARK: - Detail

    public static func parseDetail(_ data: Data, fallback: MediaItem? = nil) throws -> MediaDetail {
        let json: JSONValue
        do {
            json = try JSONValue.parse(data)
        } catch {
            throw SourceFailure.decoding("detail 接口返回的不是有效 JSON", detail: bodyPreview(data))
        }
        guard let object = json.object,
              let first = object["list"]?.array?.first?.object else {
            throw SourceFailure.decoding("detail 接口没有返回 list[0]", detail: bodyPreview(data))
        }

        var raw = first
        if raw["vod_id"] == nil, let fallback, raw["id"] == nil { raw["vod_id"] = .string(fallback.id) }
        if raw["vod_name"] == nil, raw["name"] == nil, let fallback, raw["title"] == nil { raw["vod_name"] = .string(fallback.title) }
        if raw["vod_pic"] == nil, let poster = fallback?.poster { raw["vod_pic"] = .string(poster) }

        guard var item = parseItem(.object(raw)) else {
            throw SourceFailure.decoding("detail 接口返回的条目缺少 id", detail: bodyPreview(data))
        }
        if let fallback {
            if item.title == "未命名" { item.title = fallback.title }
            if item.poster == nil { item.poster = fallback.poster }
            if item.remarks == nil { item.remarks = fallback.remarks }
            if item.year == nil { item.year = fallback.year }
            if item.area == nil { item.area = fallback.area }
            if item.typeName == nil { item.typeName = fallback.typeName }
            if item.content == nil { item.content = fallback.content }
        }

        let lines = parseLines(from: raw)
        let rawContent = first["vod_content"]?.text ?? first["content"]?.text ?? first["desp"]?.text ?? ""
        let rawRemarks = first["vod_remarks"]?.text ?? first["remarks"]?.text ?? ""
        let configCenterURL = findWebsiteURL(in: [rawContent, rawRemarks, item.remarks ?? "", item.content ?? ""])
        return MediaDetail(item: item, lines: lines, configCenterURL: configCenterURL)
    }

    private static func parseLines(from video: [String: JSONValue]) -> [PlayLine] {
        let flagsRaw = video["vod_play_from"]?.text ?? ""
        let urlsRaw = video["vod_play_url"]?.text ?? ""
        let flags = flagsRaw.components(separatedBy: "$$$")
        let groups = urlsRaw.components(separatedBy: "$$$")
        guard !urlsRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }

        var lines: [PlayLine] = []
        for (index, group) in groups.enumerated() {
            if group.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            let rawFlag = index < flags.count ? flags[index].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            let flag = rawFlag
            let name = rawFlag.isEmpty ? "线路 \(index + 1)" : rawFlag
            var episodes: [Episode] = []
            for (episodeIndex, piece) in group.components(separatedBy: "#").enumerated() {
                let trimmed = piece.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty { continue }
                let namePart: String
                let idPart: String
                if let dollar = trimmed.firstIndex(of: "$") {
                    namePart = String(trimmed[..<dollar]).trimmingCharacters(in: .whitespacesAndNewlines)
                    idPart = String(trimmed[trimmed.index(after: dollar)...]).trimmingCharacters(in: .whitespacesAndNewlines)
                } else {
                    namePart = ""
                    idPart = trimmed
                }
                let episodeName = namePart.isEmpty ? "第\(episodeIndex + 1)集" : namePart
                guard !idPart.isEmpty else { continue }
                episodes.append(Episode(name: episodeName, episodeID: idPart))
            }
            if !episodes.isEmpty {
                lines.append(PlayLine(index: index, flag: flag, name: name, episodes: episodes))
            }
        }
        return lines
    }

    // MARK: - Play

    public static func parsePlay(_ data: Data) throws -> PlayResolution {
        let json: JSONValue
        do {
            json = try JSONValue.parse(data)
        } catch {
            throw SourceFailure.decoding("play 接口返回的不是有效 JSON", detail: bodyPreview(data))
        }
        guard let object = json.object else {
            throw SourceFailure.decoding("play 接口返回格式异常", detail: bodyPreview(data))
        }

        let parse = object["parse"]?.int ?? 0
        let rawURL = object["url"] ?? object["urls"] ?? object["play_url"]
        let options = parsePlayOptions(rawURL)
        guard !options.isEmpty else {
            throw SourceFailure.protocolViolation("播放接口没有返回可用的媒体地址", detail: bodyPreview(data))
        }

        var headers: [String: String] = [:]
        if let headerObject = object["header"]?.object ?? object["headers"]?.object {
            for (key, value) in headerObject {
                if let text = value.text, !text.isEmpty { headers[key] = text }
            }
        }

        let primary = options[0].url
        let path = URL(string: primary)?.path.lowercased() ?? primary.lowercased()
        let looksHTML = path.hasSuffix(".html") || path.hasSuffix(".htm") || path.hasSuffix(".php")
        let format = nonEmpty(object["format"]?.text) ?? nonEmpty(object["mime"]?.text)
        return PlayResolution(
            parse: parse,
            options: options,
            headers: headers,
            isWebPage: parse == 1 || (looksHTML && !path.contains(".m3u8")),
            format: format
        )
    }

    private static func parsePlayOptions(_ raw: JSONValue?) -> [PlayOption] {
        guard let raw else { return [] }
        if let string = raw.string {
            let value = string.trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty ? [] : [PlayOption(name: "默认", url: value)]
        }
        guard let array = raw.array else { return [] }

        var options: [PlayOption] = []
        if array.allSatisfy({ $0.object != nil || $0.array != nil }) {
            for (index, entry) in array.enumerated() {
                if let object = entry.object {
                    if let url = nonEmpty(object["url"]?.text) {
                        let name = nonEmpty(object["name"]?.text) ?? nonEmpty(object["title"]?.text) ?? nonEmpty(object["label"]?.text) ?? "线路 \(index + 1)"
                        options.append(PlayOption(name: name, url: url))
                    }
                } else if let pair = entry.array, pair.count >= 2, let url = nonEmpty(pair[1].text) {
                    let name = nonEmpty(pair[0].text) ?? "线路 \(index + 1)"
                    options.append(PlayOption(name: name, url: url))
                }
            }
            return dedupe(options)
        }

        let strings = array.compactMap { $0.text?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !strings.isEmpty else { return [] }

        let evenPairs = strings.count % 2 == 0
        let alternating = evenPairs && stride(from: 0, to: strings.count, by: 2).allSatisfy { index in
            !looksLikeURL(strings[index]) && looksLikeURL(strings[index + 1])
        }
        if alternating {
            for index in stride(from: 0, to: strings.count, by: 2) {
                options.append(PlayOption(name: strings[index], url: strings[index + 1]))
            }
        } else {
            for (index, value) in strings.enumerated() {
                options.append(PlayOption(name: "线路 \(index + 1)", url: value))
            }
        }
        return dedupe(options)
    }

    private static func dedupe(_ options: [PlayOption]) -> [PlayOption] {
        var seen: Set<String> = []
        var result: [PlayOption] = []
        for option in options {
            let key = option.name + "|" + option.url
            if seen.contains(key) { continue }
            seen.insert(key)
            result.append(option)
        }
        return result
    }

    private static func looksLikeURL(_ text: String) -> Bool {
        let lower = text.lowercased()
        if lower.contains("://") || text.hasPrefix("/") { return true }
        let known = [".m3u8", ".mp4", ".mkv", ".flv", ".ts", ".mov", ".avi", ".html", ".htm", ".php"]
        return known.contains { lower.contains($0) }
    }

    // MARK: - Helpers

    public static func bodyPreview(_ data: Data, limit: Int = 360) -> String {
        guard let text = String(data: data, encoding: .utf8) else {
            return "\(data.count) 字节（非 UTF-8 文本）"
        }
        let collapsed = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if collapsed.isEmpty { return "（空响应，\(data.count) 字节）" }
        return String(collapsed.prefix(limit))
    }

    public static func cleanHTML(_ raw: String) -> String {
        var text = raw
        text = text.replacingOccurrences(of: #"(?i)<br\s*/?>"#, with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: #"(?i)</p\s*>"#, with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        let entities: [(String, String)] = [
            ("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"),
            ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'")
        ]
        for (needle, replacement) in entities {
            text = text.replacingOccurrences(of: needle, with: replacement)
        }
        text = text.replacingOccurrences(of: #"[ \t]+\n"#, with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func findWebsiteURL(in texts: [String]) -> String? {
        let pattern = #"https?://[^\s"'<>]+/website(?:\?[^\s"'<>]*)?"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        for text in texts {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            guard let match = regex.firstMatch(in: text, options: [], range: range),
                  let swiftRange = Range(match.range, in: text) else { continue }
            return String(text[swiftRange])
        }
        return nil
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func httpString(_ value: String?) -> String? {
        guard let value = nonEmpty(value) else { return nil }
        let lower = value.lowercased()
        return (lower.hasPrefix("http://") || lower.hasPrefix("https://")) ? value : nil
    }

    private static func emojiCandidate(_ value: String?) -> String? {
        guard let value = nonEmpty(value) else { return nil }
        if value.lowercased().hasPrefix("http://") || value.lowercased().hasPrefix("https://") { return nil }
        guard value.count <= 4, !value.contains("/"), !value.contains(" ") else { return nil }
        return value
    }
}
