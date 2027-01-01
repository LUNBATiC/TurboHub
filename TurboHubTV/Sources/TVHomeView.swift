import SwiftUI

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
    @FocusState private var homeFocus: HomeFocus?
    @FocusState private var focusedSectionItem: String?
    @State private var lastScrollSection = ""
    @State private var didInitialFocus = false

    private enum HomeFocus: Hashable {
        case menu
        case heroDetail
        case heroChange
        case category(String)
    }

    var body: some View {
        ZStack {
            TVHomeAmbientBackground()

            if let session = app.session, app.activationError == nil {
                browseContent(session: session)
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
                            .buttonStyle(TVGlassButtonStyle(prominent: true)).focusEffectDisabled()
                        Button("打开配对页") {
                            companion.refreshPairingAddress()
                            showPairing = true
                        }
                        .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                    }
                }
                .padding(.horizontal, 48)
            } else {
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
        }
        .preferredColorScheme(.dark)
        .task {
            app.prepareLaunchPoster()
            if let session = app.session, !session.hasLoadedSite, !session.isLoading, session.loadError == nil {
                await session.loadSelectedSite()
            }
        }
        .ignoresSafeArea(.container, edges: .horizontal)
        .disabled(showSitePicker || showActionPanel)
        .overlay(alignment: .topTrailing) {
            if showActionPanel {
                ZStack(alignment: .topTrailing) {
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
                            homeFocus = .menu
                        },
                        onSettings: { showActionPanel = false; app.path.append(.settings) }
                    )
                    .padding(.trailing, 24)
                    .padding(.top, 22)
                    .transition(.scale(scale: 0.96, anchor: .topTrailing).combined(with: .opacity))
                }
                .onExitCommand { closeActionPanel(restoreFocus: true) }
            }
        }
        .overlay(alignment: .topLeading) {
            if showSitePicker, let session = app.session {
                ZStack(alignment: .topLeading) {
                    Color.black.opacity(0.20).ignoresSafeArea()
                    TVSitePickerSheet(session: session, isOpen: $showSitePicker)
                        .padding(.leading, 16).padding(.vertical, 10)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
                .onExitCommand {
                    showSitePicker = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { homeFocus = .menu }
                }
            }
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: showSitePicker)
        .animation(.spring(response: 0.30, dampingFraction: 0.82), value: showActionPanel)
        .onChange(of: app.session?.selectedCategoryID) { _, _ in tvHeroIndex = 0 }
        .onChange(of: showSitePicker) { _, open in
            if !open, !showActionPanel {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { homeFocus = .menu }
            }
        }
        .sheet(isPresented: $showPairing) {
            TVPairingSheet()
                .environment(companion)
        }
    }

    private func closeActionPanel(restoreFocus: Bool) {
        showActionPanel = false
        if restoreFocus {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                homeFocus = .menu
            }
        }
    }

    @ViewBuilder
    private func browseContent(session: ActiveSession) -> some View {
        VStack(spacing: 0) {
            header(session: session)
                .padding(.horizontal, 40)
                .padding(.top, 28)
                .padding(.bottom, 16)

            if session.isLoading && session.items.isEmpty && !session.hasLoadedSite {
                Spacer()
                TVSpinnerRow(text: "正在加载 \(session.selectedSiteName)…")
                Spacer()
            } else if let failure = session.loadError, session.items.isEmpty {
                Spacer()
                TVFailureCard(
                    failure: failure,
                    retry: { Task { await app.refreshActiveLibrary() } },
                    secondaryTitle: "来源与设置",
                    secondaryAction: { app.path.append(.settings) }
                )
                .padding(.horizontal, 90)
                Spacer()
            } else if session.items.isEmpty {
                Spacer()
                VStack(spacing: 14) {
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
                            .buttonStyle(TVGlassButtonStyle(prominent: true)).focusEffectDisabled()
                        Button("刷新") { Task { await app.refreshActiveLibrary() } }
                            .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                    }
                }
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 24) {
                            if let hero = tvHeroItem(session) {
                                tvHero(session: session, item: hero)
                            }
                            if let categories = session.home?.categories, !categories.isEmpty {
                                categoryBar(session: session, categories: categories)
                            }
                            tvHorizontalSections(session: session)
                            posterGrid(session: session)
                        }
                        .padding(.horizontal, 40)
                        .padding(.top, 14)
                        .padding(.bottom, 70)
                        .id("home-top")
                    }
                    .onChange(of: homeFocus) { _, focus in
                        guard let focus else { return }
                        switch focus {
                        case .menu, .heroDetail, .heroChange, .category(_):
                            lastScrollSection = ""
                            withAnimation(.easeInOut(duration: 0.22)) {
                                proxy.scrollTo("home-top", anchor: .top)
                            }
                        }
                    }
                    .onChange(of: focusedSectionItem) { _, key in
                        guard let key,
                              let section = key.split(separator: "|").first.map(String.init),
                              section != lastScrollSection else { return }
                        lastScrollSection = section
                        withAnimation(.easeInOut(duration: 0.22)) {
                            proxy.scrollTo("section-\(section)", anchor: .top)
                        }
                    }
                }
                .task {
                    guard !didInitialFocus else { return }
                    didInitialFocus = true
                    try? await Task.sleep(nanoseconds: 160_000_000)
                    if homeFocus == nil {
                        homeFocus = .menu
                    }
                }
            }
        }
    }

    private func header(session: ActiveSession) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 10) {
                    Text(session.library.emoji)
                        .font(.system(size: 30))
                    Text(session.library.displayName)
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(Color.thText)
                        .lineLimit(1)
                }
                Text("\(session.selectedSiteName) · \(session.library.kindLabel)")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Color.thSecondary)
            }
            Spacer(minLength: 20)
            Button {
                showActionPanel = true
            } label: {
                TVGlassCircleLabel(systemName: "square.grid.2x2.fill", size: 58)
            }
            .buttonStyle(TVCircleButtonStyle(scale: 1.06))
            .focusEffectDisabled()
            .focused($homeFocus, equals: .menu)
            .accessibilityLabel("功能菜单")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .tvGlassCard(radius: 28, tint: Color(hex: 0x231B2E), tintOpacity: 0.58)
    }

    // MARK: Immersive home hero & rows

    private func tvHeroCandidates(_ session: ActiveSession) -> [MediaItem] {
        Array(session.items.filter { !$0.isConfigCenterEntry }.prefix(8))
    }

    private func tvHeroItem(_ session: ActiveSession) -> MediaItem? {
        let candidates = tvHeroCandidates(session)
        guard !candidates.isEmpty else { return nil }
        return candidates[min(tvHeroIndex, candidates.count - 1) % candidates.count]
    }

    private func tvHero(session: ActiveSession, item: MediaItem) -> some View {
        let siteKey = session.selectedSite?.key ?? ""
        let hub = app.tvMetadata
        let candidates = tvHeroCandidates(session)
        let poster = hub.posterURL(for: item, siteKey: siteKey)
        let backdrop = hub.backdropURL(for: item, siteKey: siteKey) ?? poster
        let title = hub.displayTitle(for: item, siteKey: siteKey)
        let overview = hub.displayOverview(for: item, siteKey: siteKey) ?? item.content?.trimmingCharacters(in: .whitespacesAndNewlines)
        let rating = hub.displayRating(for: item, siteKey: siteKey)
        let year = hub.displayYear(for: item, siteKey: siteKey)
        return ZStack(alignment: .bottomLeading) {
            GeometryReader { geometry in
                Group {
                    if backdrop != nil {
                        PosterImage(rawURL: backdrop)
                            .frame(width: geometry.size.width, height: 380)
                            .clipped()
                            .blur(radius: 28)
                            .scaleEffect(1.10)
                            .opacity(0.50)
                    } else {
                        LinearGradient(colors: [Color(hex: 0x4A2B68), Color(hex: 0x1A1424)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    }
                }
            }
            .frame(height: 380)

            LinearGradient(
                colors: [Color.black.opacity(0.10), Color(hex: 0x0B0911).opacity(0.34), Color(hex: 0x0B0911).opacity(0.78)],
                startPoint: .top,
                endPoint: .bottom
            )

            HStack(alignment: .bottom, spacing: 30) {
                PosterImage(rawURL: poster)
                    .frame(width: 204, height: 292)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white.opacity(0.24), lineWidth: 0.9))
                    .shadow(color: .black.opacity(0.46), radius: 20, x: 0, y: 12)

                VStack(alignment: .leading, spacing: 11) {
                    Text(title)
                        .font(.system(size: 43, weight: .heavy))
                        .foregroundStyle(Color.white)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .shadow(color: .black.opacity(0.42), radius: 8, x: 0, y: 3)

                    HStack(spacing: 10) {
                        if let remarks = item.remarks?.trimmingCharacters(in: .whitespacesAndNewlines), !remarks.isEmpty {
                            InfoBadge(text: remarks, color: .thAccent)
                        }
                        if let rating, rating > 0 {
                            InfoBadge(text: String(format: "TMDB %.1f", rating), color: .thGreen)
                        }
                        if let year, !year.isEmpty {
                            InfoBadge(text: year, color: .thSecondary)
                        } else if let type = item.typeName, !type.isEmpty {
                            InfoBadge(text: type, color: .thSecondary)
                        }
                    }
                    if let overview, !overview.isEmpty {
                        Text(overview)
                            .font(.system(size: 19))
                            .foregroundStyle(Color.thText.opacity(0.88))
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: 1080, alignment: .leading)
                    }
                    HStack(spacing: 14) {
                        Button {
                            app.path.append(.detail(MediaRoute(siteKey: siteKey, item: item)))
                        } label: {
                            Label("查看详情", systemImage: "info.circle.fill")
                        }
                        .buttonStyle(TVGlassButtonStyle(prominent: true)).focusEffectDisabled()
                        .focused($homeFocus, equals: .heroDetail)

                        if candidates.count > 1 {
                            Button {
                                withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                                    tvHeroIndex = (tvHeroIndex + 1) % candidates.count
                                }
                            } label: {
                                Label("换一部", systemImage: "arrow.triangle.2.circlepath")
                            }
                            .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                            .focused($homeFocus, equals: .heroChange)
                        }
                    }
                    .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 26)
            .padding(.top, 24)
            .padding(.bottom, 22)
        }
        .frame(height: 376)
        .frame(maxWidth: .infinity)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.36), Color.white.opacity(0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.1
                )
                .allowsHitTesting(false)
        )
        .shadow(color: .black.opacity(0.28), radius: 24, x: 0, y: 12)
    }

    @ViewBuilder
    private func tvHorizontalSections(session: ActiveSession) -> some View {
        let siteKey = session.selectedSite?.key ?? ""
        ForEach(app.homeLayout) { preference in
            if preference.visible {
                tvHomeSection(preference.section, session: session, siteKey: siteKey)
            }
        }
    }

    @ViewBuilder
    private func tvHomeSection(_ section: HomeSectionKind, session: ActiveSession, siteKey: String) -> some View {
        switch section {
        case .hot:
            let hot = (session.home?.items.isEmpty == false ? session.home?.items : session.items) ?? []
            if !hot.isEmpty {
                tvPosterRow(sectionKey: section.rawValue, title: section.title, items: Array(hot.prefix(14)), siteKey: siteKey)
            }
        case .latest:
            if !session.items.isEmpty {
                tvPosterRow(sectionKey: section.rawValue, title: section.title, items: Array(session.items.prefix(14)), siteKey: siteKey)
            }
        case .watching:
            let recent = app.uniqueRecentHistory
            if !recent.isEmpty {
                tvHistoryRow(sectionKey: section.rawValue, entries: Array(recent.prefix(14)))
            }
        }
    }

    private func tvPosterRow(sectionKey: String, title: String, items: [MediaItem], siteKey: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(Color.white)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 22) {
                    ForEach(items) { item in
                        Button {
                            app.path.append(.detail(MediaRoute(siteKey: siteKey, item: item)))
                        } label: {
                            TVPosterCard(item: item, siteKey: siteKey)
                                .frame(width: 236)
                        }
                        .buttonStyle(TVCardButtonStyle(radius: 24, scale: 1.055)).focusEffectDisabled()
                        .focused($focusedSectionItem, equals: "\(sectionKey)|\(item.id)")
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 12)
            }
        }
        .id("section-\(sectionKey)")
    }

    private func tvHistoryRow(sectionKey: String, entries: [PlaybackHistoryEntry]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("正在追剧")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(Color.white)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 22) {
                    ForEach(entries) { entry in
                        Button {
                            Task { await app.openHistoryEntry(entry) }
                        } label: {
                            TVPosterCard(
                                item: MediaItem(
                                    id: entry.itemID,
                                    title: entry.itemTitle,
                                    poster: entry.posterURL,
                                    remarks: entry.completed == true ? "已看完" : entry.episodeName
                                ),
                                siteKey: entry.siteKey
                            )
                            .frame(width: 236)
                        }
                        .buttonStyle(TVCardButtonStyle(radius: 24, scale: 1.055)).focusEffectDisabled()
                        .focused($focusedSectionItem, equals: "\(sectionKey)|\(entry.id.uuidString)")
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 12)
            }
        }
        .id("section-\(sectionKey)")
    }

    private func categoryBar(session: ActiveSession, categories: [MediaCategory]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(categories) { category in
                    let selected = session.selectedCategoryID == category.id
                    Button {
                        Task { await session.selectCategory(category) }
                    } label: {
                        Text(category.name)
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 22)
                            .padding(.vertical, 12)
                            .background(.ultraThinMaterial, in: Capsule(style: .continuous))
                            .background(
                                Color.white.opacity(selected ? 0.13 : 0.04),
                                in: Capsule(style: .continuous)
                            )
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(
                                        selected ? Color.white.opacity(0.65) : Color.white.opacity(0.14),
                                        lineWidth: selected ? 1.4 : 0.8
                                    )
                            )
                            .shadow(color: .black.opacity(0.16), radius: 10, x: 0, y: 5)
                    }
                    .buttonStyle(TVCardButtonStyle(radius: 24, scale: 1.055)).focusEffectDisabled()
                    .focused($homeFocus, equals: .category(category.id))
                }
            }
            .padding(.vertical, 6)
        }
    }

    private func posterGrid(session: ActiveSession) -> some View {
        let siteKey = session.selectedSite?.key ?? ""
        let columns = Array(repeating: GridItem(.flexible(), spacing: 22, alignment: .top), count: 6)
        return VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .firstTextBaseline) {
                Text(session.sectionTitle)
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(Color.thText)
                Text("\(session.totalCount) 个条目")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(Color.thSecondary)
                Spacer()
                if session.isLoadingMore {
                    ProgressView()
                        .tint(Color.thAccent)
                }
            }
            LazyVGrid(columns: columns, spacing: 26) {
                ForEach(session.items) { item in
                    Button {
                        app.path.append(.detail(MediaRoute(siteKey: siteKey, item: item)))
                    } label: {
                        TVPosterCard(item: item, siteKey: siteKey)
                    }
                    .buttonStyle(TVCardButtonStyle(radius: 24, scale: 1.055)).focusEffectDisabled()
                    .focused($focusedSectionItem, equals: "grid|\(item.id)")
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 12)
            .id("section-grid")
            if session.hasMore {
                HStack {
                    Spacer()
                    Button {
                        Task { await session.loadMore() }
                    } label: {
                        Text(session.isLoadingMore ? "正在加载…" : "加载更多")
                            .font(.system(size: 21, weight: .bold))
                            .padding(.horizontal, 26)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(TVGlassButtonStyle(prominent: true)).focusEffectDisabled()
                    .disabled(session.isLoadingMore)
                    Spacer()
                }
                .padding(.top, 8)
            }
            if let failure = session.loadMoreError {
                Text(failure.localizedSummary)
                    .font(.system(size: 16))
                    .foregroundStyle(Color.thRed)
            }
        }
    }
}

struct TVSitePickerSheet: View {
    let session: ActiveSession
    @Binding var isOpen: Bool
    @Environment(AppModel.self) private var app
    @FocusState private var focusedSiteKey: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("切换站点")
                        .font(.system(size: 36, weight: .bold))
                        .foregroundStyle(Color.thText)
                    Text("选择后电视首页会加载该站点")
                        .font(.system(size: 19))
                        .foregroundStyle(Color.thSecondary)
                }
                Spacer()
                Button("关闭") { isOpen = false }
                    .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
            }
            ScrollView(showsIndicators: false) {
                LazyVGrid(columns: [GridItem(.flexible())], spacing: 12) {
                    ForEach(session.sites) { site in
                        Button {
                            Task {
                                await app.chooseSite(site)
                                isOpen = false
                            }
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(site.name)
                                        .font(.system(size: 22, weight: .semibold))
                                        .foregroundStyle(Color.thText)
                                        .lineLimit(1)
                                    Text(site.key)
                                        .font(.system(size: 14, design: .monospaced))
                                        .foregroundStyle(Color.thTertiary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 8)
                                if site.id == session.selectedSiteID {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 24, weight: .semibold))
                                        .foregroundStyle(Color.thGreen)
                                }
                            }
                            .padding(18)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .tvGlassCard(radius: 18, tint: Color(hex: 0x372342), tintOpacity: 0.55)
                        }
                        .buttonStyle(TVCardButtonStyle(radius: 18, scale: 1.03)).focusEffectDisabled()
                        .focused($focusedSiteKey, equals: site.key)
                    }
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 8)
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 28)
        .frame(width: 580)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .background(
            LinearGradient(
                colors: [
                    Color.white.opacity(0.12),
                    Color.white.opacity(0.035),
                    Color(hex: 0x3F2852).opacity(0.16)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 30, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .strokeBorder(
                    LinearGradient(colors: [Color.white.opacity(0.42), Color.white.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 1.1
                )
        )
        .shadow(color: .black.opacity(0.34), radius: 30, x: 10, y: 16)
        .padding(.vertical, 20)
        .padding(.leading, 12)
        .onAppear {
            let target = session.selectedSite?.key ?? session.sites.first?.key
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                focusedSiteKey = target
            }
        }
    }
}

struct TVSearchView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var pendingRecentSite: RecentSearchSite?
    @State private var collectionTarget: TVCollectionPickerTarget?

    private var search: AggregateSearchModel { app.aggregateSearch }
    private var posterOrigin: String? { app.session?.posterOrigin }
    private var registrationFingerprint: String {
        search.sites.map { "\($0.id)|\($0.items.count)|\($0.items.last?.id ?? "")" }.joined(separator: ";")
    }

    var body: some View {
        ZStack {
            TVAmbientBackground(style: .settings)
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 18) {
                header
                searchBar
                if !search.hasSearched {
                    idleContent
                } else if search.sites.isEmpty {
                    Spacer()
                    VStack(spacing: 14) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 46, weight: .medium))
                            .foregroundStyle(Color.thAccent)
                        Text("没有可搜索的站点")
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(Color.thText)
                        Text(search.lastError ?? "请先在媒体库中添加来源，并确认站点配置里开启了搜索。")
                            .font(.system(size: 20))
                            .foregroundStyle(Color.thSecondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 900)
                    }
                    .frame(maxWidth: .infinity)
                    Spacer()
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 22) {
                            statusSection
                            filterSection
                            resultsToolbar
                            resultsContent
                        }
                        .padding(.horizontal, 42)
                        .padding(.bottom, 50)
                    }
                }
            }
            .padding(.top, 30)
        }
        .preferredColorScheme(.dark)
        .task(id: registrationFingerprint) {
            for site in search.sites where !site.items.isEmpty {
                app.tvMetadata.register(
                    items: site.items,
                    siteKey: site.siteKey,
                    siteName: site.siteName,
                    category: "搜索",
                    libraryID: site.libraryID,
                    libraryName: site.libraryName
                )
            }
        }
        .sheet(item: $collectionTarget) { target in
            TVCollectionPickerView(target: target)
                .environment(app)
        }
    }

    // MARK: Header & search

    private var header: some View {
        HStack(spacing: 14) {
            Button("返回") { dismiss() }
                .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
            Text("聚合搜索")
                .font(.system(size: 36, weight: .bold))
                .foregroundStyle(Color.thText)
            Spacer()
            Text(search.hasSearched
                 ? "\(search.sites.count) 个站点 · \(search.totalResultCount) 个结果"
                 : "\(app.libraries.count) 个媒体库 · 跨站点聚合")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Color.thSecondary)
        }
        .padding(.horizontal, 40)
    }

    private var searchBar: some View {
        HStack(spacing: 12) {
            TextField("输入片名关键词，一次搜索所有站点", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 23))
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .onSubmit { submit() }
            if !query.isEmpty {
                Button("清空") {
                    query = ""
                    pendingRecentSite = nil
                    search.clearSearch()
                }
                .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
            }
            Button(search.isSearching ? "重新搜索" : "搜索") { submit() }
                .buttonStyle(TVGlassButtonStyle(prominent: true)).focusEffectDisabled()
                .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 40)
    }

    // MARK: Idle history & recent sites

    @ViewBuilder
    private var idleContent: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 22) {
                if !search.history.isEmpty {
                    historySection
                }
                if !search.recentSites.isEmpty {
                    recentSitesSection
                }
                if search.history.isEmpty && search.recentSites.isEmpty {
                    VStack(spacing: 14) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 46, weight: .medium))
                            .foregroundStyle(Color.thTertiary)
                        Text("输入关键词开始聚合搜索")
                            .font(.system(size: 26, weight: .semibold))
                            .foregroundStyle(Color.thSecondary)
                        Text("会并发调用所有媒体库里开启搜索的站点，并显示每个站点的成功、失败与耗时。")
                            .font(.system(size: 19))
                            .foregroundStyle(Color.thTertiary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 900)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 70)
                }
            }
            .padding(.horizontal, 42)
            .padding(.bottom, 50)
        }
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("搜索历史")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(Color.thText)
                Spacer()
                Button("清空历史") { search.clearHistory() }
                    .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(search.history, id: \.self) { term in
                        Button {
                            query = term
                            pendingRecentSite = nil
                            submit()
                        } label: {
                            Label(term, systemImage: "clock.arrow.circlepath")
                                .lineLimit(1)
                                .frame(maxWidth: 360)
                        }
                        .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .padding(24)
        .tvGlassCard(radius: 26)
    }

    private var recentSitesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("最近使用的站点")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(Color.thText)
                Spacer()
                if pendingRecentSite != nil {
                    Button("取消限定") { pendingRecentSite = nil }
                        .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                }
            }
            Text("点选一个站点后，下一次搜索会默认只看该站点的结果。")
                .font(.system(size: 17))
                .foregroundStyle(Color.thSecondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(search.recentSites) { recent in
                        Button {
                            selectRecent(recent)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: pendingRecentSite?.id == recent.id ? "checkmark.circle.fill" : "folder.fill")
                                    .font(.system(size: 22, weight: .semibold))
                                    .foregroundStyle(pendingRecentSite?.id == recent.id ? Color.thAccent : Color.white)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(recent.siteName)
                                        .font(.system(size: 21, weight: .bold))
                                        .foregroundStyle(Color.white)
                                        .lineLimit(1)
                                    Text(recent.libraryName)
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(Color.thSecondary)
                                        .lineLimit(1)
                                }
                            }
                            .padding(.horizontal, 18)
                            .frame(height: 72)
                            .frame(maxWidth: 380, alignment: .leading)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .background(
                                (pendingRecentSite?.id == recent.id ? Color.thAccent.opacity(0.16) : Color.white.opacity(0.04)),
                                in: RoundedRectangle(cornerRadius: 20, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .strokeBorder(pendingRecentSite?.id == recent.id ? Color.thAccent.opacity(0.8) : Color.white.opacity(0.12), lineWidth: 0.9)
                            )
                        }
                        .buttonStyle(TVCardButtonStyle(radius: 20, scale: 1.04)).focusEffectDisabled()
                    }
                }
                .padding(.vertical, 6)
            }
        }
        .padding(24)
        .tvGlassCard(radius: 26)
    }

    // MARK: Status & filters

    private var statusSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                if search.isSearching {
                    ProgressView().tint(Color.thAccent).scaleEffect(1.1)
                } else {
                    Image(systemName: search.failedCount > 0 ? "exclamationmark.triangle.fill" : "checkmark.seal.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(search.failedCount > 0 ? Color.thAccent : Color.thGreen)
                }
                Text(search.isSearching
                     ? "正在搜索 \(search.completedCount)/\(search.sites.count) 个站点"
                     : "搜索完成 · \(search.sites.count) 个站点")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(Color.thText)
                Spacer()
                Text("成功 \(search.successCount) · 失败 \(search.failedCount)")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(Color.thSecondary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(search.sites) { site in
                        siteStatusCard(site)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func siteStatusCard(_ site: AggregateSearchSite) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                siteStatusIcon(site)
                Text(site.siteName)
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(Color.thText)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            Text(site.libraryName)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Color.thSecondary)
                .lineLimit(1)
            HStack(spacing: 8) {
                Text(siteStatusLabel(site))
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(siteStatusColor(site))
                if let time = Optional(AggregateSearchModel.elapsedText(site.elapsedMs)), !time.isEmpty {
                    Text(time)
                        .font(.system(size: 16, weight: .medium, design: .monospaced))
                        .foregroundStyle(Color.thSecondary)
                }
                Spacer(minLength: 0)
                if site.status == .succeeded {
                    Text("\(site.resultCount) 部")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.thSecondary)
                }
            }
            if site.status == .failed {
                Text(site.error?.localizedSummary ?? "搜索失败")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.thSecondary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                Button("重试") {
                    search.retrySite(site.id, app: app)
                }
                .buttonStyle(TVGlassButtonStyle(prominent: true)).focusEffectDisabled()
            }
        }
        .padding(18)
        .frame(width: 320, alignment: .leading)
        .tvGlassCard(radius: 22, tint: Color(hex: 0x1B1724), tintOpacity: 0.68)
    }

    @ViewBuilder
    private func siteStatusIcon(_ site: AggregateSearchSite) -> some View {
        switch site.status {
        case .waiting:
            Image(systemName: "circle.dotted")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.thTertiary)
        case .running:
            ProgressView().tint(Color.thAccent).scaleEffect(0.85)
        case .succeeded:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.thGreen)
        case .failed:
            Image(systemName: "xmark.octagon.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.thRed)
        }
    }

    private func siteStatusLabel(_ site: AggregateSearchSite) -> String {
        switch site.status {
        case .waiting: return "等待"
        case .running: return "搜索中"
        case .succeeded: return "成功"
        case .failed: return "失败"
        }
    }

    private func siteStatusColor(_ site: AggregateSearchSite) -> Color {
        switch site.status {
        case .waiting: return .thTertiary
        case .running: return .thAccent
        case .succeeded: return .thGreen
        case .failed: return .thRed
        }
    }

    private var filterSection: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                Button("全部 · \(search.totalResultCount)") {
                    search.selectSiteFilter(nil)
                }
                .buttonStyle(TVGlassButtonStyle(prominent: search.selectedSiteFilterID == nil)).focusEffectDisabled()
                ForEach(search.sites) { site in
                    Button("\(site.libraryEmoji) \(site.siteName) · \(site.items.count)") {
                        search.selectSiteFilter(site.id)
                    }
                    .buttonStyle(TVGlassButtonStyle(prominent: search.selectedSiteFilterID == site.id)).focusEffectDisabled()
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var resultsToolbar: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(search.mergeSameTitle
                     ? "合并后 \(search.mergedGroups.count) 组"
                     : "\(search.visibleHits.count) 个结果")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(Color.thText)
                if let filterID = search.selectedSiteFilterID,
                   let site = search.sites.first(where: { $0.id == filterID }) {
                    Text("只看 \(site.libraryName) · \(site.siteName)")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Color.thSecondary)
                }
            }
            Spacer()
            Button {
                search.mergeSameTitle.toggle()
            } label: {
                Label(search.mergeSameTitle ? "已合并同名" : "合并同名", systemImage: search.mergeSameTitle ? "checkmark.circle.fill" : "square.stack.3d.up")
            }
            .buttonStyle(TVGlassButtonStyle(prominent: search.mergeSameTitle)).focusEffectDisabled()
        }
    }

    // MARK: Results

    @ViewBuilder
    private var resultsContent: some View {
        if search.visibleHits.isEmpty && search.visibleSites.contains(where: \.isRunning) {
            TVSpinnerRow(text: "正在并发搜索…已完成 \(search.completedCount)/\(search.sites.count) 个站点")
                .frame(maxWidth: .infinity, minHeight: 260)
        } else if search.visibleHits.isEmpty {
            VStack(spacing: 14) {
                Image(systemName: "sparkle.magnifyingglass")
                    .font(.system(size: 46, weight: .medium))
                    .foregroundStyle(Color.thTertiary)
                Text(emptyResultTitle)
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(Color.thSecondary)
                    .multilineTextAlignment(.center)
                if let hint = failureHint {
                    Text(hint)
                        .font(.system(size: 19))
                        .foregroundStyle(Color.thTertiary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 900)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 280)
        } else if search.mergeSameTitle {
            mergedResults
        } else {
            perSiteResults
        }
    }

    private var emptyResultTitle: String {
        if search.selectedSiteFilterID != nil {
            return "这个站点没有找到“\(search.submittedQuery)”"
        }
        return "所有站点都没有找到“\(search.submittedQuery)”"
    }

    private var failureHint: String? {
        if search.failedSites.isEmpty {
            return "可以换个更短的关键词，或换一个站点范围再试一次。"
        }
        return "有 \(search.failedSites.count) 个站点搜索失败，可以在上方的站点状态里单独重试。"
    }

    private var perSiteResults: some View {
        LazyVStack(alignment: .leading, spacing: 30) {
            ForEach(search.visibleSitesWithResults) { site in
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text("\(site.libraryEmoji) \(site.siteName)")
                            .font(.system(size: 27, weight: .bold))
                            .foregroundStyle(Color.thText)
                            .lineLimit(1)
                        Text(site.libraryName)
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(Color.thSecondary)
                            .lineLimit(1)
                        Spacer()
                        Text("\(site.resultCount) 部")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(Color.thSecondary)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 250, maximum: 320), spacing: 28)], spacing: 30) {
                        ForEach(site.items) { item in
                            searchCard(search.hit(for: site, item: item))
                        }
                    }
                    if site.page < site.pageCount {
                        HStack(spacing: 14) {
                            Spacer()
                            if let error = site.loadMoreError {
                                Text(error.localizedSummary)
                                    .font(.system(size: 16))
                                    .foregroundStyle(Color.thRed)
                                    .lineLimit(2)
                            }
                            Button(site.isLoadingMore ? "正在加载…" : "加载 \(site.siteName) 更多") {
                                search.loadMore(siteID: site.id, app: app)
                            }
                            .buttonStyle(TVGlassButtonStyle(prominent: true)).focusEffectDisabled()
                            .disabled(site.isLoadingMore)
                            Spacer()
                        }
                    }
                }
            }
        }
    }

    private func searchCard(_ hit: AggregateSearchHit) -> some View {
        VStack(spacing: 10) {
            Button {
                open(hit)
            } label: {
                TVPosterCard(item: hit.item, siteKey: hit.siteKey)
                    .environment(\.posterOrigin, hit.posterOrigin ?? posterOrigin)
            }
            .buttonStyle(TVCardButtonStyle(radius: 24, scale: 1.055)).focusEffectDisabled()

            Button {
                collectionTarget = collectionTargetForHit(hit)
            } label: {
                Label("加入片单", systemImage: "text.badge.plus")
            }
            .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
        }
    }

    private func collectionTargetForHit(_ hit: AggregateSearchHit) -> TVCollectionPickerTarget {
        TVCollectionPickerTarget(
            libraryID: hit.libraryID,
            libraryName: hit.libraryName,
            siteKey: hit.siteKey,
            siteName: hit.siteName,
            item: hit.item,
            posterURL: app.tvMetadata.posterURL(for: hit.item, siteKey: hit.siteKey),
            posterOrigin: hit.posterOrigin ?? posterOrigin
        )
    }

    private var mergedResults: some View {
        LazyVStack(alignment: .leading, spacing: 20) {
            ForEach(search.mergedGroups) { group in
                mergedGroupCard(group)
            }
        }
    }

    private func mergedGroupCard(_ group: AggregateSearchGroup) -> some View {
        let primary = group.primary
        return HStack(alignment: .top, spacing: 20) {
            if let primary {
                PosterImage(rawURL: app.tvMetadata.posterURL(for: primary.item, siteKey: primary.siteKey))
                    .frame(width: 176, height: 250)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8))
                    .environment(\.posterOrigin, primary.posterOrigin ?? posterOrigin)
            }
            VStack(alignment: .leading, spacing: 10) {
                Text(group.title)
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(Color.thText)
                    .lineLimit(2)
                if let primary {
                    let meta = mergedMeta(primary)
                    if !meta.isEmpty {
                        Text(meta)
                            .font(.system(size: 19, weight: .medium))
                            .foregroundStyle(Color.thSecondary)
                            .lineLimit(2)
                    }
                }
                Text("\(group.hits.count) 个来源 · \(group.sourceCount) 个站点")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color.thAccent)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(group.hits) { hit in
                            HStack(spacing: 8) {
                                Button {
                                    open(hit)
                                } label: {
                                    HStack(spacing: 12) {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text("\(hit.libraryEmoji) \(hit.siteName)")
                                                .font(.system(size: 21, weight: .bold))
                                                .foregroundStyle(Color.white)
                                                .lineLimit(1)
                                            Text([hit.libraryName, hit.item.remarks].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                                                .font(.system(size: 15, weight: .medium))
                                                .foregroundStyle(Color.thSecondary)
                                                .lineLimit(1)
                                        }
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 17, weight: .semibold))
                                            .foregroundStyle(Color.white.opacity(0.55))
                                    }
                                    .padding(.horizontal, 18)
                                    .frame(height: 72)
                                    .frame(width: 360, alignment: .leading)
                                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                    .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8))
                                }
                                .buttonStyle(TVCardButtonStyle(radius: 18, scale: 1.03)).focusEffectDisabled()

                                Button {
                                    collectionTarget = collectionTargetForHit(hit)
                                } label: {
                                    Image(systemName: "text.badge.plus")
                                        .font(.system(size: 22, weight: .bold))
                                        .foregroundStyle(Color.white)
                                        .frame(width: 72, height: 72)
                                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                        .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8))
                                }
                                .buttonStyle(TVCardButtonStyle(radius: 18, scale: 1.03)).focusEffectDisabled()
                                .accessibilityLabel("把 \(hit.siteName) 的来源加入片单")
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .tvGlassCard(radius: 24, tint: Color(hex: 0x1A1824), tintOpacity: 0.66)
    }

    private func mergedMeta(_ hit: AggregateSearchHit) -> String {
        let year = app.tvMetadata.displayYear(for: hit.item, siteKey: hit.siteKey) ?? hit.item.year
        let rating = app.tvMetadata.displayRating(for: hit.item, siteKey: hit.siteKey)
        var parts: [String] = []
        if let remarks = hit.item.remarks?.trimmingCharacters(in: .whitespacesAndNewlines), !remarks.isEmpty {
            parts.append(remarks)
        }
        if let year, !year.isEmpty { parts.append(year) }
        if let rating, rating > 0 { parts.append(String(format: "TMDB %.1f", rating)) }
        return parts.prefix(3).joined(separator: " · ")
    }

    // MARK: Actions

    private func selectRecent(_ recent: RecentSearchSite) {
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            pendingRecentSite = pendingRecentSite?.id == recent.id ? nil : recent
        } else {
            pendingRecentSite = recent
            submit()
        }
    }

    private func submit() {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return }
        let focus = pendingRecentSite
        pendingRecentSite = nil
        search.submit(keyword, app: app, focusing: focus)
    }

    private func open(_ hit: AggregateSearchHit) {
        search.recordRecentSite(hit)
        Task { await app.openAggregateSearchHit(hit) }
    }
}


struct TVHomeActionPanel: View {
    let close: () -> Void
    let onSite: () -> Void
    let onSearch: () -> Void
    let onWall: () -> Void
    let onLibrary: () -> Void
    let onPairing: () -> Void
    let onRefresh: () -> Void
    let onSettings: () -> Void

    private enum Action: Hashable { case site, search, wall, library, pairing, refresh, settings }
    @FocusState private var focused: Action?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("功能")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(Color.white)
                Spacer()
                Button("关闭", action: close)
                    .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                tile("切换站点", icon: "square.stack.3d.up.fill", action: .site, perform: onSite)
                tile("搜索", icon: "magnifyingglass", action: .search, perform: onSearch)
                tile("海报墙", icon: "rectangle.grid.3x2.fill", action: .wall, perform: onWall)
                tile("我的追剧", icon: "bookmark.fill", action: .library, perform: onLibrary)
                tile("手机配置", icon: "qrcode", action: .pairing, perform: onPairing)
                tile("刷新", icon: "arrow.clockwise", action: .refresh, perform: onRefresh)
                tile("设置", icon: "gearshape.fill", action: .settings, perform: onSettings)
            }
        }
        .padding(24)
        .frame(width: 500)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .background(
            LinearGradient(
                colors: [
                    Color.white.opacity(0.12),
                    Color.white.opacity(0.035),
                    Color(hex: 0x3A2650).opacity(0.16)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 28, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.42), Color.white.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.1)
        )
        .shadow(color: .black.opacity(0.34), radius: 30, x: 0, y: 16)
        .defaultFocus($focused, .site)
        .onAppear {
            DispatchQueue.main.async {
                focused = .site
            }
        }
    }

    private func tile(_ title: String, icon: String, action: Action, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 28)
                Text(title)
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .frame(height: 64)
            .frame(maxWidth: .infinity)
            .tvGlassCard(radius: 18, tint: Color(hex: 0x2A2038), tintOpacity: 0.4)
        }
        .buttonStyle(TVCardButtonStyle(radius: 18, scale: 1.04)).focusEffectDisabled()
        .focused($focused, equals: action)
    }
}
