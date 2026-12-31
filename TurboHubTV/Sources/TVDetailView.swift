import SwiftUI

struct TVEpisodePlaybackTarget: Identifiable {
    let id = UUID()
    let line: PlayLine
    let episode: Episode
    let item: MediaItem
    let orderIndex: Int
}

struct TVDetailView: View {
    let route: MediaRoute

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var detail: MediaDetail?
    @State private var isLoading = true
    @State private var error: SourceFailure?
    @State private var selectedLineIndex = 0
    @State private var playbackTarget: TVEpisodePlaybackTarget?
    @State private var tmdbDetails: TMDBDetails?
    @State private var tmdbLoading = false
    @State private var didLoad = false

    private var session: ActiveSession? { app.session }
    private var site: OpenSite? {
        session?.sites.first { $0.key == route.siteKey } ?? session?.selectedSite
    }
    private var currentItem: MediaItem { detail?.item ?? route.item }
    private var lines: [PlayLine] { detail?.lines ?? [] }
    private var currentLine: PlayLine? {
        guard !lines.isEmpty else { return nil }
        return lines[min(max(selectedLineIndex, 0), lines.count - 1)]
    }

    var body: some View {
        ZStack {
            AmbientBackground(style: .detail)
                .ignoresSafeArea()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 24) {
                    HStack {
                        Button {
                            dismiss()
                        } label: {
                            Label("返回", systemImage: "chevron.left")
                        }
                        .buttonStyle(.bordered)
                        Spacer()
                        if tmdbLoading {
                            ProgressView()
                                .tint(Color.thAccent)
                        }
                        if tmdbDetails != nil {
                            InfoBadge(text: "TMDB 已匹配", color: .thGreen)
                        }
                    }

                    if isLoading {
                        TVSpinnerRow(text: "正在读取详情…")
                            .frame(maxWidth: .infinity)
                            .padding(.top, 80)
                    } else if let error {
                        TVFailureCard(
                            failure: error,
                            retry: { Task { await loadDetail() } },
                            secondaryTitle: "返回",
                            secondaryAction: { dismiss() }
                        )
                    } else if let detail {
                        hero(detail: detail)
                        actionRow(detail: detail)
                        linesSection(detail: detail)
                        episodesSection(detail: detail)
                    }
                }
                .padding(.horizontal, 66)
                .padding(.vertical, 30)
            }
        }
        .preferredColorScheme(.dark)
        .environment(\.posterOrigin, session?.posterOrigin)
        .task {
            guard !didLoad else { return }
            didLoad = true
            await loadDetail()
        }
        .sheet(item: $playbackTarget) { target in
            TVEpisodePlaybackSheet(route: route, target: target, tmdbDetails: tmdbDetails)
                .environment(app)
        }
    }

    // MARK: - Hero

    private func hero(detail: MediaDetail) -> some View {
        HStack(alignment: .top, spacing: 40) {
            ZStack {
                Color.clear
                    .frame(width: 300, height: 440)
                    .overlay(
                        PosterImage(rawURL: tmdbDetails?.posterURL ?? currentItem.poster)
                    )
                    .clipped()
            }
            .frame(width: 300, height: 440)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.45), radius: 26, x: 0, y: 14)

            VStack(alignment: .leading, spacing: 14) {
                Text(displayTitle)
                    .font(.system(size: 50, weight: .heavy))
                    .foregroundStyle(Color.thText)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 10) {
                    if let rating = tmdbDetails?.rating, rating > 0 {
                        InfoBadge(text: String(format: "TMDB %.1f", rating), color: .thGreen)
                    }
                    let tags = tagList(detail: detail)
                    QualityBadgeRow(tags: tags)
                }

                Text(metadataLine)
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(Color.thSecondary)
                    .lineLimit(2)

                if let overview = synopsisText(detail: detail) {
                    Text(overview)
                        .font(.system(size: 21))
                        .foregroundStyle(Color.thText.opacity(0.86))
                        .lineSpacing(4)
                        .lineLimit(6)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("站点没有提供简介")
                        .font(.system(size: 20))
                        .foregroundStyle(Color.thTertiary)
                }

                if let cast = tmdbDetails?.cast, !cast.isEmpty {
                    let names = cast.prefix(5).map(\.name).joined(separator: "、")
                    Text("演职员：\(names)")
                        .font(.system(size: 18))
                        .foregroundStyle(Color.thSecondary)
                        .lineLimit(2)
                }

                Spacer(minLength: 8)

                HStack(spacing: 12) {
                    if let line = currentLine, let first = orderedVideoEpisodes(for: line).first {
                        Button {
                            playbackTarget = TVEpisodePlaybackTarget(
                                line: line,
                                episode: first,
                                item: currentItem,
                                orderIndex: 0
                            )
                        } label: {
                            Label("播放 \(EpisodeOrderResolver.info(for: first.name, index: 0).displayLabel)", systemImage: "play.fill")
                                .font(.system(size: 22, weight: .bold))
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    if let url = session?.websiteURL {
                        Button {
                            app.path.append(.webCenter(url))
                        } label: {
                            Label("手机打开源设置中心", systemImage: "qrcode")
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func actionRow(detail: MediaDetail) -> some View {
        HStack(spacing: 14) {
            if lines.isEmpty {
                Text("这个条目没有可播放线路，可以在源设置中心确认网盘登录状态。")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(Color.thAccent)
            } else {
                Text("共 \(lines.count) 条线路")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(Color.thSecondary)
            }
            Spacer()
        }
    }

    // MARK: - Lines & episodes

    private func linesSection(detail: MediaDetail) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("播放线路")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(Color.thText)
            if lines.isEmpty {
                Text("暂无线路")
                    .font(.system(size: 20))
                    .foregroundStyle(Color.thSecondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                            let selected = index == selectedLineIndex
                            Button {
                                selectedLineIndex = index
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(line.name)
                                        .font(.system(size: 19, weight: .semibold))
                                        .foregroundStyle(selected ? Color(hex: 0x1D1408) : Color.thText)
                                        .lineLimit(1)
                                    Text("\(videoEpisodes(for: line).count) 集")
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(selected ? Color(hex: 0x1D1408).opacity(0.75) : Color.thSecondary)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(selected ? Color.thAccent : Color.white.opacity(0.10))
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private func episodesSection(detail: MediaDetail) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if let line = currentLine {
                let episodes = orderedVideoEpisodes(for: line)
                let hiddenSubtitles = subtitleEpisodes(for: line)
                let matched = matchedSubtitles(for: line)
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("选集")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(Color.thText)
                    Text("\(episodes.count) 集")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Color.thSecondary)
                    if EpisodeOrderResolver.orderedIndices(forNames: episodes.map(\.name)) != nil {
                        Text("按集数排序")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color.thAccent)
                    }
                    Spacer()
                    if !matched.isEmpty {
                        Text("匹配到 \(matched.count) 个外挂字幕")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(Color.thBlue)
                    }
                }

                if episodes.isEmpty {
                    Text("这条线路没有可播放的剧集")
                        .font(.system(size: 20))
                        .foregroundStyle(Color.thSecondary)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 260, maximum: 330), spacing: 20)], spacing: 22) {
                        ForEach(Array(episodes.enumerated()), id: \.element.id) { index, episode in
                            episodeCard(line: line, episode: episode, orderIndex: index)
                        }
                    }
                }

                if !hiddenSubtitles.isEmpty {
                    Text("已隐藏 \(hiddenSubtitles.count) 个字幕/附属文件\(matched.isEmpty ? "" : "；使用 Infuse 时会自动加载匹配的外挂字幕")")
                        .font(.system(size: 16))
                        .foregroundStyle(Color.thTertiary)
                }
            }
        }
    }

    private func episodeCard(line: PlayLine, episode: Episode, orderIndex: Int) -> some View {
        let order = EpisodeOrderResolver.info(for: episode.name, index: orderIndex)
        let tmdbEpisode = tmdbEpisode(for: episode, orderIndex: orderIndex)
        let entry = historyEntry(line: line, episode: episode)
        let thumbnail = tmdbEpisode?.stillURL ?? currentItem.poster
        let title = (tmdbEpisode?.title?.isEmpty == false) ? tmdbEpisode!.title! : episode.name
        let bottom = tmdbEpisode?.runtime.flatMap { $0 > 0 ? "\($0) 分钟" : nil } ?? MediaFileClassifier.sizeLabel(from: episode.name)
        return Button {
            playbackTarget = TVEpisodePlaybackTarget(line: line, episode: episode, item: currentItem, orderIndex: orderIndex)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                ZStack(alignment: .bottomLeading) {
                    Color.clear
                        .frame(height: 138)
                        .frame(maxWidth: .infinity)
                        .background(
                            PosterImage(rawURL: thumbnail)
                                .scaledToFill()
                        )
                        .clipped()
                        .overlay(
                            LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
                        )
                    HStack {
                        EpisodeOrderBadge(text: order.displayLabel)
                        Spacer(minLength: 4)
                        if let bottom {
                            Text(bottom)
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .frame(height: 24)
                                .background(Color.black.opacity(0.6), in: Capsule())
                        }
                    }
                    .padding(10)
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                Text(title)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Color.thText)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                HStack(spacing: 8) {
                    if let entry {
                        if entry.completed == true {
                            Text("已看完")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(Color.thGreen)
                        } else if let progress = entry.progressSeconds, progress >= 1 {
                            Text("续播 \(shortTime(progress))")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(Color.thAccent)
                        } else {
                            Text("播放")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Color.thAccent)
                        }
                    } else {
                        Text(line.name)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Color.thSecondary)
                            .lineLimit(1)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.card)
    }

    // MARK: - Derived

    private var displayTitle: String {
        if let title = tmdbDetails?.title, !title.isEmpty { return title }
        return currentItem.title
    }

    private var metadataLine: String {
        var parts: [String] = []
        if let name = site?.name, !name.isEmpty { parts.append(name) }
        if let year = tmdbDetails?.year ?? currentItem.year, !year.isEmpty { parts.append(year) }
        if let type = currentItem.typeName, !type.isEmpty { parts.append(type) }
        if let area = currentItem.area, !area.isEmpty { parts.append(area) }
        if let genres = tmdbDetails?.genres, !genres.isEmpty { parts.append(genres.prefix(3).joined(separator: " / ")) }
        return parts.isEmpty ? "来自站点详情" : parts.joined(separator: " · ")
    }

    private func tagList(detail: MediaDetail) -> [String] {
        if let line = currentLine { return BadgeParser.tags(fromLine: line.name) }
        if let remarks = currentItem.remarks, !remarks.isEmpty { return BadgeParser.tags(fromLine: remarks) }
        if let type = currentItem.typeName, !type.isEmpty { return BadgeParser.tags(fromLine: type) }
        return ["详情"]
    }

    private func synopsisText(detail: MediaDetail) -> String? {
        if let overview = tmdbDetails?.overview?.trimmingCharacters(in: .whitespacesAndNewlines), !overview.isEmpty {
            return overview
        }
        let raw = detail.item.content ?? currentItem.content
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func tmdbEpisode(for episode: Episode, orderIndex: Int) -> TMDBEpisode? {
        guard let number = EpisodeOrderResolver.info(for: episode.name, index: orderIndex).episode else { return nil }
        return tmdbDetails?.episode(number: number)
    }

    private func historyEntry(line: PlayLine, episode: Episode) -> PlaybackHistoryEntry? {
        let itemID = currentItem.id
        return app.historyForActiveLibrary.first {
            $0.siteKey == route.siteKey && $0.itemID == itemID &&
                $0.lineFlag == line.flag && $0.episodeID == episode.episodeID
        }
    }

    private func shortTime(_ seconds: Double) -> String {
        let total = Int(max(0, seconds))
        let minutes = total / 60
        let secs = total % 60
        if minutes >= 60 {
            return String(format: "%d:%02d:%02d", minutes / 60, minutes % 60, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    // MARK: - Loading

    @MainActor
    private func loadDetail() async {
        guard let session else {
            isLoading = false
            error = SourceFailure(kind: .runtime, title: "媒体库未连接", message: "请返回首页重新连接媒体库后再打开详情", retryable: true)
            return
        }
        guard let site = session.sites.first(where: { $0.key == route.siteKey }) ?? session.selectedSite else {
            isLoading = false
            error = SourceFailure(kind: .invalidInput, title: "找不到条目所属的站点", message: "这个站点可能已从媒体库里移除，请返回并切换站点")
            return
        }
        isLoading = true
        error = nil
        let started = Date()
        do {
            let result = try await session.client.detail(site: site, id: route.item.id, fallback: route.item)
            detail = result
            if selectedLineIndex >= result.lines.count { selectedLineIndex = 0 }
            isLoading = false
            let elapsed = Int(Date().timeIntervalSince(started) * 1000)
            app.log(.success, stage: "详情", message: "已读取 \(result.item.title)", detail: "\(site.name) · \(result.lines.count) 条线路 · \(elapsed) ms")
            Task { await loadTMDBMetadata(for: result.item) }
        } catch {
            let failure = (error as? SourceFailure) ?? SourceFailure(kind: .transport, title: "读取详情失败", message: error.readableMessage, retryable: true)
            self.error = failure
            isLoading = false
            app.log(.error, stage: "详情", message: "读取详情失败", detail: [failure.localizedSummary, failure.detail].compactMap { $0 }.joined(separator: "\n"))
        }
    }

    @MainActor
    private func loadTMDBMetadata(for item: MediaItem) async {
        guard TMDBService.hasAPIKey else {
            tmdbDetails = nil
            return
        }
        tmdbLoading = true
        defer { tmdbLoading = false }
        let videoCount = detail?.lines.map { videoEpisodes(for: $0).count }.max() ?? 1
        let preferTV = videoCount > 1 || (item.typeName?.contains("剧") ?? false) || item.title.contains("季") || item.title.contains("集")
        var selection: TMDBSelection?
        if let saved = TMDBMatchStore.selection(rootURL: app.repository.rootURL, siteKey: route.siteKey, itemID: item.id) {
            selection = saved
        } else {
            selection = await TMDBService.autoMatch(title: item.title, year: item.year, preferTV: preferTV)
        }
        guard let selection else {
            tmdbDetails = nil
            return
        }
        let season = TMDBService.seasonHint(from: item.title) ?? 1
        let details = await TMDBService.fetchDetails(selection: selection, season: season)
        if let details, details.mediaType == "tv", details.episodes.isEmpty,
           let firstSeason = details.seasons.first(where: { $0.seasonNumber > 0 })?.seasonNumber, firstSeason != season {
            tmdbDetails = await TMDBService.fetchDetails(selection: selection, season: firstSeason)
        } else {
            tmdbDetails = details
        }
    }

    private func videoEpisodes(for line: PlayLine) -> [Episode] {
        line.episodes.filter { !MediaFileClassifier.isSidecarFile(name: $0.name) }
    }

    private func orderedVideoEpisodes(for line: PlayLine) -> [Episode] {
        let videos = videoEpisodes(for: line)
        if let indices = EpisodeOrderResolver.orderedIndices(forNames: videos.map(\.name)) {
            return indices.compactMap { index in
                (index >= 0 && index < videos.count) ? videos[index] : nil
            }
        }
        return videos
    }

    private func subtitleEpisodes(for line: PlayLine) -> [Episode] {
        line.episodes.filter { MediaFileClassifier.isSubtitleFile(name: $0.name) }
    }

    private func matchedSubtitles(for line: PlayLine) -> [String: Episode] {
        EpisodeSubtitleMatcher.bestSubtitles(videos: orderedVideoEpisodes(for: line), subtitles: subtitleEpisodes(for: line))
    }
}

// MARK: - Episode detail & playback sheet

struct TVEpisodePlaybackSheet: View {
    let route: MediaRoute
    let target: TVEpisodePlaybackTarget
    let tmdbDetails: TMDBDetails?

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    private enum Phase { case loading, ready, failed }

    @State private var phase: Phase = .loading
    @State private var resolution: PlayResolution?
    @State private var selectedOptionIndex = 0
    @State private var failure: SourceFailure?
    @State private var isLaunching = false
    @State private var launchStatus: String?
    @State private var errorMessage: String?

    private var session: ActiveSession? { app.session }
    private var site: OpenSite? {
        session?.sites.first { $0.key == route.siteKey } ?? session?.selectedSite
    }
    private var options: [PlayOption] { resolution?.options ?? [] }
    private var selectedOption: PlayOption? {
        guard selectedOptionIndex >= 0, selectedOptionIndex < options.count else { return nil }
        return options[selectedOptionIndex]
    }
    private var order: EpisodeOrderInfo {
        EpisodeOrderResolver.info(for: target.episode.name, index: target.orderIndex)
    }
    private var tmdbEpisode: TMDBEpisode? {
        guard let number = order.episode else { return nil }
        return tmdbDetails?.episode(number: number)
    }
    private var displayTitle: String {
        if let title = tmdbEpisode?.title, !title.isEmpty { return title }
        return target.episode.name
    }
    private var matchedSubtitle: Episode? {
        matchedSubtitles(for: target.line)[target.episode.episodeID]
    }
    private var currentLine: PlayLine? { target.line }

    var body: some View {
        ZStack {
            AmbientBackground(style: .plain)
                .ignoresSafeArea()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    HStack {
                        Button("关闭") { dismiss() }
                            .buttonStyle(.bordered)
                        Spacer()
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        EpisodeOrderBadge(text: order.displayLabel)
                        Text(displayTitle)
                            .font(.system(size: 38, weight: .bold))
                            .foregroundStyle(Color.thText)
                            .lineLimit(2)
                    }
                    Text("\(target.line.name) · \(site?.name ?? "当前站点") · \(target.item.title)")
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(Color.thAccent)

                    infoCard

                    if !overviewText.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("本集简介")
                                .font(.system(size: 24, weight: .bold))
                                .foregroundStyle(Color.thText)
                            Text(overviewText)
                                .font(.system(size: 20))
                                .foregroundStyle(Color.thText.opacity(0.86))
                                .lineSpacing(4)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .glassCard(radius: 22)
                    }

                    playbackSection
                }
                .padding(.horizontal, 70)
                .padding(.vertical, 34)
            }
        }
        .preferredColorScheme(.dark)
        .task {
            if phase == .loading, resolution == nil {
                await loadResolution()
            }
        }
    }

    private var infoCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            infoRow("文件", target.episode.name)
            if let size = MediaFileClassifier.sizeLabel(from: target.episode.name) {
                infoRow("大小", size)
            }
            if let runtime = tmdbEpisode?.runtime, runtime > 0 {
                infoRow("时长", "\(runtime) 分钟")
            }
            let tags = BadgeParser.qualityTokens(in: target.line.name)
            if !tags.isEmpty {
                infoRow("画质标签", tags.joined(separator: " · "))
            }
            if let matchedSubtitle {
                infoRow("外挂字幕", matchedSubtitle.name)
            }
            infoRow("线路", target.line.name)
            infoRow("来源", site?.name ?? "当前站点")
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 22)
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Text(title)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.thSecondary)
                .frame(width: 110, alignment: .leading)
            Text(value)
                .font(.system(size: 18))
                .foregroundStyle(Color.thText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    private var overviewText: String {
        if let overview = tmdbEpisode?.overview?.trimmingCharacters(in: .whitespacesAndNewlines), !overview.isEmpty {
            return overview
        }
        if let overview = tmdbDetails?.overview?.trimmingCharacters(in: .whitespacesAndNewlines), !overview.isEmpty {
            return overview
        }
        let raw = target.item.content?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return raw
    }

    @ViewBuilder
    private var playbackSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("交给播放器")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(Color.thText)
            Text("Apple TV 上的 TurboHub 不内置播放内核：由本机媒体代理补上请求头，再交给已安装的外部播放器。")
                .font(.system(size: 19))
                .foregroundStyle(Color.thSecondary)
                .fixedSize(horizontal: false, vertical: true)

            switch phase {
            case .loading:
                TVSpinnerRow(text: "正在向站点解析播放地址…")
            case .failed:
                if let failure {
                    TVFailureCard(
                        failure: failure,
                        retry: { Task { await loadResolution() } },
                        secondaryTitle: "关闭",
                        secondaryAction: { dismiss() }
                    )
                }
                if let failure, needsLoginHint(failure), let url = session?.websiteURL {
                    Button {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            app.path.append(.webCenter(url))
                        }
                    } label: {
                        Label("用手机打开源设置中心", systemImage: "qrcode")
                    }
                    .buttonStyle(.borderedProminent)
                }
            case .ready:
                if options.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                                Button(option.name) {
                                    selectedOptionIndex = index
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(selectedOptionIndex == index ? Color.thAccent : Color.white.opacity(0.12))
                                .foregroundStyle(selectedOptionIndex == index ? Color(hex: 0x1D1408) : Color.thText)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                if let option = selectedOption {
                    let infoParts = [
                        PlaybackLinkResolver.formatLabel(url: option.url, filenameHint: target.episode.name, format: resolution?.format).map { "格式 \($0)" },
                        "请求头 \((resolution?.headers ?? [:]).count) 项",
                        resolution?.isWebPage == true ? "网页地址" : "媒体直链"
                    ].compactMap { $0 }
                    Text(infoParts.joined(separator: " · "))
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Color.thSecondary)
                }

                if let matchedSubtitle {
                    Text("检测到外挂字幕：\(matchedSubtitle.name)。交给 Infuse 时会自动作为 sub 字幕加载；SenPlayer 的公开接口只接收视频地址。")
                        .font(.system(size: 17))
                        .foregroundStyle(Color.thBlue)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let launchStatus {
                    HStack(spacing: 10) {
                        ProgressView().tint(Color.thAccent)
                        Text(launchStatus)
                            .font(.system(size: 19, weight: .medium))
                            .foregroundStyle(Color.thAccent)
                    }
                }
                if let errorMessage {
                    Text(errorMessage)
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(Color.thRed)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(spacing: 14) {
                    ForEach(ExternalPlayerID.allCases) { player in
                        playerRow(player)
                    }
                }

                Text("Infuse 支持回传进度，SenPlayer 在返回 position 时记录；Rex 通过桥接模块接收临时播放地址。TurboHub 本机代理会补上请求头并由播放器自身解码 MKV、MP4、ISO 等格式。")
                    .font(.system(size: 15))
                    .foregroundStyle(Color.thTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func playerRow(_ player: ExternalPlayerID) -> some View {
        let installed = ExternalPlayerAdapter.isInstalled(player)
        return Button {
            Task { await launch(player) }
        } label: {
            HStack(spacing: 16) {
                Image(systemName: player.iconName)
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(installed ? Color.thAccent : Color.thSecondary)
                    .frame(width: 40)
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 10) {
                        Text(player.displayName)
                            .font(.system(size: 24, weight: .bold))
                            .foregroundStyle(Color.thText)
                        InfoBadge(text: player.badgeText, color: player.badgeTint)
                    }
                    Text(player.interfaceSummary)
                        .font(.system(size: 16))
                        .foregroundStyle(Color.thSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 10)
                Text(installed ? "已安装" : "未检测到")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(installed ? Color.thGreen : Color.thTertiary)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.card)
        .disabled(isLaunching)
    }

    // MARK: - Actions

    @MainActor
    private func loadResolution() async {
        guard let session else {
            phase = .failed
            failure = SourceFailure(kind: .runtime, title: "媒体库未连接", message: "请返回首页重新连接媒体库")
            return
        }
        guard let site = session.sites.first(where: { $0.key == route.siteKey }) ?? session.selectedSite else {
            phase = .failed
            failure = SourceFailure(kind: .invalidInput, title: "找不到条目所属的站点", message: "请返回并重新选择站点")
            return
        }
        phase = .loading
        failure = nil
        resolution = nil
        selectedOptionIndex = 0
        let started = Date()
        do {
            let result = try await session.client.play(site: site, flag: target.line.flag, episodeID: target.episode.episodeID)
            guard !result.options.isEmpty else {
                throw SourceFailure(kind: .protocolViolation, title: "播放接口没有返回地址", message: "站点返回了空地址列表")
            }
            resolution = result
            selectedOptionIndex = 0
            phase = .ready
            let elapsed = Int(Date().timeIntervalSince(started) * 1000)
            app.log(.success, stage: "播放解析", message: "已解析 \(target.item.title) · \(target.episode.name)", detail: "\(site.name) · \(target.line.name) · \(result.options.count) 个地址 · \(elapsed) ms")
        } catch {
            let failure = (error as? SourceFailure) ?? SourceFailure(kind: .transport, title: "解析播放地址失败", message: error.readableMessage, retryable: true)
            self.failure = failure
            phase = .failed
        }
    }

    @MainActor
    private func launch(_ player: ExternalPlayerID) async {
        guard !isLaunching else { return }
        guard let option = selectedOption else { return }
        guard let session else {
            errorMessage = "当前没有已连接的媒体库"
            return
        }
        guard let site = session.sites.first(where: { $0.key == route.siteKey }) ?? session.selectedSite else {
            errorMessage = "找不到条目所属的站点，请返回后重试"
            return
        }
        isLaunching = true
        errorMessage = nil
        launchStatus = nil
        defer {
            isLaunching = false
            launchStatus = nil
        }
        let effectiveRoute = MediaRoute(siteKey: route.siteKey, item: target.item)
        let start = app.resumePosition(for: effectiveRoute, line: target.line, episode: target.episode)
        let filename = playbackFilename(for: option, format: resolution?.format)
        if player == .rex {
            await launchRex(option: option, site: site, activeSession: session, filename: filename, route: effectiveRoute)
            return
        }
        let handoffURL: String
        if resolution?.isWebPage == true {
            handoffURL = option.url
        } else {
            do {
                let proxyURL = try await app.makePlaybackProxyURL(
                    target: option.url,
                    headers: resolution?.headers ?? [:],
                    filename: filename
                )
                handoffURL = proxyURL.absoluteString
            } catch {
                let headers = resolution?.headers ?? [:]
                if headers.isEmpty {
                    handoffURL = option.url
                } else {
                    errorMessage = ((error as? SourceFailure) ?? SourceFailure(kind: .runtime, title: "本机播放代理不可用", message: error.readableMessage)).localizedSummary
                    return
                }
            }
        }
        var handoff = PlayerHandoffItem(
            episode: target.episode,
            mediaURL: handoffURL,
            sourceURL: option.url,
            filename: filename,
            optionName: option.name == "默认" ? target.line.name : option.name,
            startPosition: start
        )
        if player == .infuse, let subtitleEpisode = matchedSubtitle {
            launchStatus = "正在解析外挂字幕…"
            let subtitleResolution = await resolveSubtitlePlay(client: session.client, site: site, flag: target.line.flag, episodeID: subtitleEpisode.episodeID)
            if let subtitleURL = await registerSubtitleProxy(for: subtitleEpisode, resolution: subtitleResolution) {
                handoff.subtitleURL = subtitleURL
            }
        }
        launchStatus = "正在交给 \(player.displayName)…"
        let outcome = await app.launchPlayer(player: player, queue: [handoff], route: effectiveRoute, line: target.line)
        switch outcome {
        case .success:
            dismiss()
        case .failure(let message):
            errorMessage = message
        }
    }

    @MainActor
    private func launchRex(option: PlayOption, site: OpenSite, activeSession: ActiveSession, filename: String, route effectiveRoute: MediaRoute) async {
        guard resolution?.isWebPage != true else {
            errorMessage = "当前线路返回的是网页而不是媒体直链，Rex 桥接只能播放媒体地址。"
            return
        }
        let proxy: URL
        do {
            proxy = try await app.makePlaybackProxyURL(target: option.url, headers: resolution?.headers ?? [:], filename: filename)
        } catch {
            errorMessage = error.readableMessage
            return
        }
        var episode = RexBridge.Episode(
            id: UUID().uuidString,
            name: order.displayLabel,
            season: order.season,
            number: order.episode,
            url: proxy.absoluteString,
            headers: [:]
        )
        if let subtitleEpisode = matchedSubtitle {
            launchStatus = "正在解析外挂字幕…"
            let subtitleResolution = await resolveSubtitlePlay(client: activeSession.client, site: site, flag: target.line.flag, episodeID: subtitleEpisode.episodeID)
            episode.subtitleURL = await registerSubtitleProxy(for: subtitleEpisode, resolution: subtitleResolution)
        }
        let task = RexBridge.PlaybackTask(
            title: target.item.title,
            poster: nil,
            libraryName: nil,
            siteName: site.name,
            lineName: target.line.name,
            synopsis: nil,
            startPosition: app.resumePosition(for: effectiveRoute, line: target.line, episode: target.episode),
            headers: [:],
            episodes: [episode]
        )
        launchStatus = "正在发送给 Rex 桥接模块…"
        let outcome = await app.launchRex(
            task: task,
            route: effectiveRoute,
            line: target.line,
            episode: target.episode,
            optionName: option.name == "默认" ? target.line.name : option.name
        )
        switch outcome {
        case .success:
            dismiss()
        case .failure(let message):
            errorMessage = message
        }
    }

    private func playbackFilename(for option: PlayOption, format: String?) -> String {
        let base = "\(target.item.title) - \(target.episode.name)"
        let ext = PlaybackLinkResolver.suggestedExtension(url: option.url, filenameHint: target.episode.name, format: format)
        return PlaybackLinkResolver.sanitizedFilename(base: base, extension: ext)
    }

    private func resolveSubtitlePlay(client: OpenAPIClient, site: OpenSite, flag: String, episodeID: String) async -> PlayResolution? {
        do {
            return try await client.play(site: site, flag: flag, episodeID: episodeID)
        } catch {
            app.log(.warning, stage: "外挂字幕", message: "外挂字幕地址解析失败", detail: error.readableMessage)
            return nil
        }
    }

    private func registerSubtitleProxy(for subtitle: Episode, resolution: PlayResolution?) async -> String? {
        guard let resolution, !resolution.isWebPage, let option = resolution.primaryOption else { return nil }
        let ext = MediaFileClassifier.subtitleExtension(of: subtitle.name) ?? "srt"
        let base = "\(target.item.title) - \(subtitle.name)"
        let filename = PlaybackLinkResolver.sanitizedFilename(base: base, extension: ext)
        do {
            let proxyURL = try await app.makePlaybackProxyURL(target: option.url, headers: resolution.headers, filename: filename)
            app.log(.info, stage: "外挂字幕", message: "已匹配外挂字幕", detail: "\(subtitle.name) → \(filename)")
            return proxyURL.absoluteString
        } catch {
            app.log(.warning, stage: "外挂字幕", message: "外挂字幕代理创建失败", detail: "\(subtitle.name) · \(error.readableMessage)")
            return nil
        }
    }

    private func videoEpisodes(for line: PlayLine) -> [Episode] {
        line.episodes.filter { !MediaFileClassifier.isSidecarFile(name: $0.name) }
    }

    private func orderedVideoEpisodes(for line: PlayLine) -> [Episode] {
        let videos = videoEpisodes(for: line)
        if let indices = EpisodeOrderResolver.orderedIndices(forNames: videos.map(\.name)) {
            return indices.compactMap { index in
                (index >= 0 && index < videos.count) ? videos[index] : nil
            }
        }
        return videos
    }

    private func subtitleEpisodes(for line: PlayLine) -> [Episode] {
        line.episodes.filter { MediaFileClassifier.isSubtitleFile(name: $0.name) }
    }

    private func matchedSubtitles(for line: PlayLine) -> [String: Episode] {
        EpisodeSubtitleMatcher.bestSubtitles(videos: orderedVideoEpisodes(for: line), subtitles: subtitleEpisodes(for: line))
    }

    private func needsLoginHint(_ failure: SourceFailure) -> Bool {
        let text = (failure.message + " " + (failure.detail ?? "")).lowercased()
        return text.contains("cookie") || text.contains("登录") || text.contains("配置中心") || text.contains("未配置") || text.contains("鉴权")
    }
}
