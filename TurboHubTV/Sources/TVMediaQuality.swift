import SwiftUI

/// Extracts the technical tags people look for on a resource name (原盘 ISO / 杜比视界 / HDR / 1080P / 杜比音效…).
enum TVMediaQualityParser {
    static func parse(_ raw: String) -> [String] {
        let text = raw.uppercased()
        var tags: [String] = []
        func add(_ value: String) {
            if !tags.contains(value) { tags.append(value) }
        }
        if text.contains("ISO") || text.contains("原盘") || text.contains("BLURAY") || text.contains("BLU-RAY") {
            add(text.contains("ISO") || text.contains("原盘") ? "原盘 ISO" : "蓝光")
        }
        if text.contains("REMUX") { add("REMUX") }
        if text.contains("2160P") || text.contains("4K") || text.contains("UHD") { add("4K") }
        else if text.contains("1080P") || text.contains("1080I") { add("1080P") }
        else if text.contains("720P") { add("720P") }
        if text.contains("8K") { add("8K") }
        if text.contains("DOLBY VISION") || text.contains("DOLBYVISION") || text.contains("DOVI") || text.contains("杜比视界") || text.contains(" DV ") || text.contains("[DV") || text.contains(" DV[") || text.hasSuffix(" DV") {
            add("杜比视界")
        }
        if text.contains("HDR10+") { add("HDR10+") }
        else if text.contains("HDR10") || text.contains("HDR") { add("HDR") }
        else if text.contains("SDR") { add("SDR") }
        if text.contains("ATMOS") || text.contains("杜比全景声") || text.contains("DOLBY AUDIO") { add("杜比音效") }
        else if text.contains("EAC3") || text.contains("E-AC3") || text.contains("DD+") || text.contains("DDP") || text.contains("AC3") || text.contains("AC-3") || text.contains("DD5.1") || text.contains("DOLBY DIGITAL") || text.contains("杜比音效") {
            add("杜比音效")
        }
        if text.contains("TRUEHD") { add("TrueHD") }
        if text.contains("DTS-HD") || text.contains("DTSHD") || text.contains("DTS-HD MA") { add("DTS-HD") }
        else if text.contains("DTS") { add("DTS") }
        if text.contains("LPCM") || text.contains("PCM") { add("LPCM") }
        if text.contains("FLAC") { add("FLAC") }
        if text.contains("AAC") { add("AAC") }
        if text.contains("HEVC") || text.contains("H.265") || text.contains("H265") || text.contains("X265") { add("HEVC") }
        else if text.contains("AV1") { add("AV1") }
        else if text.contains("AVC") || text.contains("H.264") || text.contains("H264") || text.contains("X264") { add("H.264") }
        if text.contains("10BIT") || text.contains("10-BIT") { add("10bit") }
        if text.contains("60FPS") || text.contains("60帧") { add("60fps") }
        if text.contains("23.976") { add("23.976fps") }
        if text.contains("简繁") || text.contains("简中") || text.contains("繁中") || text.contains("中字") || text.contains("中英") { add("中字") }
        if text.contains("内封") { add("内封字幕") }
        if text.contains("外挂") { add("外挂字幕") }
        if text.contains("国语音轨") || text.contains("上译国语") || text.contains("国语") { add("国语") }
        if text.contains("粤语") { add("粤语") }
        if text.contains(".MKV") || text.contains(" MKV") { add("MKV") }
        if text.contains(".MP4") || text.contains(" MP4") { add("MP4") }
        return tags
    }

    static func color(for tag: String) -> Color {
        if tag.contains("杜比视界") || tag.contains("HDR") { return Color(hex: 0xA78BFA) }
        if tag.contains("杜比音效") || tag.contains("TrueHD") || tag.contains("DTS") || tag.contains("LPCM") { return Color(hex: 0x4D9EEA) }
        if tag.contains("4K") || tag.contains("原盘") || tag.contains("ISO") { return Color.thAccent }
        if tag.contains("1080P") || tag.contains("720P") { return Color.thGreen }
        if tag.contains("中字") || tag.contains("国语") || tag.contains("粤语") { return Color(hex: 0xE8B05C) }
        return Color.thSecondary
    }
}

struct TVQualityChips: View {
    let tokens: [String]
    var compact: Bool = false
    var limit: Int = 6

    var body: some View {
        if !tokens.isEmpty {
            HStack(spacing: compact ? 5 : 8) {
                ForEach(Array(tokens.prefix(limit)), id: \.self) { tag in
                    Text(tag)
                        .font(.system(size: compact ? 11 : 15, weight: .bold))
                        .foregroundStyle(TVMediaQualityParser.color(for: tag))
                        .padding(.horizontal, compact ? 6 : 10)
                        .frame(height: compact ? 21 : 32)
                        .background(TVMediaQualityParser.color(for: tag).opacity(0.16), in: RoundedRectangle(cornerRadius: compact ? 5 : 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: compact ? 5 : 8, style: .continuous)
                                .strokeBorder(TVMediaQualityParser.color(for: tag).opacity(0.55), lineWidth: 0.7)
                        )
                        .lineLimit(1)
                }
                if tokens.count > limit {
                    Text("+\(tokens.count - limit)")
                        .font(.system(size: compact ? 11 : 14, weight: .bold))
                        .foregroundStyle(Color.thSecondary)
                }
            }
        }
    }
}
