import SwiftUI

/// Favorite a whole title, the selected line, or individual episodes. Progress shown elsewhere comes only from
/// player callbacks; this sheet never writes progress.
struct FavoritePickerSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    let route: MediaRoute
    let item: MediaItem
    let siteName: String
    let lines: [PlayLine]
    @State private var lineIndex: Int

    init(route: MediaRoute, item: MediaItem, siteName: String, lines: [PlayLine], initialLineIndex: Int) {
        self.route = route
        self.item = item
        self.siteName = siteName
        self.lines = lines
        _lineIndex = State(initialValue: lines.isEmpty ? 0 : min(max(initialLineIndex, 0), lines.count - 1))
    }

    private var currentLine: PlayLine? {
        guard !lines.isEmpty else { return nil }
        return lines[min(max(lineIndex, 0), lines.count - 1)]
    }

    private var titleFavorited: Bool {
        app.isFavorited(siteKey: route.siteKey, itemID: item.id, scope: .title)
    }

    private var lineFavorited: Bool {
        guard let line = currentLine else { return false }
        return app.isFavorited(siteKey: route.siteKey, itemID: item.id, scope: .line, lineFlag: line.flag)
    }

    var body: some View {
        ZStack {
            AmbientBackground(style: .plain).ignoresSafeArea()
            VStack(spacing: 12) {
                Capsule()
                    .fill(Color.white.opacity(0.22))
                    .frame(width: 38, height: 5)
                    .padding(.top, 8)
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("收藏")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(Color.thText)
                        Text(item.title)
                            .font(.system(size: 12.5))
                            .foregroundStyle(Color.thSecondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button("完成") { dismiss() }
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Color.thAccent)
                }
                .padding(.horizontal, 2)

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 11) {
                        favoriteRow(
                            icon: "film",
                            title: "收藏整部影片",
                            subtitle: "\(siteName) · \(item.title)",
                            active: titleFavorited
                        ) {
                            app.toggleFavorite(item: item, siteKey: route.siteKey, siteName: siteName, scope: .title, line: nil, episode: nil)
                        }

                        if let line = currentLine {
                            if lines.count > 1 {
                                Menu {
                                    ForEach(Array(lines.enumerated()), id: \.element.id) { index, candidate in
                                        Button {
                                            lineIndex = index
                                        } label: {
                                            if index == lineIndex {
                                                Label(candidate.name, systemImage: "checkmark")
                                            } else {
                                                Text(candidate.name)
                                            }
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "list.bullet")
                                        Text(line.name).lineLimit(1)
                                        Spacer()
                                        Image(systemName: "chevron.down")
                                            .font(.system(size: 10, weight: .bold))
                                    }
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(Color.thText)
                                    .padding(.horizontal, 13)
                                    .frame(height: 40)
                                    .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8))
                                }
                            }

                            favoriteRow(
                                icon: "rectangle.stack",
                                title: "收藏当前线路",
                                subtitle: line.name,
                                active: lineFavorited
                            ) {
                                app.toggleFavorite(item: item, siteKey: route.siteKey, siteName: siteName, scope: .line, line: line, episode: nil)
                            }

                            let episodes = orderedEpisodes(for: line)
                            if !episodes.isEmpty {
                                Text("收藏指定剧集")
                                    .font(.system(size: 13.5, weight: .bold))
                                    .foregroundStyle(Color.thText)
                                    .padding(.top, 3)
                                LazyVStack(spacing: 7) {
                                    ForEach(Array(episodes.enumerated()), id: \.element.id) { index, episode in
                                        episodeRow(line: line, episode: episode, index: index)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.bottom, 24)
                }
                Text("收藏只保存在本机；播放进度与已看完状态只展示外部播放器回调写入的数据。")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.thTertiary)
                    .multilineTextAlignment(.center)
                    .padding(.bottom, 6)
            }
            .padding(.horizontal, 18)
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
    }

    private func favoriteRow(icon: String, title: String, subtitle: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: active ? "bookmark.fill" : icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(active ? Color.thAccent : Color.thText)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(Color.thText)
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.thSecondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 6)
                Text(active ? "已收藏" : "收藏")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(active ? Color.thAccent : Color.thText)
                    .padding(.horizontal, 11)
                    .frame(height: 30)
                    .glassPill(selected: active)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(radius: 18)
        }
        .buttonStyle(.plain)
    }

    private func episodeRow(line: PlayLine, episode: Episode, index: Int) -> some View {
        let favorited = app.isFavorited(siteKey: route.siteKey, itemID: item.id, scope: .episode, lineFlag: line.flag, episodeID: episode.episodeID)
        let order = EpisodeOrderResolver.info(for: episode.name, index: index)
        let history = app.latestHistoryEntry(siteKey: route.siteKey, itemID: item.id, lineFlag: line.flag, episodeID: episode.episodeID)
        return Button {
            app.toggleFavorite(item: item, siteKey: route.siteKey, siteName: siteName, scope: .episode, line: line, episode: episode)
        } label: {
            HStack(spacing: 9) {
                Text(order.displayLabel)
                    .font(.system(size: 11.5, weight: .heavy))
                    .foregroundStyle(Color(hex: 0x1D1408))
                    .padding(.horizontal, 7)
                    .frame(height: 22)
                    .background(Color.thAccent, in: Capsule(style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(episode.name)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.thText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if let history {
                        Text(historyStatus(history))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(history.completed == true ? Color.thGreen : (history.progressSeconds != nil ? Color.thAccent : Color.thTertiary))
                    }
                }
                Spacer(minLength: 4)
                Image(systemName: favorited ? "bookmark.fill" : "bookmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(favorited ? Color.thAccent : Color.thSecondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(favorited ? 0.10 : 0.045), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(favorited ? Color.thAccent.opacity(0.55) : Color.white.opacity(0.08), lineWidth: favorited ? 1.1 : 0.7))
        }
        .buttonStyle(.plain)
    }

    private func historyStatus(_ entry: PlaybackHistoryEntry) -> String {
        if entry.completed == true { return "已看完" }
        if let progress = entry.progressSeconds, progress > 0 {
            let total = Int(progress)
            return String(format: "看到 %d:%02d", total / 60, total % 60)
        }
        return "仅记录打开"
    }

    private func orderedEpisodes(for line: PlayLine) -> [Episode] {
        let videos = line.episodes.filter { !MediaFileClassifier.isSidecarFile(name: $0.name) }
        if let indices = EpisodeOrderResolver.orderedIndices(forNames: videos.map(\.name)) {
            return indices.compactMap { index in
                (index >= 0 && index < videos.count) ? videos[index] : nil
            }
        }
        return videos
    }
}
