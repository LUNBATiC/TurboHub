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
    @State private var showPosterEditor = false
    @State private var showFavoriteSheet = false
    @State private var collectionTarget: TVCollectionPickerTarget?
    @State private var lastArtworkRevision = 0
    @State private var launchStatus: String?
    @State private var launchError: String?
    @State private var isLaunching = false
    @State private var selectedQualityTab: String? = nil
    @AppStorage("TurboHub.tvEpisodeViewMode") private var episodeViewMode = "list"
    @State private var didFocusInitial = false

    private enum DetailFocus: Hashable {
        case back
        case heroPlay
    }
    @FocusState private var detailFocus: DetailFocus?

    private enum ChooserFocus: Hashable {
        case player(ExternalPlayerID)
        case cancel
    }
    @FocusState private var chooserFocus: ChooserFocus?

    private var defaultChooserFocus: ChooserFocus {
        if let installed = ExternalPlayerID.allCases.first(where: { ExternalPlayerAdapter.isInstalled($0) }) {
            return .player(installed)
        }
        return .cancel
    }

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
            TVAmbientBackground()

            GeometryReader { geometry in
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 0) {
                            hero(detail: detail, width: geometry.size.width, height: geometry.size.height * 0.75)
                            if isLoading {
                                TVSpinnerRow(text: "正在读取详情…")
                                    .frame(maxWidth: .infinity, minHeight: 220)
                                    .padding(.top, 28)
                            } else if let error {
                                TVFailureCard(
                                    failure: error,
                                    retry: { Task { await loadDetail() } },
                                    secondaryTitle: "返回",
                                    secondaryAction: { dismiss() }
                                )
                                .padding(.horizontal, 40)
                                .padding(.top, 28)
                                .frame(maxWidth: .infinity)
                            } else if let detail {
                                VStack(alignment: .leading, spacing: 26) {
                                    linesSection(detail: detail)
                                    episodesSection(detail: detail)
                                    creditsSection()
                                }
                                .padding(.horizontal, 62)
                                .padding(.top, 28)
                                .padding(.bottom, 80)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .id("detail-top")
                    }
                    .ignoresSafeArea(.container, edges: .top)
                .onChange(of: isLoading) { _, loading in
                    guard !loading, !didFocusInitial else { return }
                    if detail != nil, error == nil {
                        didFocusInitial = true
                        DispatchQueue.main.async {
                            if let line = currentLine, resumeEpisode(for: line) != nil {
                                detailFocus = .heroPlay
                            } else {
                                detailFocus = .back
                            }
                            withAnimation(.easeInOut(duration: 0.2)) {
                                proxy.scrollTo("detail-top", anchor: .top)
                            }
                        }
                    } else if error != nil {
                        didFocusInitial = true
                        DispatchQueue.main.async { detailFocus = .back }
                    }
                }
                }
            }

            VStack {
                HStack {
                    Button {
                        dismiss()
                    } label: {
                        Label("返回", systemImage: "chevron.left")
                    }
                    .buttonStyle(TVGlassButtonStyle())
                    .focused($detailFocus, equals: .back)
                    Spacer()
                    if tmdbLoading {
                        ProgressView()
                            .tint(Color.thAccent)
                    }
                    Button {
                        showPosterEditor = true
                    } label: {
                        Label("海报与 TMDB 资料", systemImage: "sparkles.tv.fill")
                    }
                    .buttonStyle(TVGlassButtonStyle())
                    if app.tvMetadata.isCustomized(siteKey: route.siteKey, itemID: currentItem.id) {
                        InfoBadge(text: "自定义海报", color: .thAccent)
                            .padding(.leading, 8)
                    } else if tmdbDetails != nil {
                        InfoBadge(text: "TMDB 已匹配", color: .thGreen)
                            .padding(.leading, 8)
                    }
                }
                .padding(.horizontal, 52)
                .padding(.top, 56)
                Spacer()
            }
        }
        .ignoresSafeArea()
        .focusEffectDisabled()
        .disabled(playbackTarget != nil)
        .preferredColorScheme(.dark)
        .environment(\.posterOrigin, session?.posterOrigin)
        .task {
            guard !didLoad else { return }
            didLoad = true
            if detailFocus == nil { detailFocus = .heroPlay }
            await loadDetail()
        }
        .overlay {
            if let target = playbackTarget {
                playerChooser(target)
            }
        }
        .sheet(isPresented: $showFavoriteSheet) {
            TVFavoritePickerView(
                route: route,
                item: currentItem,
                siteName: site?.name ?? session?.library.displayName ?? "当前站点",
                lines: lines,
                initialLineIndex: selectedLineIndex
            )
            .environment(app)
        }
        .sheet(item: $collectionTarget) { target in
            TVCollectionPickerView(target: target)
                .environment(app)
        }
        .sheet(isPresented: $showPosterEditor) {
            TVPosterEditorView(entry: TVPosterWallEntry(
                key: app.tvMetadata.key(siteKey: route.siteKey, itemID: currentItem.id),
                siteKey: route.siteKey,
                siteName: site?.name,
                item: currentItem,
                lastSeenAt: Date()
            ))
            .environment(app)
        }
        .onChange(of: app.tvMetadata.overrideRevision) { _, revision in
            guard revision != lastArtworkRevision else { return }
            lastArtworkRevision = revision
            if didLoad {
                Task { await loadTMDBMetadata(for: currentItem) }
            }
        }
        .onChange(of: selectedLineIndex) { _, _ in
            selectedQualityTab = nil
        }
        .onChange(of: playbackTarget == nil) { _, closed in
            guard closed, !isLoading, detailFocus == nil else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                if detailFocus == nil {
                    detailFocus = (currentLine != nil) ? .heroPlay : .back
                }
            }
        }
    }

    // MARK: - Hero

    private func hero(detail: MediaDetail?, width: CGFloat, height: CGFloat) -> some View {
        let leftWidth = min(max(width * 0.44, 560), 760)
        return ZStack(alignment: .bottomLeading) {
            TVHeroArtwork(url: heroBackdrop, fallback: heroPoster)
                .frame(width: width, height: height)

            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.10), location: 0.0),
                    .init(color: .clear, location: 0.30),
                    .init(color: Color(hex: 0x0B0B18).opacity(0.38), location: 0.64),
                    .init(color: Color(hex: 0x0B0B18).opacity(0.94), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)

            HStack(alignment: .bottom, spacing: 40) {
                VStack(alignment: .leading, spacing: 16) {
                    TVHeroTitle(title: displayTitle, logo: heroLogo)
                        .frame(maxWidth: leftWidth, alignment: .leading)

                    VStack(alignment: .leading, spacing: 18) {
                        Button {
                            if let line = currentLine, let resume = resumeEpisode(for: line) {
                                presentPlayerChooser(TVEpisodePlaybackTarget(
                                    line: line,
                                    episode: resume.episode,
                                    item: currentItem,
                                    orderIndex: resume.orderIndex
                                ))
                            }
                        } label: {
                            if isLoading {
                                TVLoadingPill()
                            } else {
                                TVPrimaryActionLabel(title: primaryActionTitle)
                            }
                        }
                        .buttonStyle(TVBareStyle())
                        .focused($detailFocus, equals: .heroPlay)
                        .disabled(!isLoading && resumeEpisode(for: currentLine ?? PlayLine(index: 0, flag: "", name: "", episodes: [])) == nil)

                        HStack(spacing: 20) {
                        Button {
                            showFavoriteSheet = true
                        } label: {
                            TVDetailIconLabel(systemName: hasAnyFavorite ? "bookmark.fill" : "bookmark", selected: hasAnyFavorite)
                        }
                        .buttonStyle(TVBareStyle())
                        .accessibilityLabel(hasAnyFavorite ? "已收藏" : "收藏")

                        Button {
                            if let target = collectionTargetForCurrentItem {
                                collectionTarget = target
                            } else {
                                app.showBanner("当前没有可用的媒体库，无法加入片单", kind: .info)
                            }
                        } label: {
                            TVDetailIconLabel(systemName: "text.badge.plus")
                        }
                        .buttonStyle(TVBareStyle())
                        .accessibilityLabel("加入片单")

                        Button {
                            showPosterEditor = true
                        } label: {
                            TVDetailIconLabel(systemName: "sparkles.tv.fill")
                        }
                        .buttonStyle(TVBareStyle())
                        .accessibilityLabel("海报与 TMDB 资料")
                        }.disabled(isLoading)
                    }
                }
                .frame(width: leftWidth, alignment: .leading)

                VStack(alignment: .leading, spacing: 12) {
                    if let overview = synopsisText(detail: detail) {
                        Text(overview)
                            .font(.system(size: 20))
                            .foregroundStyle(.white.opacity(0.88))
                            .lineSpacing(4)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if !metadataLine.isEmpty {
                        Text(metadataLine)
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.82))
                            .lineLimit(2)
                    }
                    ratingsRow(tags: [])
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 52)
            .padding(.bottom, 40)
        }
        .frame(width: width, height: height)
        .clipped()
    }

    private var heroLogo: String? {
        let hub = app.tvMetadata
        return hub.cached(siteKey: route.siteKey, itemID: currentItem.id)?.logoURL ?? tmdbDetails?.logoURL
    }

    private var primaryActionTitle: String {
        guard let line = currentLine, let resume = resumeEpisode(for: line) else { return "暂无可播放资源" }
        let effectiveRoute = MediaRoute(siteKey: route.siteKey, item: currentItem)
        let canResume = app.resumePosition(for: effectiveRoute, line: line, episode: resume.episode) != nil
        return "\(canResume ? "续播" : "播放") \(EpisodeOrderResolver.info(for: resume.episode.name, index: resume.orderIndex).displayLabel)"
    }

    private var heroTitle: some View {
        let hub = app.tvMetadata
        let titleMissing = currentItem.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let useTMDBLogo = hub.hasManualSelection(siteKey: route.siteKey, itemID: currentItem.id) || titleMissing
        let logo = useTMDBLogo ? (hub.displayLogoURL(for: currentItem, siteKey: route.siteKey) ?? tmdbDetails?.logoURL) : nil
        return Group {
            if let logo, let url = ImageURL.resolve(logo, origin: nil) {
                AsyncImage(url: url) { phase in
                    if case .success(let image) = phase {
                        image.resizable().scaledToFit()
                    } else {
                        Text(displayTitle)
                            .font(.system(size: 62, weight: .heavy))
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.55), radius: 12, x: 0, y: 4)
                    }
                }
                .frame(maxWidth: 520, maxHeight: 132, alignment: .leading)
                .shadow(color: .black.opacity(0.5), radius: 12, x: 0, y: 4)
            } else {
                Text(displayTitle)
                    .font(.system(size: 50, weight: .heavy))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.55), radius: 12, x: 0, y: 4)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func ratingsRow(tags: [String]) -> some View {
        let extra = app.tvMetadata.ratings(for: route.siteKey, itemID: currentItem.id)
        let tmdb = app.tvMetadata.displayRating(for: currentItem, siteKey: route.siteKey) ?? tmdbDetails?.rating
        return HStack(spacing: 10) {
            if let douban = extra?.douban, douban > 0 {
                ratingChip(label: "豆瓣", value: String(format: "%.1f", douban), color: .thGreen)
            }
            if let tmdb, tmdb > 0 {
                ratingChip(label: "TMDB", value: String(format: "%.1f", tmdb), color: .thGreen)
            }
            if let imdb = extra?.imdb, imdb > 0 {
                ratingChip(label: "IMDb", value: String(format: "%.1f", imdb), color: .thAccent)
            }
            if let rt = extra?.rottentomatoes, rt > 0 {
                ratingChip(label: "烂番茄", value: "\(rt)%", color: rt >= 60 ? .thGreen : .thRed)
            }
        }
    }

    private func ratingChip(label: String, value: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.thSecondary)
            Text(value)
                .font(.system(size: 19, weight: .heavy))
                .foregroundStyle(color)
        }
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(Color.white.opacity(0.08), in: Capsule(style: .continuous))
        .overlay(Capsule(style: .continuous).strokeBorder(color.opacity(0.55), lineWidth: 0.9))
    }

    private func playerChooser(_ target: TVEpisodePlaybackTarget) -> some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
            Color.black.opacity(0.28).ignoresSafeArea()
            VStack(spacing: 20) {
                Text("选择播放器")
                    .font(.system(size: 36, weight: .bold))
                    .foregroundStyle(Color.thText)
                Text("\(target.item.title) · \(EpisodeOrderResolver.info(for: target.episode.name, index: target.orderIndex).displayLabel) · \(target.line.name)")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(Color.thSecondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                TVQualityChips(tokens: TVMediaQualityParser.parse(target.episode.name + " " + target.line.name + " " + target.item.title), compact: true, limit: 6)
                HStack(spacing: 18) {
                    ForEach(ExternalPlayerID.allCases) { player in
                        let installed = ExternalPlayerAdapter.isInstalled(player)
                        Button {
                            Task { await launchPlayback(player: player, target: target) }
                        } label: {
                            TVPlayerChoiceLabel(
                                systemName: player.iconName,
                                name: player.displayName,
                                installed: installed
                            )
                        }
                        .buttonStyle(TVBareStyle())
                        .focused($chooserFocus, equals: .player(player))
                        .disabled(isLaunching)
                    }
                }
                if let launchStatus {
                    HStack(spacing: 10) {
                        ProgressView().tint(Color.thAccent)
                        Text(launchStatus)
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(Color.thAccent)
                    }
                }
                if let launchError {
                    Text(launchError)
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(Color.thRed)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 760)
                }
                Button {
                    playbackTarget = nil
                    launchError = nil
                    launchStatus = nil
                } label: {
                    TVPrimaryActionLabel(
                        title: isLaunching ? "正在交接…" : "取消",
                        systemImage: "xmark"
                    )
                }
                .buttonStyle(TVBareStyle())
                .focused($chooserFocus, equals: .cancel)
                .disabled(isLaunching)
            }
            .padding(34)
            .frame(maxWidth: 980)
            .tvGlassCard(radius: 32, tint: Color(hex: 0x1A1424), tintOpacity: 0.88)
            .padding(40)
            .onAppear {
                DispatchQueue.main.async {
                    chooserFocus = defaultChooserFocus
                }
            }
            .onChange(of: isLaunching) { _, launching in
                guard !launching, playbackTarget != nil else { return }
                DispatchQueue.main.async {
                    chooserFocus = defaultChooserFocus
                }
            }
        }
        .onExitCommand {
            if !isLaunching {
                playbackTarget = nil
                launchError = nil
                launchStatus = nil
            }
        }
    }

// MARK: - Action row

private struct TVPlayerChoiceLabel: View {
    let systemName: String
    let name: String
    let installed: Bool
    @Environment(\.isFocused) private var focused

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemName)
                .font(.system(size: 38, weight: .semibold))
                .foregroundStyle(focused ? Color.black : (installed ? Color.thAccent : Color.thSecondary))
            Text(name)
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(focused ? Color.black : Color.thText)
            Text(installed ? "已安装" : "未检测到")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(focused ? Color.black.opacity(0.65) : (installed ? Color.thGreen : Color.thTertiary))
        }
        .frame(width: 256, height: 144)
        .background(
            focused ? Color.white : Color(hex: 0x241C33).opacity(0.86),
            in: Capsule()
        )
        .overlay(
            Capsule()
                .strokeBorder(Color.white.opacity(focused ? 0 : 0.12), lineWidth: 1)
        )
        .shadow(color: .black.opacity(focused ? 0.45 : 0), radius: 24, y: 10)
        .scaleEffect(focused ? 1.05 : 1)
        .animation(.easeOut(duration: 0.2), value: focused)
    }
}

// MARK: - Lines & episodes


    private func linesSection(detail: MediaDetail) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("播放资源")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(Color.thText)
                if !lines.isEmpty {
                    Text("\(lines.count) 条线路")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Color.thSecondary)
                }
            }
            if lines.isEmpty {
                Text("暂无线路")
                    .font(.system(size: 20))
                    .foregroundStyle(Color.thSecondary)
            } else if lines.count == 1, let only = lines.first {
                Text(only.name)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.78))
                    .lineLimit(1)
                    .padding(.vertical, 6)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                            let selected = index == selectedLineIndex
                            Button {
                                selectedLineIndex = index
                            } label: {
                                Text(line.name)
                                    .lineLimit(1)
                            }
                            .buttonStyle(TVPillStyle(selected: selected, tab: false, scale: 1.06))
                        }
                    }
                    .padding(.vertical, 8)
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
                let activeTab = activeQualityTab(for: episodes, line: line)
                let filtered = episodes.enumerated().filter { qualityBucket(for: $0.element, line: line) == activeTab }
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
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            episodeViewMode = episodeViewMode == "list" ? "grid" : "list"
                        }
                    } label: {
                        Label(
                            episodeViewMode == "list" ? "切换网格" : "切换列表",
                            systemImage: episodeViewMode == "list" ? "square.grid.2x2" : "list.bullet"
                        )
                    }
                    .buttonStyle(TVGlassButtonStyle())
                }

                HStack(spacing: 12) {
                    ForEach(Self.qualityTabs, id: \.self) { tab in
                        let count = episodes.filter { qualityBucket(for: $0, line: line) == tab }.count
                        Button {
                            selectedQualityTab = tab
                        } label: {
                            HStack(spacing: 6) {
                                Text(tab)
                                Text("\(count)")
                                    .font(.system(size: 15, weight: .bold))
                                    .opacity(0.55)
                            }
                        }
                        .buttonStyle(TVPillStyle(selected: activeTab == tab, tab: true, scale: 1.06))
                    }
                    Spacer()
                }
                .padding(.vertical, 2)

                if episodes.isEmpty {
                    Text("这条线路没有可播放的剧集")
                        .font(.system(size: 20))
                        .foregroundStyle(Color.thSecondary)
                } else if filtered.isEmpty {
                    Text("这个画质暂无资源")
                        .font(.system(size: 20))
                        .foregroundStyle(Color.thSecondary)
                        .padding(.vertical, 8)
                } else if episodeViewMode == "list" {
                    LazyVStack(spacing: 12) {
                        ForEach(filtered, id: \.element.id) { pair in
                            episodeResourceCard(line: line, episode: pair.element, orderIndex: pair.offset, compact: false)
                        }
                    }
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 260, maximum: 320), spacing: 18, alignment: .top)], spacing: 18) {
                        ForEach(filtered, id: \.element.id) { pair in
                            episodeResourceCard(line: line, episode: pair.element, orderIndex: pair.offset, compact: true)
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

    private static let qualityTabs = ["4K", "1080P", "其他"]

    private func qualityBucket(for episode: Episode, line: PlayLine) -> String {
        for raw in [episode.name, line.name, currentItem.title] {
            let tokens = TVMediaQualityParser.parse(raw)
            if tokens.contains("4K") { return "4K" }
            if tokens.contains("1080P") { return "1080P" }
            if tokens.contains("720P") || tokens.contains("8K") { return "其他" }
        }
        return "其他"
    }

    private func activeQualityTab(for episodes: [Episode], line: PlayLine) -> String {
        if let selectedQualityTab, Self.qualityTabs.contains(selectedQualityTab) {
            return selectedQualityTab
        }
        return Self.qualityTabs.first { tab in
            episodes.contains { qualityBucket(for: $0, line: line) == tab }
        } ?? "其他"
    }

    private func episodeResourceCard(line: PlayLine, episode: Episode, orderIndex: Int, compact: Bool) -> some View {
        let order = EpisodeOrderResolver.info(for: episode.name, index: orderIndex)
        let tmdbEpisode = tmdbEpisode(for: episode, orderIndex: orderIndex)
        let entry = historyEntry(line: line, episode: episode)
        let manual = app.tvMetadata.hasManualSelection(siteKey: route.siteKey, itemID: currentItem.id)
        let tmdbTitle = tmdbEpisode?.title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = episodeTitle(episode: episode, tmdbTitle: tmdbTitle, manual: manual)
        let runtimeLabel = tmdbEpisode?.runtime.flatMap { $0 > 0 ? "\($0) 分钟" : nil }
        let size = MediaFileClassifier.sizeLabel(from: episode.name)
        let rate = episode.name.range(of: #"(?i)\d+(?:\.\d+)?\s*[mk]b(?:ps|/s)"#, options: .regularExpression).map { String(episode.name[$0]) }
        let joinedSize = [size, rate].compactMap { $0 }.joined(separator: " · ")
        let sizeText = joinedSize.isEmpty ? "大小未知" : joinedSize
        let tokens = TVMediaQualityParser.parse(episode.name + " " + line.name + " " + currentItem.title)
            .filter { $0 != "中字" && $0 != "国语" && $0 != "粤语" }
        let formatText = tokens.prefix(4).joined(separator: " · ")
        let formatDisplay = formatText.isEmpty ? "其他" : formatText
        let sourceText = [line.name, site?.name ?? session?.selectedSiteName ?? "当前站点"].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        let progressText: String? = {
            guard let entry else { return nil }
            if entry.completed == true { return "已看完" }
            if let progress = entry.progressSeconds, progress >= 1 { return "续播 \(shortTime(progress))" }
            return nil
        }()

        return Button {
            presentPlayerChooser(TVEpisodePlaybackTarget(line: line, episode: episode, item: currentItem, orderIndex: orderIndex))
        } label: {
            if compact {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text(order.displayLabel)
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        if let progressText {
                            Text(progressText)
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(Color.thAccent)
                                .lineLimit(1)
                        }
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(sizeText)
                            .font(.system(size: 20, weight: .heavy))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(formatDisplay)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.78))
                            .lineLimit(1)
                    }
                    Text(title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.90))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    HStack(spacing: 8) {
                        Text(sourceText)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.white.opacity(0.58))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        if let runtimeLabel {
                            Text(runtimeLabel)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.white.opacity(0.52))
                                .lineLimit(1)
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(hex: 0x1C1A2A).opacity(0.86), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                )
            } else {
                HStack(spacing: 16) {
                    Text(order.displayLabel)
                        .font(.system(size: 19, weight: .heavy))
                        .foregroundStyle(.white)
                        .frame(width: 86, alignment: .leading)
                        .lineLimit(1)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(sizeText)
                                .font(.system(size: 21, weight: .heavy))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text(formatDisplay)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.78))
                                .lineLimit(1)
                        }
                        Text(title)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.90))
                            .lineLimit(1)
                            .truncationMode(.tail)
                        HStack(spacing: 10) {
                            Text(sourceText)
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(.white.opacity(0.58))
                                .lineLimit(1)
                            if let runtimeLabel {
                                Text(runtimeLabel)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.52))
                                    .lineLimit(1)
                            }
                            if let progressText {
                                Text(progressText)
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(Color.thAccent)
                                    .lineLimit(1)
                            }
                        }
                    }
                    Spacer(minLength: 12)
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(Color.thAccent)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(hex: 0x1C1A2A).opacity(0.78), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                )
            }
        }
        .buttonStyle(TVResourceStyle())
    }

    // MARK: - Derived

    private var heroPoster: String? {
        app.tvMetadata.posterURL(for: currentItem, siteKey: route.siteKey) ?? tmdbDetails?.posterURL
    }

    private var heroBackdrop: String? {
        let hub = app.tvMetadata
        if let custom = hub.override(siteKey: route.siteKey, itemID: currentItem.id)?.backdropURL { return custom }
        let cached = hub.cached(siteKey: route.siteKey, itemID: currentItem.id)?.backdropURL
        if hub.hasManualSelection(siteKey: route.siteKey, itemID: currentItem.id) {
            return hub.backdropURL(for: currentItem, siteKey: route.siteKey) ?? cached ?? tmdbDetails?.backdropURL ?? currentItem.poster
        }
        return cached ?? hub.backdropURL(for: currentItem, siteKey: route.siteKey) ?? tmdbDetails?.backdropURL ?? currentItem.poster
    }

    private var hasAnyFavorite: Bool {
        let libraryID = session?.libraryID ?? app.activeLibraryID
        return app.favorites.contains { favorite in
            favorite.siteKey == route.siteKey && favorite.itemID == currentItem.id &&
                (libraryID == nil || favorite.libraryID == libraryID)
        }
    }

    private var collectionTargetForCurrentItem: TVCollectionPickerTarget? {
        guard let libraryID = session?.libraryID ?? app.activeLibraryID else { return nil }
        let libraryName = session?.library.displayName ?? app.activeLibrary?.displayName ?? "当前媒体库"
        return TVCollectionPickerTarget(
            libraryID: libraryID,
            libraryName: libraryName,
            siteKey: route.siteKey,
            siteName: site?.name ?? session?.selectedSiteName ?? "当前站点",
            item: currentItem,
            posterURL: app.tvMetadata.posterURL(for: currentItem, siteKey: route.siteKey),
            posterOrigin: session?.posterOrigin
        )
    }

    /// Resume the episode written by the last real player callback: same episode with its position, or the next
    /// episode when the callback marked the previous one finished. No callback means no invented progress.
    private func resumeEpisode(for line: PlayLine) -> (episode: Episode, orderIndex: Int)? {
        let episodes = orderedVideoEpisodes(for: line)
        guard !episodes.isEmpty else { return nil }
        if let entry = app.latestHistoryEntry(siteKey: route.siteKey, itemID: currentItem.id, lineFlag: line.flag),
           let index = episodes.firstIndex(where: { $0.episodeID == entry.episodeID }) {
            if entry.completed == true, index + 1 < episodes.count {
                return (episodes[index + 1], index + 1)
            }
            return (episodes[index], index)
        }
        return (episodes[0], 0)
    }

    private func heroQualityTokens(detail: MediaDetail) -> [String] {
        var parts = [currentItem.title, currentItem.remarks ?? ""]
        if let line = currentLine {
            parts.append(line.name)
            if let first = orderedVideoEpisodes(for: line).first {
                parts.append(first.name)
            }
        }
        return TVMediaQualityParser.parse(parts.joined(separator: " "))
    }

    private func presentPlayerChooser(_ target: TVEpisodePlaybackTarget) {
        launchError = nil
        launchStatus = nil
        isLaunching = false
        playbackTarget = target
    }

    private func creditsSection() -> some View {
        let cast = tmdbDetails?.cast ?? []
        let directors = (tmdbDetails?.crew ?? []).filter { member in
            let job = (member.job ?? "").lowercased()
            let dept = (member.department ?? "").lowercased()
            return job == "director" || dept == "directing"
        }
        var seenDirectors: Set<Int> = []
        let uniqueDirectors = directors.filter { seenDirectors.insert($0.id).inserted }
        if cast.isEmpty && uniqueDirectors.isEmpty { return AnyView(EmptyView()) }
        return AnyView(VStack(alignment: .leading, spacing: 16) {
            Text("团队")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(Color.thText)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 18) {
                    ForEach(uniqueDirectors) { member in
                        creditCard(name: member.name, role: member.job ?? "导演", profileURL: member.profileURL)
                    }
                    ForEach(cast) { member in
                        creditCard(name: member.name, role: member.character, profileURL: member.profileURL)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 24)
            }
            .focusSection()
            .scrollClipDisabled()
        })
    }

    private func creditCard(name: String, role: String?, profileURL: String?) -> some View {
        TVCreditCardLabel(name: name, role: role, profileURL: profileURL)
            .focusable().focusEffectDisabled()
    }

    private struct TVCreditCardLabel: View {
        let name: String
        let role: String?
        let profileURL: String?
        @Environment(\.isFocused) private var focused

        var body: some View {
            VStack(spacing: 8) {
                ZStack {
                    Color(hex: 0x242034)
                    if let profileURL, !profileURL.isEmpty {
                        PosterImage(rawURL: profileURL)
                    } else {
                        Text(String(name.prefix(1)))
                            .font(.system(size: 36, weight: .bold))
                            .foregroundStyle(Color.white.opacity(0.82))
                    }
                }
                .frame(width: 96, height: 96)
                .clipShape(Circle())
                .overlay(
                    Circle().strokeBorder(Color.thFocus.opacity(focused ? 1 : 0), lineWidth: 4)
                )
                .shadow(color: .black.opacity(focused ? 0.45 : 0), radius: 18, y: 8)
                .scaleEffect(focused ? 1.10 : 1)
                .animation(.easeOut(duration: 0.2), value: focused)

                Text(name)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .frame(width: 140)
                if let role, !role.isEmpty {
                    Text(role)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.56))
                        .lineLimit(1)
                        .frame(width: 140)
                }
            }
            .frame(width: 150)
            .padding(.vertical, 6)
        }
    }

    private var displayTitle: String {
        let resolved = app.tvMetadata.displayTitle(for: currentItem, siteKey: route.siteKey)
        if !resolved.isEmpty { return resolved }
        if let title = tmdbDetails?.title, !title.isEmpty { return title }
        return currentItem.title
    }

    private var metadataLine: String {
        var parts: [String] = []
        if let name = site?.name, !name.isEmpty { parts.append(name) }
        if let year = app.tvMetadata.displayYear(for: currentItem, siteKey: route.siteKey) ?? tmdbDetails?.year ?? currentItem.year, !year.isEmpty { parts.append(year) }
        if let type = currentItem.typeName, !type.isEmpty { parts.append(type) }
        if let area = currentItem.area, !area.isEmpty { parts.append(area) }
        let genres = app.tvMetadata.displayGenres(for: currentItem, siteKey: route.siteKey)
        if !genres.isEmpty { parts.append(genres.prefix(3).joined(separator: " / ")) }
        else if let genres = tmdbDetails?.genres, !genres.isEmpty { parts.append(genres.prefix(3).joined(separator: " / ")) }
        if let line = currentLine, let resume = resumeEpisode(for: line),
           let minutes = tmdbEpisode(for: resume.episode, orderIndex: resume.orderIndex)?.runtime, minutes > 0 {
            parts.append("\(minutes) 分钟")
        }
        return parts.joined(separator: " · ")
    }

    private func tagList(detail: MediaDetail) -> [String] {
        if let line = currentLine { return BadgeParser.tags(fromLine: line.name) }
        if let remarks = currentItem.remarks, !remarks.isEmpty { return BadgeParser.tags(fromLine: remarks) }
        if let type = currentItem.typeName, !type.isEmpty { return BadgeParser.tags(fromLine: type) }
        return ["详情"]
    }

    private func synopsisText(detail: MediaDetail?) -> String? {
        if let overview = app.tvMetadata.displayOverview(for: currentItem, siteKey: route.siteKey), !overview.isEmpty {
            return overview
        }
        if let overview = tmdbDetails?.overview?.trimmingCharacters(in: .whitespacesAndNewlines), !overview.isEmpty {
            return overview
        }
        let raw = (detail?.item.content ?? currentItem.content)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return raw?.isEmpty == false ? raw : nil
    }

    private func tmdbEpisode(for episode: Episode, orderIndex: Int) -> TMDBEpisode? {
        guard let number = EpisodeOrderResolver.info(for: episode.name, index: orderIndex).episode else { return nil }
        return tmdbDetails?.episode(number: number)
    }

    private func historyEntry(line: PlayLine, episode: Episode) -> PlaybackHistoryEntry? {
        app.latestHistoryEntry(siteKey: route.siteKey, itemID: currentItem.id, lineFlag: line.flag, episodeID: episode.episodeID)
    }

    private func episodeTitle(episode: Episode, tmdbTitle: String?, manual: Bool) -> String {
        let cleanTMDB = tmdbTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if manual, !cleanTMDB.isEmpty { return cleanTMDB }
        let cleaned = Self.cleanedEpisodeName(episode.name)
        if !cleaned.isEmpty { return cleaned }
        return cleanTMDB.isEmpty ? episode.name : cleanTMDB
    }

    /// Turns long cloud-drive file names such as `[8.5GB]Euphoria.S01E03.2160p.mkv` into a short readable title.
    private static func cleanedEpisodeName(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let ext = MediaFileClassifier.fileExtension(of: text) {
            let suffix = "." + ext
            if text.lowercased().hasSuffix(suffix) {
                text = String(text.dropLast(suffix.count))
            }
        }
        text = text.replacingOccurrences(of: #"\[[^\]]*\]|【[^】]*】"#, with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"[._]+"#, with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let limit = 34
        if text.count > limit {
            text = String(text.prefix(limit)).trimmingCharacters(in: .whitespaces) + "…"
        }
        return text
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
            app.tvMetadata.register(
                item: result.item,
                siteKey: route.siteKey,
                siteName: site.name,
                category: result.item.typeName,
                libraryID: session.libraryID,
                libraryName: session.library.displayName
            )
            let elapsed = Int(Date().timeIntervalSince(started) * 1000)
            app.log(.success, stage: "详情", message: "已读取 \(result.item.title)", detail: "\(site.name) · \(result.lines.count) 条线路 · \(elapsed) ms")
            Task { await loadTMDBMetadata(for: result.item) }
            Task { await app.tvMetadata.refreshRatings(item: result.item, siteKey: route.siteKey, originalTitle: nil, imdbID: nil) }
        } catch {
            let failure = (error as? SourceFailure) ?? SourceFailure(kind: .transport, title: "读取详情失败", message: error.readableMessage, retryable: true)
            self.error = failure
            isLoading = false
            app.log(.error, stage: "详情", message: "读取详情失败", detail: [failure.localizedSummary, failure.detail].compactMap { $0 }.joined(separator: "\n"))
        }
    }

    @MainActor
    private func loadTMDBMetadata(for item: MediaItem) async {
        guard app.tvMetadata.selection(siteKey: route.siteKey, itemID: item.id) != nil || TMDBService.hasAPIKey else {
            tmdbDetails = nil
            return
        }
        tmdbLoading = true
        defer { tmdbLoading = false }
        let videoCount = detail?.lines.map { videoEpisodes(for: $0).count }.max() ?? 1
        let preferTV = videoCount > 1 || (item.typeName?.contains("剧") ?? false) || item.title.contains("季") || item.title.contains("集")
        var selection = app.tvMetadata.selection(siteKey: route.siteKey, itemID: item.id)
        if selection == nil {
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
            let fallback = await TMDBService.fetchDetails(selection: selection, season: firstSeason)
            tmdbDetails = fallback
            if let fallback {
                app.tvMetadata.importDetails(fallback, item: item, siteKey: route.siteKey, manualSelection: false)
            }
        } else {
            tmdbDetails = details
            if let details {
                app.tvMetadata.importDetails(details, item: item, siteKey: route.siteKey, manualSelection: false)
            }
        }
        let loaded = fallbackOrDetails(details)
        await app.tvMetadata.refreshRatings(
            item: item,
            siteKey: route.siteKey,
            originalTitle: loaded?.originalTitle,
            imdbID: loaded?.imdbID
        )
    }

    private func fallbackOrDetails(_ details: TMDBDetails?) -> TMDBDetails? {
        tmdbDetails ?? details
    }

    // MARK: - Direct third-party playback

    @MainActor
    private func launchPlayback(player: ExternalPlayerID, target: TVEpisodePlaybackTarget) async {
        guard !isLaunching else { return }
        guard let session else {
            launchError = "当前没有已连接的媒体库"
            return
        }
        guard let site = session.sites.first(where: { $0.key == route.siteKey }) ?? session.selectedSite else {
            launchError = "找不到条目所属的站点，请返回后重试"
            return
        }
        guard ExternalPlayerAdapter.isInstalled(player) else {
            launchError = "未检测到 \(player.displayName)。请先在 Apple TV 安装该播放器。"
            return
        }
        isLaunching = true
        launchError = nil
        launchStatus = "正在向站点解析播放地址…"
        defer {
            isLaunching = false
            launchStatus = nil
        }
        do {
            let resolution = try await session.client.play(site: site, flag: target.line.flag, episodeID: target.episode.episodeID)
            guard let option = resolution.primaryOption else {
                throw SourceFailure(kind: .protocolViolation, title: "播放接口没有返回地址", message: "站点返回了空地址列表")
            }
            let effectiveRoute = MediaRoute(siteKey: route.siteKey, item: target.item)
            let start = app.resumePosition(for: effectiveRoute, line: target.line, episode: target.episode)
            let filename = playbackFilename(for: option, target: target, format: resolution.format)
            if player == .rex {
                let proxy = try await app.makePlaybackProxyURL(target: option.url, headers: resolution.headers, filename: filename)
                let order = EpisodeOrderResolver.info(for: target.episode.name, index: target.orderIndex)
                var episode = RexBridge.Episode(
                    id: UUID().uuidString,
                    name: order.displayLabel,
                    season: order.season,
                    number: order.episode,
                    url: proxy.absoluteString,
                    headers: [:]
                )
                if let subtitle = matchedSubtitles(for: target.line)[target.episode.episodeID] {
                    launchStatus = "正在解析外挂字幕…"
                    let subtitleResolution = await resolveSubtitlePlay(
                        client: session.client,
                        site: site,
                        flag: target.line.flag,
                        episodeID: subtitle.episodeID
                    )
                    episode.subtitleURL = await registerSubtitleProxy(
                        for: subtitle,
                        resolution: subtitleResolution,
                        site: site,
                        target: target
                    )
                }
                let task = RexBridge.PlaybackTask(
                    title: target.item.title,
                    poster: nil,
                    libraryName: nil,
                    siteName: site.name,
                    lineName: target.line.name,
                    synopsis: nil,
                    startPosition: start,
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
                    playbackTarget = nil
                case .failure(let message):
                    launchError = message
                }
                return
            }
            launchStatus = "正在创建本机播放代理…"
            let handoffURL: String
            if resolution.isWebPage {
                handoffURL = option.url
            } else {
                do {
                    let proxyURL = try await app.makePlaybackProxyURL(
                        target: option.url,
                        headers: resolution.headers,
                        filename: filename
                    )
                    handoffURL = proxyURL.absoluteString
                } catch {
                    if resolution.headers.isEmpty {
                        handoffURL = option.url
                    } else {
                        throw error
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
            if player == .infuse, let subtitle = matchedSubtitles(for: target.line)[target.episode.episodeID] {
                launchStatus = "正在解析外挂字幕…"
                let subtitleResolution = await resolveSubtitlePlay(
                    client: session.client,
                    site: site,
                    flag: target.line.flag,
                    episodeID: subtitle.episodeID
                )
                if let subtitleURL = await registerSubtitleProxy(
                    for: subtitle,
                    resolution: subtitleResolution,
                    site: site,
                    target: target
                ) {
                    handoff.subtitleURL = subtitleURL
                }
            }
            launchStatus = "正在交给 \(player.displayName)…"
            let outcome = await app.launchPlayer(player: player, queue: [handoff], route: effectiveRoute, line: target.line)
            switch outcome {
            case .success:
                playbackTarget = nil
            case .failure(let message):
                launchError = message
            }
        } catch {
            launchError = ((error as? SourceFailure) ?? SourceFailure(kind: .transport, title: "解析播放地址失败", message: error.readableMessage)).localizedSummary
        }
    }

    private func playbackFilename(for option: PlayOption, target: TVEpisodePlaybackTarget, format: String?) -> String {
        let base = "\(target.item.title) - \(target.episode.name)"
        let ext = PlaybackLinkResolver.suggestedExtension(url: option.url, filenameHint: target.episode.name, format: format)
        return PlaybackLinkResolver.sanitizedFilename(base: base, extension: ext)
    }

    private func resolveSubtitlePlay(client: OpenAPIClient, site: OpenSite, flag: String, episodeID: String) async -> PlayResolution? {
        try? await client.play(site: site, flag: flag, episodeID: episodeID)
    }

    private func registerSubtitleProxy(for subtitle: Episode, resolution: PlayResolution?, site: OpenSite, target: TVEpisodePlaybackTarget) async -> String? {
        guard let resolution, !resolution.isWebPage, let option = resolution.primaryOption else { return nil }
        let ext = MediaFileClassifier.subtitleExtension(of: subtitle.name) ?? "srt"
        let filename = PlaybackLinkResolver.sanitizedFilename(base: "\(target.item.title) - \(subtitle.name)", extension: ext)
        do {
            let proxyURL = try await app.makePlaybackProxyURL(target: option.url, headers: resolution.headers, filename: filename)
            return proxyURL.absoluteString
        } catch {
            app.log(.warning, stage: "外挂字幕", message: "外挂字幕代理创建失败", detail: error.readableMessage)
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
}

// MARK: - Legacy playback sheet (kept for reference, no longer presented)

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
            TVAmbientBackground(style: .plain)
                .ignoresSafeArea()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    HStack {
                        Button("关闭") { dismiss() }
                            .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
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
                        .tvGlassCard(radius: 22)
                    }

                    playbackSection
                }
                .padding(.horizontal, 40)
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
        .tvGlassCard(radius: 22)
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
                    .buttonStyle(TVGlassButtonStyle(prominent: true)).focusEffectDisabled()
                }
            case .ready:
                if options.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                                Button(option.name) {
                                    selectedOptionIndex = index
                                }
                                .buttonStyle(TVGlassButtonStyle(prominent: true)).focusEffectDisabled()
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
            .tvGlassCard(radius: 20, tint: Color(hex: 0x211A2E), tintOpacity: 0.42)
        }
        .buttonStyle(TVCardButtonStyle(radius: 20, scale: 1.03)).focusEffectDisabled()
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
