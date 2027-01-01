import Foundation

enum HomeSectionKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case hot
    case latest
    case watching

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hot: return "热门推荐"
        case .latest: return "最新更新"
        case .watching: return "正在追剧"
        }
    }

    var subtitle: String {
        switch self {
        case .hot: return "站点首页推荐的热门内容"
        case .latest: return "当前站点返回的最新条目"
        case .watching: return "来自观看记录的最近追剧"
        }
    }

    var iconName: String {
        switch self {
        case .hot: return "flame.fill"
        case .latest: return "clock.arrow.circlepath"
        case .watching: return "play.rectangle.on.rectangle.fill"
        }
    }
}

struct HomeSectionPreference: Codable, Hashable, Identifiable, Sendable {
    var section: HomeSectionKind
    var visible: Bool

    var id: String { section.rawValue }
}

enum HomeLayoutStore {
    static let storageKey = "TurboHub.homeLayout.v1"

    static var defaultPreferences: [HomeSectionPreference] {
        HomeSectionKind.allCases.map { HomeSectionPreference(section: $0, visible: true) }
    }

    static func normalized(_ preferences: [HomeSectionPreference]) -> [HomeSectionPreference] {
        var result: [HomeSectionPreference] = []
        var seen = Set<HomeSectionKind>()
        for preference in preferences where !seen.contains(preference.section) {
            result.append(preference)
            seen.insert(preference.section)
        }
        for section in HomeSectionKind.allCases where !seen.contains(section) {
            result.append(HomeSectionPreference(section: section, visible: true))
        }
        return result
    }

    static func load() -> [HomeSectionPreference] {
        guard let raw = UserDefaults.standard.string(forKey: storageKey),
              let data = raw.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([HomeSectionPreference].self, from: data),
              !decoded.isEmpty else {
            return defaultPreferences
        }
        return normalized(decoded)
    }

    static func save(_ preferences: [HomeSectionPreference]) {
        let normalized = normalized(preferences)
        guard let data = try? JSONEncoder().encode(normalized),
              let raw = String(data: data, encoding: .utf8) else { return }
        UserDefaults.standard.set(raw, forKey: storageKey)
    }
}
