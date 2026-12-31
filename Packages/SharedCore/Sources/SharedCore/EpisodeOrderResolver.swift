import Foundation

/// How an episode should be labelled in the episode grid.
///
/// Sources such as pan libraries return file names like `[8.5GB]Euphoria.S01E03.Made.You.Look.2160p.mkv`
/// without a separate episode-number field. This parser extracts an explicit episode marker from the file name when
/// possible and otherwise falls back to the position in the list, so the grid can show a clear episode badge.
public struct EpisodeOrderInfo: Equatable, Sendable {
    public let orderIndex: Int
    public let season: Int?
    public let episode: Int?
    public let explicitLabel: String?
    public let displayLabel: String

    public var isExplicit: Bool { explicitLabel != nil }

    public init(orderIndex: Int, season: Int?, episode: Int?, explicitLabel: String?, displayLabel: String) {
        self.orderIndex = orderIndex
        self.season = season
        self.episode = episode
        self.explicitLabel = explicitLabel
        self.displayLabel = displayLabel
    }
}

public enum EpisodeOrderResolver {
    /// Builds a display label for one episode. Explicit markers in the file name win (for example `S01E03`,
    /// `第 3 集`, `EP03`); otherwise the label falls back to `第 N 集` using the list position.
    public static func info(for name: String, index: Int) -> EpisodeOrderInfo {
        let position = max(0, index)
        let fallback = "第 \(position + 1) 集"
        let normalized = normalize(name)
        if let parsed = explicitMarker(in: normalized) {
            return EpisodeOrderInfo(
                orderIndex: position,
                season: parsed.season,
                episode: parsed.episode,
                explicitLabel: parsed.label,
                displayLabel: parsed.label
            )
        }
        return EpisodeOrderInfo(
            orderIndex: position,
            season: nil,
            episode: nil,
            explicitLabel: nil,
            displayLabel: fallback
        )
    }

    /// Returns the original indices sorted by parsed season/episode when every episode has an explicit number.
    /// Mixed lists (for example extras without numbers) keep their source order.
    public static func orderedIndices(forNames names: [String]) -> [Int]? {
        guard names.count > 1 else { return nil }
        var rows: [(index: Int, season: Int, episode: Int)] = []
        rows.reserveCapacity(names.count)
        for (index, name) in names.enumerated() {
            let parsed = info(for: name, index: index)
            guard let episode = parsed.episode else { return nil }
            rows.append((index, parsed.season ?? 1, episode))
        }
        return rows.sorted { lhs, rhs in
            if lhs.season != rhs.season { return lhs.season < rhs.season }
            if lhs.episode != rhs.episode { return lhs.episode < rhs.episode }
            return lhs.index < rhs.index
        }.map(\.index)
    }

    // MARK: - Internals

    private struct ParsedMarker {
        var season: Int?
        var episode: Int
        var label: String
    }

    private static func explicitMarker(in text: String) -> ParsedMarker? {
        // S01E03 / S1.E3 / S01_EP03
        if let groups = firstGroups(#"(?:^|[^a-zA-Z0-9])[Ss](\d{1,2})[\s._-]*[Ee](?:[Pp])?[\s._-]?(\d{1,3})(?![0-9])"#, in: text),
           groups.count >= 3,
           let season = Int(groups[1]),
           let episode = Int(groups[2]) {
            let label = String(format: "S%02dE%02d", season, episode)
            return ParsedMarker(season: season, episode: episode, label: label)
        }

        // Episode 3 / Episode.03
        if let groups = firstGroups(#"(?:^|[^a-zA-Z0-9])[Ee]pisode[\s._-]?(\d{1,3})(?![0-9])"#, in: text),
           groups.count >= 2,
           let episode = Int(groups[1]) {
            return ParsedMarker(season: 1, episode: episode, label: "第 \(episode) 集")
        }

        // EP03 / E03
        if let groups = firstGroups(#"(?:^|[^a-zA-Z0-9])(?:[Ee][Pp]?|[Ee])[\s._-]?(\d{1,3})(?![0-9])"#, in: text),
           groups.count >= 2,
           let episode = Int(groups[1]) {
            return ParsedMarker(season: 1, episode: episode, label: "第 \(episode) 集")
        }

        // 第3集 / 第 03 话 / 第十二期
        if let groups = firstGroups(#"第\s*([0-9]{1,4}|[零〇一二两三四五六七八九十百]{1,6})\s*([集话話期回])"#, in: text),
           groups.count >= 3 {
            if let episode = parseNumber(groups[1]) {
                let counter = groups[2].isEmpty ? "集" : groups[2]
                return ParsedMarker(season: 1, episode: episode, label: "第 \(episode) \(counter)")
            }
        }

        // 1x03 (common TV naming)
        if let groups = firstGroups(#"(?:^|[^0-9])(\d{1,2})[xX](\d{1,3})(?![0-9])"#, in: text),
           groups.count >= 3,
           let season = Int(groups[1]),
           let episode = Int(groups[2]) {
            let label = String(format: "S%02dE%02d", season, episode)
            return ParsedMarker(season: season, episode: episode, label: label)
        }

        return nil
    }

    private static func firstGroups(_ pattern: String, in text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range) else { return nil }
        return (0..<match.numberOfRanges).map { index in
            guard let swiftRange = Range(match.range(at: index), in: text) else { return "" }
            return String(text[swiftRange])
        }
    }

    private static func normalize(_ text: String) -> String {
        var output = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            let value = scalar.value
            if (0xFF10...0xFF19).contains(value) || (0xFF21...0xFF3A).contains(value) || (0xFF41...0xFF5A).contains(value),
               let ascii = Unicode.Scalar(value - 0xFEE0) {
                output.append(ascii)
            } else {
                output.append(scalar)
            }
        }
        return String(output)
    }

    private static func parseNumber(_ raw: String) -> Int? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let value = Int(trimmed) { return value }
        let digits: [Character: Int] = [
            "零": 0, "〇": 0, "一": 1, "二": 2, "两": 2, "三": 3, "四": 4,
            "五": 5, "六": 6, "七": 7, "八": 8, "九": 9
        ]
        var total = 0
        var current = 0
        for character in trimmed {
            if let digit = digits[character] {
                current = digit
            } else if character == "十" {
                total += (current == 0 ? 1 : current) * 10
                current = 0
            } else if character == "百" {
                total += (current == 0 ? 1 : current) * 100
                current = 0
            } else {
                return nil
            }
        }
        return total + current
    }
}
