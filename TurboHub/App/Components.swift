import SwiftUI

// MARK: - Poster helpers

private struct PosterOriginKey: EnvironmentKey {
    static let defaultValue: String? = nil
}

extension EnvironmentValues {
    var posterOrigin: String? {
        get { self[PosterOriginKey.self] }
        set { self[PosterOriginKey.self] = newValue }
    }
}

enum ImageURL {
    static func resolve(_ raw: String?, origin: String? = nil) -> URL? {
        guard var text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        if text.hasPrefix("//") { text = "https:" + text }
        if text.lowercased().hasPrefix("http://") || text.lowercased().hasPrefix("https://") {
            return URL(string: text)
        }
        if text.hasPrefix("/"), let origin, !origin.isEmpty {
            var base = origin
            while base.hasSuffix("/") { base.removeLast() }
            return URL(string: base + text)
        }
        return nil
    }
}

struct PosterImage: View {
    let rawURL: String?
    @Environment(\.posterOrigin) private var origin

    var body: some View {
        if let url = ImageURL.resolve(rawURL, origin: origin) {
            AsyncImage(url: url, transaction: Transaction(animation: .easeInOut(duration: 0.28))) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFill()
                case .failure:
                    placeholder
                case .empty:
                    placeholder.overlay(ProgressView().tint(.white.opacity(0.5)).scaleEffect(0.7))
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
            LinearGradient(
                colors: [Color(hex: 0x3A2A41), Color(hex: 0x211A2B)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: "sparkles.tv")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(Color.white.opacity(0.20))
        }
    }
}

struct PosterCard: View {
    let item: MediaItem
    var large: Bool = false
    var siteKey: String? = nil
    @Environment(AppModel.self) private var app

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear
                .aspectRatio(large ? 0.70 : 0.67, contentMode: .fit)
                .overlay(PosterImage(rawURL: resolvedPoster))
                .clipped()

            LinearGradient(
                colors: [.clear, .black.opacity(0.10), .black.opacity(0.80)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(maxHeight: .infinity, alignment: .bottom)
            .allowsHitTesting(false)

            if let rating = resolvedRating {
                Text(String(format: "★ %.1f", rating))
                    .font(.system(size: large ? 12 : 10, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .frame(height: large ? 25 : 21)
                    .background(Color.black.opacity(0.62), in: Capsule(style: .continuous))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(.horizontal, large ? 11 : 8)
                    .padding(.top, large ? 10 : 8)
            }

            VStack(alignment: .leading, spacing: large ? 5 : 3) {
                Text(resolvedTitle)
                    .font(.system(size: large ? 17 : 13.5, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .shadow(color: .black.opacity(0.55), radius: 4, x: 0, y: 1)
                if let line = posterSubtitle {
                    Text(line)
                        .font(.system(size: large ? 12 : 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, large ? 13 : 9)
            .padding(.bottom, large ? 12 : 9)
        }
        .background(Color(hex: 0x1C1724))
        .clipShape(RoundedRectangle(cornerRadius: large ? 20 : 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: large ? 20 : 16, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8)
        )
        .shadow(color: Color.black.opacity(0.34), radius: large ? 18 : 12, x: 0, y: large ? 12 : 8)
        .scaleEffect(isFocused ? 1.065 : 1)
        .shadow(color: isFocused ? Color.thAccent.opacity(0.38) : .clear, radius: isFocused ? 28 : 0, x: 0, y: 14)
        .animation(.spring(response: 0.28, dampingFraction: 0.72), value: isFocused)
    }

    @Environment(\.isFocused) private var isFocused: Bool

    private var hasHubKey: Bool {
        guard let siteKey else { return false }
        return !siteKey.isEmpty
    }

    private var resolvedPoster: String? {
        guard let siteKey, !siteKey.isEmpty else { return item.poster }
        return app.tvMetadata.posterURL(for: item, siteKey: siteKey)
    }

    private var resolvedTitle: String {
        guard let siteKey, !siteKey.isEmpty else { return item.title }
        return app.tvMetadata.displayTitle(for: item, siteKey: siteKey)
    }

    private var resolvedRating: Double? {
        guard let siteKey, !siteKey.isEmpty,
              let rating = app.tvMetadata.displayRating(for: item, siteKey: siteKey), rating > 0 else { return nil }
        return rating
    }

    private var posterSubtitle: String? {
        let yearValue: String?
        if hasHubKey, let siteKey, let cached = app.tvMetadata.displayYear(for: item, siteKey: siteKey), !cached.isEmpty {
            yearValue = cached
        } else if let year = item.year, !year.isEmpty {
            yearValue = year
        } else {
            yearValue = nil
        }
        if let remarks = item.remarks?.trimmingCharacters(in: .whitespacesAndNewlines), !remarks.isEmpty {
            if remarks.contains("评分") { return remarks }
            if let year = yearValue, !year.isEmpty, !remarks.contains(year) {
                return "\(remarks) · \(year)"
            }
            return remarks
        }
        if let year = yearValue, !year.isEmpty { return year }
        return item.typeName
    }
}

// MARK: - Quality badges

enum BadgeParser {
    private static let knownTokens = [
        "4K", "8K", "DV", "HDR", "ATMOS", "DTS", "蓝光", "原盘", "原画", "极速",
        "高清", "中字", "夸克", "115", "百度", "官方", "杜比", "臻彩", "4K原盘", "HDR10"
    ]

    static func tags(fromLine name: String) -> [String] {
        let separators = CharacterSet(charactersIn: "·|/、,，()（）[]【】 ")
        let pieces = name.components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var tags: [String] = []
        for piece in pieces {
            let upper = piece.uppercased()
            let exact = knownTokens.filter { upper == $0.uppercased() || upper == $0.uppercased() + "原盘" }
            if !exact.isEmpty {
                for token in exact where !tags.contains(where: { $0.caseInsensitiveCompare(token) == .orderedSame }) {
                    tags.append(token)
                }
                continue
            }
            let embedded = knownTokens
                .filter { $0.count >= 2 && piece.range(of: $0, options: .caseInsensitive) != nil }
                .sorted { $0.count > $1.count }
            if !embedded.isEmpty {
                for token in embedded {
                    if token == "原盘" && tags.contains("4K") && upper.contains("4K原盘") { continue }
                    if !tags.contains(where: { $0.caseInsensitiveCompare(token) == .orderedSame }) {
                        tags.append(token)
                    }
                }
            } else if tags.count < 3 {
                tags.append(String(piece.prefix(6)))
            }
            if tags.count >= 4 { break }
        }
        if tags.isEmpty { tags = ["线路"] }
        return Array(tags.prefix(3))
    }

    static func color(for index: Int) -> Color {
        switch index % 4 {
        case 0: return Color(hex: 0x4D9EEA)
        case 1: return Color(hex: 0xD7D2DB)
        case 2: return Color(hex: 0xE8B05C)
        default: return Color(hex: 0x9A86EE)
        }
    }

    static func qualityTokens(in name: String) -> [String] {
        let upper = name.uppercased()
        var tokens: [String] = []
        for token in knownTokens.sorted(by: { $0.count > $1.count }) {
            guard upper.contains(token.uppercased()) else { continue }
            if tokens.contains(where: { $0.caseInsensitiveCompare(token) == .orderedSame }) { continue }
            tokens.append(token)
            if tokens.count >= 4 { break }
        }
        return tokens
    }
}

struct QualityBadgeRow: View {
    let tags: [String]

    var body: some View {
        HStack(spacing: 5) {
            ForEach(Array(tags.enumerated()), id: \.offset) { index, tag in
                InfoBadge(text: tag, color: BadgeParser.color(for: index))
            }
        }
    }
}

struct EpisodeOrderBadge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .heavy))
            .foregroundStyle(Color(hex: 0x1D1408))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 7)
            .frame(height: 22)
            .background(Color.thAccent, in: Capsule(style: .continuous))
    }
}

// MARK: - Connection diagnostics

struct InspectionStepsCard: View {
    let steps: [InspectionStep]
    var title: String = "连接诊断"

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title)
                    .font(.thHeadline(15))
                    .foregroundStyle(Color.thText)
                Spacer()
                Text(summary)
                    .font(.thCaption(12))
                    .foregroundStyle(Color.thTertiary)
            }
            .padding(.horizontal, 16)
            .padding(.top, 15)
            .padding(.bottom, 9)

            ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                if index > 0 {
                    Divider().overlay(Color.white.opacity(0.07)).padding(.leading, 48)
                }
                InspectionStepRow(step: step)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
            }
            .padding(.bottom, 6)
        }
        .glassCard(radius: 22)
    }

    private var summary: String {
        let failures = steps.filter { $0.state == .failure }.count
        let warnings = steps.filter { $0.state == .warning }.count
        if failures > 0 { return "\(failures) 项失败" }
        if warnings > 0 { return "\(warnings) 项提示" }
        return "\(steps.count) 项"
    }
}

struct InspectionStepRow: View {
    let step: InspectionStep

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: iconName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(iconColor)
                .frame(width: 21, height: 21)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(step.title)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(step.state == .skipped ? Color.thSecondary : Color.thText)
                    if let duration = formattedDuration {
                        Text(duration)
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(Color.thTertiary)
                    }
                }
                if let detail = step.detail, !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color.thSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var formattedDuration: String? {
        guard let ms = step.durationMs else { return nil }
        if ms < 1000 { return "\(ms) ms" }
        return String(format: "%.1f s", Double(ms) / 1000.0)
    }

    private var iconName: String {
        switch step.state {
        case .success: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .failure: return "xmark.octagon.fill"
        case .skipped: return "minus.circle"
        case .running: return "arrow.triangle.2.circlepath"
        case .pending: return "circle.dotted"
        }
    }

    private var iconColor: Color {
        switch step.state {
        case .success: return Color.thGreen
        case .warning: return Color.thAccent
        case .failure: return Color.thRed
        case .skipped: return Color.thTertiary
        case .running, .pending: return Color.thSecondary
        }
    }
}

// MARK: - Thin row for settings-style cards

struct SettingsRow: View {
    let icon: String
    let title: String
    let subtitle: String
    var iconColor: Color = .thAccent
    var trailingText: String?
    var showChevron: Bool = true
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(iconColor)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color.thText)
                    Text(subtitle)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color.thSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                if let trailingText {
                    Text(trailingText)
                        .font(.thCaption(12))
                        .foregroundStyle(Color.thTertiary)
                }
                if showChevron {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.thTertiary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct SettingsCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            content
        }
        .glassCard(radius: 24)
    }
}

struct RowDivider: View {
    var body: some View {
        Divider()
            .overlay(Color.white.opacity(0.08))
            .padding(.leading, 56)
    }
}

// MARK: - Flow helpers

struct WrappingLabel: View {
    let text: String
    var color: Color = .thSecondary

    var body: some View {
        Text(text)
            .font(.system(size: 12.5))
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }
}
