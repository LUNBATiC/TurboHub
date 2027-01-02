import SwiftUI

/// tvOS favorite picker: favorite the whole title, the selected line, or individual episodes.
struct TVFavoritePickerView: View {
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
            PosterAmbientBackground(posterURL: nil, style: .settings)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("收藏")
                                .font(.system(size: 42, weight: .bold))
                                .foregroundStyle(Color.white)
                            Text(item.title)
                                .font(.system(size: 20, weight: .medium))
                                .foregroundStyle(Color.thSecondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Button("完成") { dismiss() }
                            .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                    }

                    favoriteTile(
                        icon: "film",
                        title: "收藏整部影片",
                        subtitle: "\(siteName) · \(item.title)",
                        active: titleFavorited
                    ) {
                        app.toggleFavorite(item: item, siteKey: route.siteKey, siteName: siteName, scope: .title, line: nil, episode: nil)
                    }

                    if let line = currentLine {
                        if lines.count > 1 {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("选择线路")
                                    .font(.system(size: 22, weight: .bold))
                                    .foregroundStyle(Color.white)
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 12) {
                                        ForEach(Array(lines.enumerated()), id: \.element.id) { index, candidate in
                                            Button {
                                                lineIndex = index
                                            } label: {
                                                Text(candidate.name)
                                                    .font(.system(size: 19, weight: .semibold))
                                                    .foregroundStyle(Color.white)
                                                    .padding(.horizontal, 18)
                                                    .frame(height: 48)
                                                    .background(
                                                        TVGlassSurface(
                                                            shape: Capsule(style: .continuous),
                                                            prominent: index == lineIndex
                                                        )
                                                    )
                                            }
                                            .buttonStyle(TVCardButtonStyle(radius: 24, scale: 1.04)).focusEffectDisabled()
                                        }
                                    }
                                    .padding(.vertical, 4)
                                }
                            }
                        }

                        favoriteTile(
                            icon: "rectangle.stack",
                            title: "收藏当前线路",
                            subtitle: line.name,
                            active: lineFavorited
                        ) {
                            app.toggleFavorite(item: item, siteKey: route.siteKey, siteName: siteName, scope: .line, line: line, episode: nil)
                        }

                        let episodes = orderedEpisodes(for: line)
                        if !episodes.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("收藏指定剧集")
                                    .font(.system(size: 22, weight: .bold))
                                    .foregroundStyle(Color.white)
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300, maximum: 420), spacing: 14)], spacing: 14) {
                                    ForEach(Array(episodes.enumerated()), id: \.element.id) { index, episode in
                                        episodeButton(line: line, episode: episode, index: index)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 40)
                .padding(.vertical, 34)
                .padding(.bottom, 40)
            }
        }
        .preferredColorScheme(.dark)
    }

    private func favoriteTile(icon: String, title: String, subtitle: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 18) {
                Image(systemName: active ? "bookmark.fill" : icon)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 36)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 23, weight: .bold))
                        .foregroundStyle(Color.white)
                    Text(subtitle)
                        .font(.system(size: 17))
                        .foregroundStyle(Color.thSecondary)
                        .lineLimit(2)
                }
                Spacer()
                Text(active ? "已收藏" : "收藏")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 16)
                    .frame(height: 40)
                    .background(
                        TVGlassSurface(
                            shape: Capsule(style: .continuous),
                            prominent: active
                        )
                    )
            }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .tvGlassCard(radius: 24, tint: Color(hex: 0x2A2038), tintOpacity: 0.62)
        }
        .buttonStyle(TVCardButtonStyle(radius: 24, scale: 1.03)).focusEffectDisabled()
    }

    private func episodeButton(line: PlayLine, episode: Episode, index: Int) -> some View {
        let favorited = app.isFavorited(siteKey: route.siteKey, itemID: item.id, scope: .episode, lineFlag: line.flag, episodeID: episode.episodeID)
        let order = EpisodeOrderResolver.info(for: episode.name, index: index)
        let history = app.latestHistoryEntry(siteKey: route.siteKey, itemID: item.id, lineFlag: line.flag, episodeID: episode.episodeID)
        return Button {
            app.toggleFavorite(item: item, siteKey: route.siteKey, siteName: siteName, scope: .episode, line: line, episode: episode)
        } label: {
            HStack(spacing: 12) {
                Text(order.displayLabel)
                    .font(.system(size: 15, weight: .heavy))
                    .foregroundStyle(Color(hex: 0x1D1408))
                    .padding(.horizontal, 9)
                    .frame(height: 28)
                    .background(Color.thAccent, in: Capsule(style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(episode.name)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if let history {
                        Text(historyStatus(history))
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(history.completed == true ? Color.thGreen : (history.progressSeconds != nil ? Color.thAccent : Color.thSecondary))
                    }
                }
                Spacer(minLength: 6)
                Image(systemName: favorited ? "bookmark.fill" : "bookmark")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(favorited ? Color.white : Color.thSecondary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                TVGlassSurface(
                    shape: RoundedRectangle(cornerRadius: TVGlassStyle.radius, style: .continuous),
                    prominent: favorited
                )
            )
        }
        .buttonStyle(TVCardButtonStyle(radius: 18, scale: 1.035)).focusEffectDisabled()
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
