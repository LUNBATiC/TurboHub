import Foundation

/// Matches subtitle sidecar files in a cloud-drive line to the video episode they belong to.
/// Matching uses explicit episode markers first (S01E03 / 第3集 / E03), then normalized file-name matching.
public enum EpisodeSubtitleMatcher {
    /// Returns the best subtitle (preferring Chinese / ASS / SRT) for each video episodeID.
    public static func bestSubtitles(videos: [Episode], subtitles: [Episode]) -> [String: Episode] {
        guard !videos.isEmpty, !subtitles.isEmpty else { return [:] }
        let videoInfos = videos.enumerated().map { index, episode in
            VideoInfo(
                episode: episode,
                info: EpisodeOrderResolver.info(for: episode.name, index: index),
                normalizedName: normalizedBase(episode.name)
            )
        }
        var chosen: [String: (episode: Episode, score: Int)] = [:]
        for subtitle in subtitles {
            let subInfo = EpisodeOrderResolver.info(for: subtitle.name, index: 0)
            var candidates: [VideoInfo] = []
            if let episodeNumber = subInfo.episode {
                let sameNumber = videoInfos.filter { $0.info.episode == episodeNumber }
                if let subSeason = subInfo.season {
                    let sameSeason = sameNumber.filter { ($0.info.season ?? 1) == subSeason }
                    candidates = sameSeason.isEmpty ? sameNumber : sameSeason
                } else {
                    candidates = sameNumber
                }
            }
            if candidates.isEmpty {
                let subBase = normalizedBase(subtitle.name)
                if !subBase.isEmpty {
                    let exact = videoInfos.filter { $0.normalizedName == subBase }
                    if !exact.isEmpty {
                        candidates = exact
                    } else if subBase.count >= 3 {
                        candidates = videoInfos.filter { video in
                            !video.normalizedName.isEmpty &&
                                (subBase.contains(video.normalizedName) || video.normalizedName.contains(subBase))
                        }
                    }
                }
            }
            if candidates.isEmpty, videos.count == 1 {
                candidates = videoInfos
            }
            guard candidates.count == 1, let target = candidates.first else { continue }
            let score = subtitleScore(subtitle.name)
            if let existing = chosen[target.episode.episodeID] {
                if score > existing.score {
                    chosen[target.episode.episodeID] = (subtitle, score)
                }
            } else {
                chosen[target.episode.episodeID] = (subtitle, score)
            }
        }
        return chosen.mapValues(\.episode)
    }

    private struct VideoInfo {
        let episode: Episode
        let info: EpisodeOrderInfo
        let normalizedName: String
    }

    private static func normalizedBase(_ name: String) -> String {
        var text = name.lowercased()
        if let ext = MediaFileClassifier.fileExtension(of: text) {
            let suffix = "." + ext
            if text.hasSuffix(suffix) {
                text = String(text.dropLast(suffix.count))
            }
        }
        // Remove bracketed tags (sizes, languages, group names).
        let bracketPattern = #"\[[^\]]*\]|【[^】]*】|\([^)]*\)|（[^）]*）"#
        if let regex = try? NSRegularExpression(pattern: bracketPattern, options: []) {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            text = regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: " ")
        }
        // Remove common episode markers so the remaining base is comparable across sibling files.
        let markerPattern = #"(?i)(?:^|[^a-z0-9])s\d{1,2}[\s._-]*e(?:p)?\d{1,3}(?![0-9])|第\s*[0-9一二三四五六七八九十百]+\s*[集话話期回]|(?:^|[^a-z0-9])e(?:p)?\d{1,3}(?![0-9])|(?:^|[^0-9])\d{1,2}x\d{1,3}(?![0-9])"#
        if let regex = try? NSRegularExpression(pattern: markerPattern, options: []) {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            text = regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: " ")
        }
        let tokens = text.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { token in
                guard !token.isEmpty else { return false }
                if token.allSatisfy({ $0.isNumber }) { return false }
                return !noiseTokens.contains(token)
            }
        return tokens.joined(separator: " ")
    }

    private static let noiseTokens: Set<String> = [
        "4k", "8k", "2160p", "1080p", "720p", "480p", "uhd", "hdr", "hdr10", "dv", "dovi",
        "web", "webdl", "webrip", "bluray", "bdrip", "brrip", "remux", "x264", "x265", "h264",
        "h265", "hevc", "avc", "10bit", "8bit", "aac", "dts", "truehd", "atmos", "ddp", "flac",
        "chs", "cht", "chi", "zho", "zh", "eng", "en", "chinese", "english", "sub", "subs",
        "subtitle", "subtitles", "ass", "ssa", "srt", "vtt", "sup", "pgs", "forced", "default",
        "full", "gb", "mb", "kb", "mkv", "mp4", "mov", "ts", "avi", "flv", "iso", "m2ts",
        "中字", "中英", "双语", "简", "繁", "简体", "繁体", "字幕", "特效", "内封", "外挂", "英字"
    ]

    private static func subtitleScore(_ name: String) -> Int {
        let lower = name.lowercased()
        var score = 0
        if lower.contains("zh") || lower.contains("chs") || lower.contains("cht") || lower.contains("chi") ||
            lower.contains("chinese") || lower.contains("中") || lower.contains("简") || lower.contains("繁") {
            score += 40
        }
        if lower.contains("双语") || lower.contains("中英") || lower.contains("bilingual") || lower.contains("zh-en") || lower.contains("zh_en") {
            score += 20
        }
        if lower.contains("eng") || lower.contains("english") || lower.contains("英文") || lower.contains("英字") {
            score -= 5
        }
        if lower.hasSuffix(".ass") || lower.hasSuffix(".ssa") { score += 10 }
        else if lower.hasSuffix(".srt") { score += 6 }
        else if lower.hasSuffix(".vtt") { score += 4 }
        if lower.contains("forced") || lower.contains("特效") { score += 2 }
        return score
    }
}
