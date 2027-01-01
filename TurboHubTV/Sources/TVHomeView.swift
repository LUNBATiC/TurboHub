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
    @FocusState private var menuButtonFocused: Bool
    @State private var tvHeroIndex = 0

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
                            app.tvMetadata.register(items: fresh, siteKey: siteKey, siteName: siteName, category: category)
                        }
                        if let homeItems = session.home?.items, !homeItems.isEmpty {
                            app.tvMetadata.register(items: homeItems, siteKey: siteKey, siteName: siteName, category: "推荐")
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
                VStack(spacing: 22) {
                    ProgressView()
                        .tint(Color.thAccent)
                        .scaleEffect(1.8)
                    Text(app.activeLibrary.map { "正在连接 \($0.emoji) \($0.displayName)…" } ?? "正在准备媒体库…")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(Color.thText)
                    Text("猫源脚本首次启动可能需要几秒")
                        .font(.system(size: 19))
                        .foregroundStyle(Color.thSecondary)
                }
            }
        }
        .preferredColorScheme(.dark)
        .task {
            if let session = app.session, !session.hasLoadedSite, !session.isLoading, session.loadError == nil {
                await session.loadSelectedSite()
            }
        }
        .ignoresSafeArea(.container, edges: .horizontal)
        .disabled(showSitePicker || showActionPanel)
        .overlay(alignment: .topTrailing) {
            if showActionPanel {
                ZStack(alignment: .topTrailing) {
                    Color.black.opacity(0.40).ignoresSafeArea()
                    TVHomeActionPanel(
                        close: { showActionPanel = false },
                        onSite: { showActionPanel = false; showSitePicker = true },
                        onSearch: { showActionPanel = false; app.path.append(.search) },
                        onWall: { showActionPanel = false; app.path.append(.posterWall) },
                        onLibrary: { showActionPanel = false; app.path.append(.history) },
                        onPairing: { showActionPanel = false; showPairing = true },
                        onRefresh: { showActionPanel = false; Task { await app.refreshActiveLibrary() } },
                        onSettings: { showActionPanel = false; app.path.append(.settings) }
                    )
                    .padding(.trailing, 16)
                    .padding(.top, 14)
                    .transition(.scale(scale: 0.94, anchor: .topTrailing).combined(with: .opacity))
                }
                .onExitCommand { showActionPanel = false }
            }
        }
        .overlay(alignment: .topLeading) {
            if showSitePicker, let session = app.session {
                ZStack(alignment: .topLeading) {
                    Color.black.opacity(0.36).ignoresSafeArea()
                    TVSitePickerSheet(session: session, isOpen: $showSitePicker)
                        .padding(.leading, 12).padding(.vertical, 8)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
                .onExitCommand { showSitePicker = false }
            }
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: showSitePicker)
        .animation(.spring(response: 0.30, dampingFraction: 0.82), value: showActionPanel)
        .onChange(of: app.session?.selectedCategoryID) { _, _ in tvHeroIndex = 0 }
        .onChange(of: app.session?.items.first?.id) { _, _ in tvHeroIndex = 0 }
        .onChange(of: menuButtonFocused) { _, focused in
            if focused, !showSitePicker, !showActionPanel {
                showActionPanel = true
            }
        }
        .sheet(isPresented: $showPairing) {
            TVPairingSheet()
                .environment(companion)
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
                            .buttonStyle(TVGlassButtonStyle(prominent: true))
                        Button("刷新") { Task { await app.refreshActiveLibrary() } }
                            .buttonStyle(TVGlassButtonStyle())
                    }
                }
                Spacer()
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 20) {
                        if let hero = tvHeroItem(session) {
                            tvHero(session: session, item: hero)
                                .padding(.horizontal, -40)
                                .padding(.top, -8)
                        }
                        VStack(alignment: .leading, spacing: 20) {
                            if let categories = session.home?.categories, !categories.isEmpty {
                                categoryBar(session: session, categories: categories)
                            }
                            tvHorizontalSections(session: session)
                            posterGrid(session: session)
                        }
                        .padding(.horizontal, 40)
                    }
                    .padding(.bottom, 56)
                }
            }
        }
    }

    private func header(session: ActiveSession) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 10) {
                    Text(session.library.emoji)
                        .font(.system(size: 34))
                    Text(session.library.displayName)
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(Color.thText)
                        .lineLimit(1)
                }
                Text("\(session.selectedSiteName) · \(session.library.kindLabel)")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(Color.thSecondary)
            }
            Spacer(minLength: 20)
            Button {
                showActionPanel.toggle()
            } label: {
                Image(systemName: "square.grid.2x2.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 58, height: 58)
                    .background(.ultraThinMaterial, in: Circle())
                    .background(Color(hex: 0x231B2E).opacity(0.55), in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(menuButtonFocused ? 0.9 : 0), lineWidth: menuButtonFocused ? 2 : 0))
                    .shadow(color: menuButtonFocused ? Color.white.opacity(0.28) : .clear, radius: menuButtonFocused ? 20 : 0, y: 8)
                    .scaleEffect(menuButtonFocused ? 1.08 : 1)
                    .animation(.interactiveSpring(response: 0.26, dampingFraction: 0.82), value: menuButtonFocused)
            }
            .buttonStyle(.plain)
            .focused($menuButtonFocused)
            .accessibilityLabel("功能菜单")
        }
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
                            .frame(width: geometry.size.width, height: geometry.size.height)
                            .clipped()
                            .blur(radius: 22)
                            .scaleEffect(1.12)
                            .opacity(0.88)
                    } else {
                        LinearGradient(colors: [Color(hex: 0x3A2650), Color(hex: 0x1A1424)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    }
                }
            }
            LinearGradient(
                colors: [Color.black.opacity(0.12), Color(hex: 0x0D0B12).opacity(0.55), Color(hex: 0x0D0B12).opacity(0.95)],
                startPoint: .top,
                endPoint: .bottom
            )

            HStack(alignment: .bottom, spacing: 36) {
                PosterImage(rawURL: poster)
                    .frame(width: 240, height: 340)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8))
                    .shadow(color: .black.opacity(0.55), radius: 24, x: 0, y: 14)

                VStack(alignment: .leading, spacing: 14) {
                    Text(title)
                        .font(.system(size: 52, weight: .heavy))
                        .foregroundStyle(Color.white)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .shadow(color: .black.opacity(0.45), radius: 10, x: 0, y: 4)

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
                            .font(.system(size: 21))
                            .foregroundStyle(Color.thText.opacity(0.86))
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: 980, alignment: .leading)
                    }
                    HStack(spacing: 14) {
                        Button {
                            app.path.append(.detail(MediaRoute(siteKey: siteKey, item: item)))
                        } label: {
                            Label("查看详情", systemImage: "info.circle.fill")
                        }
                        .buttonStyle(TVGlassButtonStyle(prominent: true))

                        if candidates.count > 1 {
                            Button {
                                withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                                    tvHeroIndex = (tvHeroIndex + 1) % candidates.count
                                }
                            } label: {
                                Label("换一部", systemImage: "arrow.triangle.2.circlepath")
                            }
                            .buttonStyle(TVGlassButtonStyle())
                        }
                    }
                    .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 40)
            .padding(.bottom, 28)
        }
        .frame(height: 610)
        .clipped()
    }

    @ViewBuilder
    private func tvHorizontalSections(session: ActiveSession) -> some View {
        let siteKey = session.selectedSite?.key ?? ""
        let hot = (session.home?.items.isEmpty == false ? session.home?.items : session.items) ?? []
        if !hot.isEmpty {
            tvPosterRow(title: "热门推荐", items: Array(hot.prefix(14)), siteKey: siteKey)
        }
        if !session.items.isEmpty {
            tvPosterRow(title: "最新更新", items: Array(session.items.prefix(14)), siteKey: siteKey)
        }
        let recent = app.uniqueRecentHistory
        if !recent.isEmpty {
            tvHistoryRow(entries: Array(recent.prefix(14)))
        }
    }

    private func tvPosterRow(title: String, items: [MediaItem], siteKey: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(Color.white)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 20) {
                    ForEach(items) { item in
                        Button {
                            app.path.append(.detail(MediaRoute(siteKey: siteKey, item: item)))
                        } label: {
                            TVPosterCard(item: item, siteKey: siteKey)
                                .frame(width: 196)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 8)
            }
        }
    }

    private func tvHistoryRow(entries: [PlaybackHistoryEntry]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("正在追剧")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(Color.white)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 20) {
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
                            .frame(width: 196)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 8)
            }
        }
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
                            .padding(.horizontal, 20)
                            .padding(.vertical, 10)
                            .background(
                                Color.white.opacity(selected ? 0.11 : 0.05),
                                in: Capsule(style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                    .tvFocusLift(radius: 24, scale: 1.06)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func posterGrid(session: ActiveSession) -> some View {
        let siteKey = session.selectedSite?.key ?? ""
        let columns = [GridItem(.adaptive(minimum: 220, maximum: 280), spacing: 26, alignment: .top)]
        return VStack(alignment: .leading, spacing: 18) {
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
            LazyVGrid(columns: columns, spacing: 28) {
                ForEach(session.items) { item in
                    Button {
                        app.path.append(.detail(MediaRoute(siteKey: siteKey, item: item)))
                    } label: {
                        TVPosterCard(item: item, siteKey: siteKey)
                    }
                    .buttonStyle(.plain)
                }
            }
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
                    .buttonStyle(TVGlassButtonStyle(prominent: true))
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
                    .buttonStyle(TVGlassButtonStyle())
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
                            .glassCard(radius: 18, tint: Color(hex: 0x372342), tintOpacity: 0.68)
                            .tvFocusLift(radius: 18, scale: 1.025)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 8)
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 28)
        .frame(width: 560)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .background(
            LinearGradient(colors: [Color(hex: 0x3F2852).opacity(0.90), Color(hex: 0x241D36).opacity(0.90), Color(hex: 0x202A3C).opacity(0.88)], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 30, style: .continuous)
        )
        .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
        .shadow(color: .black.opacity(0.54), radius: 34, x: 12, y: 18)
        .padding(.vertical, 20)
        .padding(.leading, 12)
    }
}

struct TVSearchView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var session: ActiveSession? { app.session }

    var body: some View {
        ZStack {
            AmbientBackground(style: .settings)
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    Button("返回") { dismiss() }
                        .buttonStyle(TVGlassButtonStyle())
                    Text("搜索")
                        .font(.system(size: 36, weight: .bold))
                        .foregroundStyle(Color.thText)
                    Spacer()
                    if let session {
                        Text("当前站点：\(session.selectedSiteName)")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(Color.thSecondary)
                    }
                }
                .padding(.horizontal, 40)

                HStack(spacing: 12) {
                    TextField("输入片名关键词", text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 23))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .onSubmit { submit() }
                    Button("搜索") { submit() }
                        .buttonStyle(TVGlassButtonStyle(prominent: true))
                        .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.horizontal, 40)

                if let session {
                    if session.searchLoading {
                        Spacer()
                        TVSpinnerRow(text: "正在搜索 \(session.selectedSiteName)…")
                        Spacer()
                    } else if let failure = session.searchError {
                        Spacer()
                        TVFailureCard(failure: failure, retry: { submit() })
                            .padding(.horizontal, 90)
                        Spacer()
                    } else if session.searchItems.isEmpty {
                        Spacer()
                        VStack(spacing: 12) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 46, weight: .medium))
                                .foregroundStyle(Color.thTertiary)
                            Text(session.hasSearched ? "没有找到相关条目" : "输入关键词搜索当前站点")
                                .font(.system(size: 24, weight: .semibold))
                                .foregroundStyle(Color.thSecondary)
                        }
                        Spacer()
                    } else {
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(alignment: .leading, spacing: 16) {
                                Text("找到 \(session.searchItems.count) 个条目")
                                    .font(.system(size: 18, weight: .medium))
                                    .foregroundStyle(Color.thSecondary)
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 210, maximum: 280), spacing: 24)], spacing: 28) {
                                    ForEach(session.searchItems) { item in
                                        Button {
                                            app.path.append(.detail(MediaRoute(siteKey: session.selectedSite?.key ?? "", item: item)))
                                        } label: {
                                            TVPosterCard(item: item, siteKey: session.selectedSite?.key ?? "")
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                if session.searchPage < session.searchPageCount {
                                    HStack {
                                        Spacer()
                                        Button(session.searchLoadingMore ? "正在加载…" : "加载更多") {
                                            Task { await session.loadMoreSearch() }
                                        }
                                        .buttonStyle(TVGlassButtonStyle(prominent: true))
                                        .disabled(session.searchLoadingMore)
                                        Spacer()
                                    }
                                }
                            }
                            .padding(.horizontal, 42)
                            .padding(.bottom, 50)
                        }
                        .environment(\.posterOrigin, session.posterOrigin)
                        .task(id: "\(session.selectedSiteID ?? "")|\(session.searchItems.count)|\(session.searchItems.last?.id ?? "")") {
                            app.tvMetadata.register(items: session.searchItems, siteKey: session.selectedSite?.key ?? "", siteName: session.selectedSiteName, category: "搜索")
                        }
                    }
                } else {
                    Spacer()
                    Text("当前没有连接的媒体库")
                        .font(.system(size: 24))
                        .foregroundStyle(Color.thSecondary)
                    Spacer()
                }
            }
            .padding(.top, 30)
        }
        .preferredColorScheme(.dark)
    }

    private func submit() {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return }
        Task { await session?.submitSearch(keyword) }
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
                    .buttonStyle(TVGlassButtonStyle())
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
        .frame(width: 470)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .background(
            LinearGradient(
                colors: [Color(hex: 0x3A2650).opacity(0.88), Color(hex: 0x1C1628).opacity(0.90)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 28, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.34), Color.white.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.2)
        )
        .shadow(color: .black.opacity(0.48), radius: 30, x: 0, y: 16)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { focused = .site }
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
            .padding(.horizontal, 14)
            .frame(height: 62)
            .frame(maxWidth: .infinity)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .background(Color(hex: 0x2A2038).opacity(0.52), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .tvFocusLift(radius: 18, scale: 1.04)
        .focused($focused, equals: action)
    }
}
