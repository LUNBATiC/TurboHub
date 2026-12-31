import Foundation

/// Classifies files inside cloud-drive resource packs so subtitle/nfo/image sidecars do not appear as episodes.
public enum MediaFileClassifier {
    public static let subtitleExtensions: Set<String> = [
        "srt", "ass", "ssa", "vtt", "sub", "idx", "sup", "pgs", "smi", "sami",
        "lrc", "usf", "dfxp", "ttml", "sbv", "stl", "scc", "itt", "mks", "mpl2", "psb"
    ]

    private static let otherSidecarExtensions: Set<String> = [
        "nfo", "txt", "jpg", "jpeg", "png", "webp", "bmp", "gif"
    ]

    /// Returns the final file extension, ignoring trailing whitespace and bracketed tags such as `[39.4MB]`.
    public static func fileExtension(of name: String) -> String? {
        var text = name.trimmingCharacters(in: .whitespacesAndNewlines)
        // Strip trailing tags/punctuation after the actual file name, for example `movie.mkv [4K]`.
        while let last = text.last, " \t\r\n])}）】」』".contains(last) {
            if last == "]" || last == ")" || last == "）" || last == "】" {
                if let openIndex = matchingOpeningIndex(for: last, in: text) {
                    text = String(text[..<openIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
                    continue
                }
            }
            text.removeLast()
        }
        guard let dot = text.lastIndex(of: ".") else { return nil }
        let ext = String(text[text.index(after: dot)...]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard ext.count >= 2, ext.count <= 6, ext.allSatisfy({ $0.isLetter || $0.isNumber }) else { return nil }
        return ext
    }

    public static func isSubtitleFile(name: String) -> Bool {
        guard let ext = fileExtension(of: name) else { return false }
        return subtitleExtensions.contains(ext)
    }

    public static func subtitleExtension(of name: String) -> String? {
        guard let ext = fileExtension(of: name), subtitleExtensions.contains(ext) else { return nil }
        return ext
    }

    public static func isSidecarFile(name: String) -> Bool {
        guard let ext = fileExtension(of: name) else { return false }
        return subtitleExtensions.contains(ext) || otherSidecarExtensions.contains(ext)
    }

    /// Extracts a human-readable file size such as `24.5 GB` from names like `[24.5 GB] 黑道家族...`.
    public static func sizeLabel(from name: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"(?i)\[\s*(\d+(?:\.\d+)?)\s*(TB|GB|MB|KB|B)\s*\]"#, options: []) else {
            return nil
        }
        let range = NSRange(name.startIndex..<name.endIndex, in: name)
        guard let match = regex.firstMatch(in: name, options: [], range: range),
              match.numberOfRanges >= 3,
              let numberRange = Range(match.range(at: 1), in: name),
              let unitRange = Range(match.range(at: 2), in: name) else {
            return nil
        }
        let unit = String(name[unitRange]).uppercased()
        return "\(name[numberRange]) \(unit)"
    }

    private static func matchingOpeningIndex(for closing: Character, in text: String) -> String.Index? {
        let opening: Character
        switch closing {
        case "]": opening = "["
        case ")": opening = "("
        case "）": opening = "（"
        case "】": opening = "【"
        default: return nil
        }
        guard let closeIndex = text.lastIndex(of: closing) else { return nil }
        guard let openIndex = text[..<closeIndex].lastIndex(of: opening) else { return nil }
        return openIndex
    }
}
