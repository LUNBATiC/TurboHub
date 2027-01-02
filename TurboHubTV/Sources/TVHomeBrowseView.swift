import SwiftUI

/// Immersive 10-foot home screen: a full-bleed hero with an auto-rotating backdrop, followed by
/// independent poster cards in horizontal rows. The top of the page never scrolls on its own.
struct TVHomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(TVCompanionServer.self) private var companion

    @State private var showSitePicker = false
    @State private var showPairing = false
    @State private var registeredSiteKey = ""
    @State private var registeredCategoryID = ""
    @State private var registeredItemCount = 0
    @State private var showActionPanel = false
    @State private var tvHeroIndex = 0
    @State private var rowsEnabled = false
    @State private var shelves: [Shelf] = []
    @State private var recommendations: [MediaItem] = []
    @State private var recent: [PlaybackHistoryEntry] = []
    @State private var expandedShelf: Shelf?
    @State private var expandedShelfSiteKey = ""
    private struct Shelf: Identifiable {
        let id: String
        let title: String
        var items: [MediaItem]
        var category: MediaCategory? = nil
        var page = 1
        var hasMore = false
    }
    @FocusState private var homeFocus: HomeFocus?

    private enum HomeFocus: Hashable {
        case hero
        case menu
        case item(row: String, id: String)
        case more(row: String)

        var rowKey: String? {
            switch self {
            case .item(let row, _), .more(let row):
                return row
            case .hero, .menu:
                return nil
            }
        }
    }

    var body: some View {
        ZStack {
            if let session = app.session, app.activationError == nil {
                TVAmbientBackground()
                    .zIndex(0)
                browseContent(session: session)
                    .id("\(session.libraryID)|\(session.selectedSiteID ?? "")")
                    .disabled(showSitePicker || showActionPanel || expandedShelf != nil)
                    .environment(\.posterOrigin, session.posterOrigin)
                    .task(id: "\(session.selectedSiteID ?? "")|\(session.selectedCategoryID ?? "home")|\(session.items.count)|\(session.items.last?.id ?? "")") {
                        let siteKey = session.selectedSite?.key ?? ""
                        let siteName = session.selectedSiteName
                        let category = session.sectionTitle
                        let categoryID = session.selectedCategoryID ?? "home"
                        if registeredSiteKey != siteKey || registeredCategoryID != categoryID || session.items.count < registeredItemCount {
                            registeredSiteKey = siteKey
                            registeredCategoryID = categoryID
                            registeredItemCount = 0
                        }
                        if session.items.count > registeredItemCount {
                            let fresh = Array(session.items[registeredItemCount...])
                            registeredItemCount = session.items.count
                            app.tvMetadata.register(items: fresh, siteKey: siteKey, siteName: siteName, category: category, libraryID: session.libraryID, libraryName: session.library.displayName)
                        }
                        if let homeItems = session.home?.items, !homeItems.isEmpty {
                            app.tvMetadata.register(items: homeItems, siteKey: siteKey, siteName: siteName, category: "推荐", libraryID: session.libraryID, libraryName: session.library.displayName)
                        }
                    }
            } else if let failure = app.activationError {
                TVAmbientBackground(style: .plain)
                VStack(spacing: 20) {
                    TVFailureCard(
                        failure: failure,
                        retry: {
                            if let id = app.activeLibraryID {
                                Task { await app.activateLibrary(id: id) }
                            }
                        },
                        secondaryTitle: "来源与设置",
                        secondaryAction: { app.path.append(.settings) }
                    )
                    HStack(spacing: 14) {
                        Button("手机扫码配置") { showPairing = true }
                            .buttonStyle(TVGlassButtonStyle(prominent: true))
                        Button("打开配对页") {
                            companion.refreshPairingAddress()
                            showPairing = true
                        }
                        .buttonStyle(TVGlassButtonStyle())
                    }
                }
                .padding(.horizontal, 48)
            } else {
                TVAmbientBackground(style: .plain)
                LaunchPosterSplashView(
                    posterURL: app.launchPosterURL,
                    origin: app.session?.posterOrigin ?? app.activeLibrary?.endpoint?.baseURL,
                    showsProgress: true
                )
            }

            if let session = app.session, app.activationError == nil,
               session.items.isEmpty, !session.hasLoadedSite, session.loadError == nil {
                LaunchPosterSplashView(
                    posterURL: app.launchPosterURL,
                    origin: session.posterOrigin,
                    showsProgress: false
                )
                .zIndex(4)
            }

            if showActionPanel {
                Color.black.opacity(0.22).ignoresSafeArea()
                TVHomeActionPanel(
                    close: { closeActionPanel(restoreFocus: true) },
                    onSite: { showActionPanel = false; showSitePicker = true },
                    onSearch: { showActionPanel = false; app.path.append(.search) },
                    onWall: { showActionPanel = false; app.path.append(.posterWall) },
                    onLibrary: { showActionPanel = false; app.path.append(.history) },
                    onPairing: { showActionPanel = false; showPairing = true },
                    onRefresh: {
                        showActionPanel = false
                        Task { await app.refreshActiveLibrary() }
                    },
                    onSettings: { showActionPanel = false; app.path.append(.settings) }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(.trailing, 36)
                .padding(.top, 26)
                .transition(.scale(scale: 0.96, anchor: .topTrailing).combined(with: .opacity))
                .zIndex(20)
            }

            if showSitePicker, let session = app.session {
                GeometryReader { geometry in
                    let margin = max(28, min(120, geometry.size.width * 0.05))
                    let verticalMargin = max(20, geometry.size.height * 0.04)
                    ZStack(alignment: .topLeading) {
                        Color.black.opacity(0.20)
                            .contentShape(Rectangle())
                            .onTapGesture { showSitePicker = false }
                        TVSitePickerSheet(session: session, isOpen: $showSitePicker)
                            .frame(width: min(580, max(320, geometry.size.width - margin * 2)), alignment: .topLeading)
                            .padding(.leading, margin)
                            .padding(.vertical, verticalMargin)
                    }
                    .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
                }
                .ignoresSafeArea()
                .transition(.move(edge: .leading).combined(with: .opacity))
                .zIndex(21)
            }

            if let shelf = expandedShelf, let session = app.session {
                TVShelfListView(
                    title: shelf.title,
                    siteKey: expandedShelfSiteKey.isEmpty ? (session.selectedSite?.key ?? "") : expandedShelfSiteKey,
                    initialItems: shelf.items,
                    category: shelf.category,
                    initialPage: shelf.page,
                    initialHasMore: shelf.hasMore,
                    posterOrigin: session.posterOrigin,
                    onClose: { closeExpandedShelf() }
                )
                .transition(.opacity)
                .zIndex(30)
            }
        }
        .preferredColorScheme(.dark)
        .focusEffectDisabled()
        .ignoresSafeArea(.container)
        .onAppear {
            guard homeFocus == nil, !shelves.isEmpty || !recommendations.isEmpty else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                if homeFocus == nil && !showActionPanel && !showSitePicker {
                    homeFocus = recommendations.isEmpty ? .menu : .hero
                }
            }
        }
        .onChange(of: showSitePicker) { _, open in
            if !open { homeFocus = .menu }
        }
        .onExitCommand {
            if expandedShelf != nil {
                closeExpandedShelf()
            } else if showActionPanel {
                closeActionPanel(restoreFocus: true)
            } else if showSitePicker {
                showSitePicker = false
            }
        }

        .onChange(of: app.tvMetadata.wallCount) { _, _ in
            guard let session = app.session else { return }
            Task { await prepareRows(session) }
        }
        .animation(.easeInOut(duration: 0.22), value: showSitePicker)
        .animation(.easeInOut(duration: 0.22), value: showActionPanel)
        .sheet(isPresented: $showPairing) {
            TVPairingSheet()
                .environment(companion)
        }
        .task {
            app.prepareLaunchPoster()
            if let session = app.session, !session.hasLoadedSite, !session.isLoading, session.loadError == nil {
                await session.loadSelectedSite()
            }
        }
    }

    // MARK: - Browse content

    @ViewBuilder
    private func browseContent(session: ActiveSession) -> some View {
        GeometryReader { geometry in
            ZStack(alignment: .top) {
                ScrollViewReader { reader in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 0) {
                            heroSection(session: session, width: geometry.size.width, height: geometry.size.height * 0.90)
                                .id("home-top")

                            if session.isLoading && session.items.isEmpty && !session.hasLoadedSite {
                                loadingState
                            } else if let failure = session.loadError, session.items.isEmpty {
                                failureState(failure)
                            } else if session.items.isEmpty {
                                emptyState(session: session)
                            } else {
                                rowsSection(session: session)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .ignoresSafeArea(.container, edges: .top)
                    .onChange(of: homeFocus) { old, next in
                        guard let next, old != nil else { return }
                        if let row = next.rowKey, row != old?.rowKey, rowsEnabled {
                            withAnimation(.easeOut(duration: 0.25)) { reader.scrollTo("section-\(row)", anchor: .center) }
                        } else if next == .hero || next == .menu {
                            withAnimation(.easeOut(duration: 0.25)) { reader.scrollTo("home-top", anchor: .top) }
                        }
                    }
                }
                header(session: session).zIndex(10)
            }
            .task(id: "\(ObjectIdentifier(session))|\(session.selectedSiteID ?? "")|\(session.selectedCategoryID ?? "home")|\(session.items.isEmpty)|\(app.homeLayout)") {
                await prepareRows(session)
            }
            .task(id: "\(tvHeroIndex)|\(recommendations.count)") {
                await runHeroCarousel(session: session)
            }
        }
    }

    private var heroFocused: Bool {
        if case .some(.hero) = homeFocus { return true }
        return false
    }

    private func enterRows() {
        guard let first = shelves.first else { return }
        let id = first.id == "watching" ? recent.first?.id.uuidString : first.items.first?.id
        guard let id else { return }
        rowsEnabled = true
        DispatchQueue.main.async { homeFocus = .item(row: first.id, id: id) }
    }

    private func unique(_ items: [MediaItem]) -> [MediaItem] {
        var seen = Set<String>()
        return items.filter { seen.insert($0.id).inserted }
    }

    @State private var preparedKey = ""

    private func prepareRows(_ session: ActiveSession) async {
        let layoutKey = "\(ObjectIdentifier(session))|\(session.selectedSiteID ?? "")|\(session.selectedCategoryID ?? "home")|\(app.homeLayout)"
        guard !session.items.isEmpty, let site = session.selectedSite, preparedKey != layoutKey else { return }
        preparedKey = layoutKey
        shelves = []
        rowsEnabled = false
        tvHeroIndex = 0
        recommendations = []
        let latest = unique(session.items)
        let hot = unique(session.home?.items ?? [])
        recommendations = Array(unique(hot + latest).filter { !$0.isConfigCenterEntry }.prefix(10))
        recent = app.uniqueRecentHistory.filter { ($0.progressSeconds ?? 0) > 0 && $0.completed != true }
        var layout = app.homeLayout.filter(\.visible).map(\.section)
        if layout == [.hot, .latest, .watching] { layout = [.watching, .hot, .latest] }
        for section in layout {
            switch section {
            case .watching:
                if !recent.isEmpty { shelves.append(Shelf(id: "watching", title: "继续观看", items: [])) }
            case .hot:
                if !hot.isEmpty { shelves.append(Shelf(id: "hot", title: "正在热映", items: hot)) }
            case .latest:
                if !latest.isEmpty && (!layout.contains(.hot) || hot != latest || session.hasMore) {
                    shelves.append(Shelf(id: "latest", title: session.selectedCategory?.name ?? section.title, items: latest, category: session.selectedCategory, page: session.currentPage, hasMore: session.hasMore))
                }
            }
        }
        if shelves.isEmpty && !latest.isEmpty {
            shelves.append(Shelf(id: "all", title: session.sectionTitle, items: latest, category: session.selectedCategory, page: session.currentPage, hasMore: session.hasMore))
        }
        rowsEnabled = true
        let initialFocus: HomeFocus = recommendations.isEmpty ? .menu : .hero
        if !showActionPanel && !showSitePicker && homeFocus == nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                if homeFocus == nil && !showActionPanel && !showSitePicker {
                    homeFocus = initialFocus
                }
            }
        }
        for category in session.home?.categories ?? [] {
            guard !Task.isCancelled else { preparedKey = ""; return }
            if shelves.contains(where: { $0.category?.id == category.id }) { continue }
            guard let page = try? await session.client.category(site: site, categoryID: category.id, page: 1, filters: [:]) else { continue }
            if Task.isCancelled { preparedKey = ""; return }
            if page.items.isEmpty { continue }
            let items = unique(page.items)
            shelves.append(Shelf(id: "category-" + category.id, title: category.name, items: items, category: category, hasMore: page.hasMore))
            app.tvMetadata.register(items: items, siteKey: site.key, siteName: site.name, category: category.name, libraryID: session.libraryID, libraryName: session.library.displayName)
        }
    }

    private func runHeroCarousel(session: ActiveSession) async {
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            let candidates = recommendations
            guard candidates.count > 1, !showSitePicker, !showActionPanel, !showPairing else { continue }
            withAnimation(.easeInOut(duration: 0.55)) {
                tvHeroIndex = (tvHeroIndex + 1) % max(candidates.count, 1)
            }
        }
    }

    @ViewBuilder
    private var loadingState: some View {
        TVSpinnerRow(text: "正在加载 \(app.session?.selectedSiteName ?? "站点")…")
            .frame(maxWidth: .infinity, minHeight: 260)
    }

    @ViewBuilder
    private func failureState(_ failure: SourceFailure) -> some View {
        TVFailureCard(
            failure: failure,
            retry: { Task { await app.refreshActiveLibrary() } },
            secondaryTitle: "来源与设置",
            secondaryAction: { app.path.append(.settings) }
        )
        .padding(.horizontal, 90)
        .padding(.top, 42)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func emptyState(session: ActiveSession) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "rectangle.stack.badge.play")
                .font(.system(size: 54, weight: .medium))
                .foregroundStyle(Color.thAccent)
            Text("这个站点暂时没有内容")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(Color.thText)
            Text("可以在手机上切换站点、刷新来源，或打开源设置中心检查登录状态。")
                .font(.system(size: 20))
                .foregroundStyle(Color.thSecondary)
            HStack(spacing: 14) {
                Button("切换站点") { showSitePicker = true }
                    .buttonStyle(TVGlassButtonStyle(prominent: true))
                Button("刷新") { Task { await app.refreshActiveLibrary() } }
                    .buttonStyle(TVGlassButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, minHeight: 360)
        .padding(.horizontal, 60)
    }

    // MARK: - Header

    private func header(session: ActiveSession) -> some View {
        HStack(alignment: .center) {
            TVLibraryAvatar(session: session)
            Spacer()
            Button {
                showActionPanel = true
            } label: {
                TVGlassCircleLabel(systemName: "square.grid.2x2.fill", size: 52)
            }
            .buttonStyle(TVCircleButtonStyle())
            .onMoveCommand { direction in
                if direction == .down {
                    if recommendations.isEmpty { enterRows() } else { homeFocus = .hero }
                }
            }
            .focused($homeFocus, equals: .menu)
            .accessibilityLabel("功能菜单")
        }
        .padding(.horizontal, 52)
        .padding(.top, 40)
    }

    // MARK: - Hero

    private func tvHeroCandidates(_ session: ActiveSession) -> [MediaItem] {
        recommendations
    }

    private func tvHeroItem(_ session: ActiveSession) -> MediaItem? {
        let candidates = tvHeroCandidates(session)
        guard !candidates.isEmpty else { return nil }
        return candidates[tvHeroIndex % candidates.count]
    }

    private func tvHeroBackdrop(_ session: ActiveSession) -> String? {
        guard let item = tvHeroItem(session) else { return app.tvMetadata.focusedPosterURL }
        let siteKey = session.selectedSite?.key ?? ""
        let hub = app.tvMetadata
        if hub.hasManualSelection(siteKey: siteKey, itemID: item.id) {
            return hub.backdropURL(for: item, siteKey: siteKey)
        }
        return hub.cached(siteKey: siteKey, itemID: item.id)?.backdropURL ?? hub.posterURL(for: item, siteKey: siteKey)
    }

    private func stepHero(by delta: Int) {
        guard let session = app.session else { return }
        let count = tvHeroCandidates(session).count
        guard count > 1 else { return }
        withAnimation(.easeInOut(duration: 0.6)) {
            tvHeroIndex = (tvHeroIndex + delta + count) % count
        }
    }

    @ViewBuilder
    private func heroSection(session: ActiveSession, width: CGFloat, height: CGFloat) -> some View {
        let candidates = tvHeroCandidates(session)
        if let item = tvHeroItem(session) {
            let siteKey = session.selectedSite?.key ?? ""
            let hub = app.tvMetadata
            let poster = hub.posterURL(for: item, siteKey: siteKey)
            let backdrop: String? = {
                if hub.hasManualSelection(siteKey: siteKey, itemID: item.id) {
                    return hub.backdropURL(for: item, siteKey: siteKey)
                }
                return hub.cached(siteKey: siteKey, itemID: item.id)?.backdropURL ?? poster
            }()
            let title = hub.displayTitle(for: item, siteKey: siteKey)
            let cached = hub.cached(siteKey: siteKey, itemID: item.id)
            let custom = hub.override(siteKey: siteKey, itemID: item.id)
            let logo = cached?.logoURL
            let overview = custom?.overview ?? cached?.overview ?? item.content
            let subtitle = heroSubtitle(item: item, siteKey: siteKey)
            Button {
                openHero(item: item, siteKey: siteKey)
            } label: {
                ZStack(alignment: .bottomLeading) {
                    TVHeroArtwork(url: custom?.backdropURL ?? backdrop, fallback: poster)
                        .opacity(heroFocused ? 1 : 0.78)
                        .frame(width: width, height: height)
                    VStack(alignment: .leading, spacing: 10) {
                        TVHeroTitle(title: title, logo: logo)
                            .frame(maxWidth: min(width * 0.60, 1100), alignment: .leading)
                        if !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.system(size: 21, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.88))
                                .lineLimit(1)
                        } else {
                            Color.clear.frame(height: 25)
                        }
                        Group {
                            if let overview {
                                let trimmed = overview.trimmingCharacters(in: .whitespacesAndNewlines)
                                if !trimmed.isEmpty {
                                    Text(trimmed)
                                        .font(.system(size: 20))
                                        .foregroundStyle(.white.opacity(0.88))
                                        .lineSpacing(3)
                                        .lineLimit(2)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .frame(maxWidth: width * 0.45, alignment: .leading)
                                }
                            }
                        }
                        .frame(height: 50, alignment: .topLeading)
                        heroRatingsRow(item: item, siteKey: siteKey)
                            .frame(height: 26, alignment: .leading)
                    }
                    .padding(20)
                    .background(
                        TVGlassSurface(
                            shape: RoundedRectangle(cornerRadius: TVGlassStyle.radius, style: .continuous),
                            forcedFocused: heroFocused
                        )
                    )
                    .padding(.leading, 40)
                    .padding(.trailing, 60)
                    .padding(.bottom, 40)
                    .id(item.id)
                    .transition(.opacity)
                    .animation(.easeInOut(duration: 0.35), value: item.id)

                    if candidates.count > 1 {
                        HStack(spacing: 7) {
                            ForEach(Array(candidates.enumerated()), id: \.element.id) { index, candidate in
                                Circle()
                                    .fill(index == tvHeroIndex % candidates.count ? Color.white : Color.white.opacity(0.30))
                                    .frame(width: 9, height: 9)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.bottom, 22)
                        .allowsHitTesting(false)
                    }
                }
                .frame(width: width, height: height, alignment: .bottomLeading)
                .clipped()
            }
            .buttonStyle(TVBareStyle())
            .focused($homeFocus, equals: .hero)
            .onMoveCommand { direction in
                switch direction {
                case .up: homeFocus = .menu
                case .down: enterRows()
                case .left: stepHero(by: -1)
                case .right: stepHero(by: 1)
                default: break
                }
            }
            .accessibilityLabel("\(title)，\(subtitle)")
            .accessibilityHint("按确认进入详情，左右切换推荐")
        } else {
            Color(hex: 0x111121).frame(width: width, height: height)
        }
    }

    private func heroSubtitle(item: MediaItem, siteKey: String) -> String {
        let hub = app.tvMetadata
        var parts: [String] = []
        let genres = hub.displayGenres(for: item, siteKey: siteKey)
        if !genres.isEmpty {
            parts.append(genres.prefix(3).joined(separator: " "))
        } else if let remarks = item.remarks?.trimmingCharacters(in: .whitespacesAndNewlines), !remarks.isEmpty {
            parts.append(remarks)
        } else if let type = item.typeName?.trimmingCharacters(in: .whitespacesAndNewlines), !type.isEmpty {
            parts.append(type)
        }
        if let year = hub.displayYear(for: item, siteKey: siteKey), !year.isEmpty,
           !parts.contains(where: { $0.contains(year) }) {
            parts.append(year)
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func heroRatingsRow(item: MediaItem, siteKey: String) -> some View {
        let hub = app.tvMetadata
        let tmdb = hub.displayRating(for: item, siteKey: siteKey)
        let extra = hub.ratings(for: siteKey, itemID: item.id)
        let items: [(String, String, String)] = {
            var values: [(String, String, String)] = []
            if let tmdb, tmdb > 0 { values.append(("TMDB", String(format: "%.1f", tmdb), "star.fill")) }
            if let imdb = extra?.imdb, imdb > 0 { values.append(("IMDb", String(format: "%.1f", imdb), "star.fill")) }
            if let douban = extra?.douban, douban > 0 { values.append(("豆瓣", String(format: "%.1f", douban), "star.fill")) }
            if let rt = extra?.rottentomatoes, rt > 0 { values.append(("烂番茄", "\(rt)%", "checkmark.seal.fill")) }
            return values
        }()
        if !items.isEmpty {
            HStack(spacing: 18) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, entry in
                    HStack(spacing: 6) {
                        Image(systemName: entry.2)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(entry.0 == "TMDB" ? Color(hex: 0x8BE28B) : (entry.0 == "豆瓣" ? Color(hex: 0x8BE28B) : Color(hex: 0xF2C14E)))
                        Text(entry.0)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.72))
                        Text(entry.1)
                            .font(.system(size: 20, weight: .heavy))
                            .foregroundStyle(.white)
                    }
                }
            }
        }
    }

    private func openHero(item: MediaItem, siteKey: String) {
        app.path.append(.detail(MediaRoute(siteKey: siteKey, item: item)))
    }

    // MARK: - Rows

    @ViewBuilder
    private func rowsSection(session: ActiveSession) -> some View {
        let siteKey = session.selectedSite?.key ?? ""
        VStack(alignment: .leading, spacing: 28) {
            ForEach(shelves) { row in
                if row.id == "watching" {
                    historyRow(sectionKey: row.id, entries: recent, onMore: { app.path.append(.history) })
                } else {
                    posterRow(sectionKey: row.id, title: row.title, items: row.items, siteKey: siteKey, onMore: { openShelf(row) })
                }
            }
        }
        .padding(.top, 36)
        .padding(.bottom, 64)
    }

    private func openShelf(_ shelf: Shelf) {
        expandedShelfSiteKey = app.session?.selectedSite?.key ?? ""
        expandedShelf = shelf
    }

    private func closeExpandedShelf() {
        guard let shelf = expandedShelf else { return }
        expandedShelf = nil
        let target: HomeFocus = shelves.contains(where: { $0.id == shelf.id })
            ? .more(row: shelf.id)
            : (recommendations.isEmpty ? .menu : .hero)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            homeFocus = nil
            DispatchQueue.main.async {
                homeFocus = target
            }
        }
    }

    private func posterRow(sectionKey: String, title: String, items: [MediaItem], siteKey: String, onMore: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 18) {
                Text(title)
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 20)
                Button(action: onMore) {
                    HStack(spacing: 5) {
                        Text("更多")
                        Image(systemName: "chevron.right")
                            .font(.system(size: 16, weight: .bold))
                    }
                }
                .buttonStyle(TVMoreButtonStyle())
                .focused($homeFocus, equals: .more(row: sectionKey))
                .accessibilityLabel("查看全部 \(title)")
            }
            .padding(.horizontal, 52)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 18) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        let focusValue = HomeFocus.item(row: sectionKey, id: item.id)
                        Button {
                            app.path.append(.detail(MediaRoute(siteKey: siteKey, item: item)))
                        } label: {
                            TVPosterCard(item: item, siteKey: siteKey, source: sourceLabel(siteKey: siteKey, index: index, section: sectionKey))
                                .frame(width: 232)
                        }
                        .buttonStyle(TVBareStyle())
                        .zIndex(homeFocus == Optional(focusValue) ? 1 : 0)
                        .task(id: homeFocus == Optional(focusValue)) {
                            if homeFocus == Optional(focusValue) && index >= items.count - 3 { await more(sectionKey) }
                        }
                        .focused($homeFocus, equals: focusValue)
                        .opacity(homeFocus?.rowKey == sectionKey && homeFocus != Optional(focusValue) ? 0.85 : 1)
                        .animation(.easeOut(duration: 0.18), value: homeFocus)
                    }
                }
                .padding(.horizontal, 52)
                .padding(.vertical, 26)
            }
            .focusSection()
            .scrollClipDisabled()
            .frame(height: 470)
        }
        .id("section-\(sectionKey)")
    }

    private func more(_ key: String) async {
        guard let row = shelves.first(where: { $0.id == key }), row.hasMore, let category = row.category,
              let session = app.session, let site = session.selectedSite,
              let page = try? await session.client.category(site: site, categoryID: category.id, page: row.page + 1, filters: [:]),
              !Task.isCancelled, let i = shelves.firstIndex(where: { $0.id == key && $0.page == row.page }) else { return }
        shelves[i].items = unique(row.items + page.items)
        shelves[i].page = page.page
        shelves[i].hasMore = page.hasMore
        app.tvMetadata.register(items: page.items, siteKey: site.key, siteName: site.name, category: category.name, libraryID: session.libraryID, libraryName: session.library.displayName)
    }

    private func sourceLabel(siteKey: String, index: Int, section: String) -> String? {
        guard let session = app.session else { return nil }
        let site = session.sites.first { $0.key == siteKey }
        let name = site?.name ?? session.selectedSiteName
        if section == "latest" || section == "hot" {
            return name.isEmpty ? nil : name
        }
        return nil
    }

    private func historyRow(sectionKey: String, entries: [PlaybackHistoryEntry], onMore: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 18) {
                Text("继续观看")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 20)
                Button(action: onMore) {
                    HStack(spacing: 5) {
                        Text("更多")
                        Image(systemName: "chevron.right")
                            .font(.system(size: 16, weight: .bold))
                    }
                }
                .buttonStyle(TVMoreButtonStyle())
                .focused($homeFocus, equals: .more(row: sectionKey))
                .accessibilityLabel("查看全部 继续观看")
            }
            .padding(.horizontal, 52)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 18) {
                    ForEach(entries) { entry in
                        let focusValue = HomeFocus.item(row: sectionKey, id: entry.id.uuidString)
                        Button {
                            Task { await app.openHistoryEntry(entry) }
                        } label: {
                            TVHistoryCard(entry: entry, siteKey: entry.siteKey, siteName: entry.siteName)
                                .frame(width: 430)
                        }
                        .buttonStyle(TVBareStyle())
                        .zIndex(homeFocus == Optional(focusValue) ? 1 : 0)
                        .focused($homeFocus, equals: focusValue)
                        .opacity(homeFocus?.rowKey == sectionKey && homeFocus != Optional(focusValue) ? 0.85 : 1)
                        .animation(.easeOut(duration: 0.18), value: homeFocus)
                    }
                }
                .padding(.horizontal, 52)
                .padding(.vertical, 26)
            }
            .focusSection()
            .scrollClipDisabled()
            .frame(height: 384)
        }
        .id("section-\(sectionKey)")
    }

    private func closeActionPanel(restoreFocus: Bool) {
        showActionPanel = false
        if restoreFocus {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                homeFocus = .menu
            }
        }
    }
}

/// Small circular library mark pinned to the upper-left of the home screen.
private struct TVLibraryAvatar: View {
    let session: ActiveSession

    var body: some View {
        ZStack {
            TVGlassSurface(shape: Circle())
            if let icon = session.library.metadata?.iconURL,
               let url = ImageURL.resolve(icon, origin: nil) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        fallback
                    }
                }
            } else {
                fallback
            }
        }
        .frame(width: 48, height: 48)
        .clipShape(Circle())
    }

    private var fallback: some View {
        Text(session.library.metadata?.emoji ?? session.library.emoji)
            .font(.system(size: 24, weight: .bold))
            .foregroundStyle(.white)
    }
}

/// Wide 16:9 "continue watching" card with a progress strip and optional real playback progress.
private struct TVHistoryCard: View {
    let entry: PlaybackHistoryEntry
    let siteKey: String
    let siteName: String

    @Environment(AppModel.self) private var app
    @Environment(\.isFocused) private var focused

    private var poster: String? {
        if let poster = entry.posterURL, !poster.isEmpty { return poster }
        let item = MediaItem(id: entry.itemID, title: entry.itemTitle, poster: entry.posterURL)
        return app.tvMetadata.posterURL(for: item, siteKey: siteKey)
    }

    private var progressLabel: String? {
        if entry.completed == true { return "已看完" }
        if let progress = entry.progressSeconds, progress >= 1 { return "看到 \(Self.format(progress))" }
        if let fraction = entry.resumeFraction { return String(format: "%.0f%%", fraction * 100) }
        return nil
    }

    private static func format(_ seconds: Double) -> String {
        let total = Int(max(0, seconds))
        if total >= 3600 {
            return String(format: "%d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
        }
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                Color(hex: 0x191925)
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .overlay(PosterImage(rawURL: poster))
                    .clipped()
                LinearGradient(colors: [.black.opacity(0.48), .clear, .black.opacity(0.55)], startPoint: .top, endPoint: .bottom)
                    .allowsHitTesting(false)
                if let progressLabel {
                    Text(progressLabel)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(
                            TVGlassSurface(shape: Capsule(style: .continuous))
                        )
                        .padding(12)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                if let fraction = entry.resumeFraction {
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.28))
                            Capsule().fill(Color.white)
                                .frame(width: max(4, proxy.size.width * fraction))
                        }
                    }
                    .frame(height: 4)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(entry.itemTitle)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.45), radius: 3, x: 0, y: 1)
                    .lineLimit(1)
                Text("继续观看 · \(siteName.isEmpty ? entry.lineName : siteName) · \(entry.episodeName)")
                    .font(.system(size: 16))
                    .foregroundStyle(.white.opacity(0.76))
                    .lineLimit(1)
            }
            .padding(.top, 12)
            .padding(.horizontal, 4)
        }
        .padding(8)
        .background(
            TVGlassSurface(
                shape: RoundedRectangle(cornerRadius: TVGlassStyle.radius, style: .continuous),
                forcedFocused: focused
            )
        )
        .scaleEffect(focused ? 1.05 : 1)
        .animation(.easeOut(duration: 0.2), value: focused)
    }
}
