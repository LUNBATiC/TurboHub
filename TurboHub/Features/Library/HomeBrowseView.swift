import SwiftUI

struct HomeBrowseView: View {
    @Environment(AppModel.self) private var app
    @State private var showSourcePicker = false
    @State private var showAddLibrary = false

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            AmbientBackground(style: .home)
                .ignoresSafeArea()

            Group {
                if let session = app.session, app.activationError == nil {
                    BrowseContentView(session: session, showSourcePicker: $showSourcePicker)
                        .environment(\.posterOrigin, session.posterOrigin)
                } else if let error = app.activationError {
                    ActivationErrorView(error: error, library: app.activeLibrary)
                } else {
                    ActivationLoadingView(library: app.activeLibrary)
                }
            }

            if app.session != nil, !showSourcePicker, app.activationError == nil {
                FloatingQuickBar(
                    onSources: { withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) { showSourcePicker = true } },
                    onSearch: { app.path.append(.search) },
                    onLibrary: { app.path.append(.history) },
                    onWall: { app.path.append(.posterWall) },
                    onSettings: { app.path.append(.settings) }
                )
                .padding(.leading, 18)
                .padding(.bottom, 14)
            }

            if showSourcePicker, let session = app.session, app.activationError == nil {
                SourcePickerOverlay(
                    session: session,
                    isPresented: $showSourcePicker,
                    onSelect: { site in
                        Task { await app.chooseSite(site) }
                    },
                    onSettings: {
                        withAnimation(.easeOut(duration: 0.18)) { showSourcePicker = false }
                        app.path.append(.settings)
                    },
                    onSearch: {
                        withAnimation(.easeOut(duration: 0.18)) { showSourcePicker = false }
                        app.path.append(.search)
                    },
                    onAddLibrary: {
                        withAnimation(.easeOut(duration: 0.18)) { showSourcePicker = false }
                        showAddLibrary = true
                    },
                    onRefresh: {
                        withAnimation(.easeOut(duration: 0.18)) { showSourcePicker = false }
                        Task { await app.refreshActiveLibrary() }
                    }
                )
                .zIndex(10)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.dark)
        .fullScreenCover(isPresented: $showAddLibrary) {
            ConnectLibraryView(context: .sheet)
                .environment(app)
        }
        .task { await app.bootstrap() }
    }
}

// MARK: - Activation states

private struct ActivationLoadingView: View {
    let library: MediaLibrary?

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            if let library {
                ZStack {
                    Circle()
                        .fill(.ultraThinMaterial)
                    Circle().strokeBorder(Color.thAccent.opacity(0.45), lineWidth: 1)
                    Text(library.emoji)
                        .font(.system(size: 38))
                }
                .frame(width: 92, height: 92)
                .shadow(color: Color.thAccent.opacity(0.22), radius: 24, x: 0, y: 10)
                Text(library.displayName)
                    .font(.system(size: 23, weight: .bold))
                    .foregroundStyle(Color.thText)
                SpinnerLabel(text: library.kind == .catPaw ? "正在启动本机运行时并读取 /config…" : "正在连接 Open 服务…")
                Text(library.kind == .catPaw ? "猫源脚本首次启动通常需要几秒；只有你已确认信任的脚本才会运行。" : "正在读取站点列表。")
                    .font(.thCaption(12.5))
                    .foregroundStyle(Color.thTertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 34)
            } else {
                SpinnerLabel(text: "正在准备媒体库…")
            }
            Spacer()
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ActivationErrorView: View {
    let error: SourceFailure
    let library: MediaLibrary?
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Spacer()
                    GlassCircleButton(systemName: "slider.horizontal.3", size: 42) {
                        app.path.append(.settings)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("连接没有完成")
                        .font(.thDisplay(34))
                        .foregroundStyle(Color.thText)
                    if let library {
                        Text("\(library.emoji) \(library.displayName) · \(library.hostLabel)")
                            .font(.thBody(14))
                            .foregroundStyle(Color.thSecondary)
                    }
                }
                ErrorNoticeCard(
                    title: error.title,
                    message: error.message,
                    detail: error.detail,
                    primaryTitle: "重试",
                    primaryAction: {
                        if let id = app.activeLibraryID {
                            Task { await app.activateLibrary(id: id) }
                        }
                    },
                    secondaryTitle: "管理媒体库",
                    secondaryAction: { app.path.append(.libraries) }
                )
                if library?.kind == .catPaw {
                    HStack(spacing: 10) {
                        Image(systemName: "info.circle")
                            .foregroundStyle(Color.thAccent)
                        Text("猫源脚本运行在本机 Node 运行时中。若反复启动失败，可以在“媒体库”里重新校验脚本，或查看诊断日志。")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Color.thSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14)
                    .glassCard(radius: 18, tintOpacity: 0.6)
                }
                GlassActionButton(title: "查看诊断日志", systemImage: "doc.text.magnifyingglass") {
                    app.path.append(.diagnostics)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .padding(.bottom, 36)
        }
    }
}

// MARK: - Quick bar

private struct FloatingQuickBar: View {
    let onSources: () -> Void
    let onSearch: () -> Void
    let onLibrary: () -> Void
    let onWall: () -> Void
    let onSettings: () -> Void

    var body: some View {
        HStack(spacing: 9) {
            GlassCircleButton(systemName: "folder.fill", size: 44, action: onSources)
                .accessibilityLabel("切换来源")
            GlassCircleButton(systemName: "magnifyingglass", size: 44, action: onSearch)
                .accessibilityLabel("搜索")
            GlassCircleButton(systemName: "bookmark.fill", size: 44, action: onLibrary)
                .accessibilityLabel("我的收藏与追剧")
            GlassCircleButton(systemName: "rectangle.grid.3x2.fill", size: 44, action: onWall)
                .accessibilityLabel("海报墙")
            GlassCircleButton(systemName: "gearshape.fill", size: 44, action: onSettings)
                .accessibilityLabel("设置")
        }
    }
}

// MARK: - Source picker (floating panel like Momo)

struct SourcePickerOverlay: View {
    let session: ActiveSession
    @Binding var isPresented: Bool
    let onSelect: (OpenSite) -> Void
    let onSettings: () -> Void
    let onSearch: () -> Void
    let onAddLibrary: () -> Void
    let onRefresh: () -> Void

    @State private var query = ""

    private var filteredSites: [OpenSite] {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return session.sites }
        return session.sites.filter {
            $0.name.localizedCaseInsensitiveContains(keyword) || $0.key.localizedCaseInsensitiveContains(keyword)
        }
    }

    private var showsSearch: Bool { session.sites.count > 10 }

    var body: some View {
        GeometryReader { geometry in
            let panelWidth = min(330, geometry.size.width * 0.80)
            let panelHeight = min(
                max(CGFloat(filteredSites.count) * 52 + (showsSearch ? 132 : 86) + 24, 210),
                geometry.size.height * 0.62
            )

            ZStack(alignment: .bottomLeading) {
                Color.black.opacity(0.40)
                    .ignoresSafeArea()
                    .onTapGesture {
                        withAnimation(.easeOut(duration: 0.2)) { isPresented = false }
                    }

                VStack(alignment: .leading, spacing: 0) {
                    panel(width: panelWidth, height: panelHeight)
                    Spacer(minLength: 0)
                    overlayQuickBar
                        .padding(.leading, 4)
                        .padding(.bottom, 10)
                }
                .padding(.leading, 14)
                .padding(.top, 68)
            }
        }
        .transition(.opacity.combined(with: .move(edge: .leading)))
    }

    private func panel(width: CGFloat, height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
                Text("来源")
                    .font(.system(size: 25, weight: .bold))
                    .foregroundStyle(.white)
                Text("自建源")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.56))
                Spacer()
            }
            .padding(.horizontal, 22)
            .padding(.top, 20)
            .padding(.bottom, 12)

            if showsSearch {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.5))
                    TextField("搜索站点", text: $query)
                        .font(.system(size: 14))
                        .foregroundStyle(.white)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.45))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 11)
                .frame(height: 36)
                .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 0.7))
                .padding(.horizontal, 18)
                .padding(.bottom, 8)
            }

            ScrollView(showsIndicators: false) {
                VStack(spacing: 3) {
                    if filteredSites.isEmpty {
                        Text("没有匹配的站点")
                            .font(.system(size: 14))
                            .foregroundStyle(.white.opacity(0.55))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 22)
                    }
                    ForEach(filteredSites) { site in
                        siteRow(site)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.bottom, 12)
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .background(Color(hex: 0x1B151D).opacity(0.58), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8))
        .shadow(color: .black.opacity(0.42), radius: 28, x: 0, y: 16)
    }

    private func siteRow(_ site: OpenSite) -> some View {
        let selected = site.id == session.selectedSiteID
        return Button {
            guard !selected else {
                withAnimation(.easeOut(duration: 0.18)) { isPresented = false }
                return
            }
            onSelect(site)
            withAnimation(.easeOut(duration: 0.18)) { isPresented = false }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: selected ? "checkmark.circle.fill" : (site.isConfigCenter ? "gearshape" : "folder"))
                    .font(.system(size: selected ? 19 : 17, weight: .semibold))
                    .foregroundStyle(selected ? Color(hex: 0xFFB24A) : Color.white.opacity(0.86))
                    .frame(width: 25)
                Text(site.name)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if site.isIndex && !site.isConfigCenter {
                    Text("索引")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.5))
                }
                if !site.searchable && !site.isConfigCenter {
                    Text("不可搜索")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.38))
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .frame(height: 49)
            .background(selected ? Color.white.opacity(0.10) : Color.clear, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .strokeBorder(selected ? Color(hex: 0xFFB24A) : Color.clear, lineWidth: 1.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var overlayQuickBar: some View {
        HStack(spacing: 11) {
            GlassCircleButton(systemName: "gearshape.fill", size: 46, action: onSettings)
                .accessibilityLabel("设置")
            GlassCircleButton(systemName: "folder.badge.plus", size: 46, action: onAddLibrary)
                .accessibilityLabel("添加媒体库")
            GlassCircleButton(systemName: "magnifyingglass", size: 46, action: onSearch)
                .accessibilityLabel("搜索")
            GlassCircleButton(systemName: "arrow.clockwise", size: 46, action: onRefresh)
                .accessibilityLabel("重新载入")
        }
    }
}

// MARK: - Browse content

private struct BrowseContentView: View {
    let session: ActiveSession
    @Binding var showSourcePicker: Bool
    @Environment(AppModel.self) private var app
    @State private var heroIndex = 0
    @State private var registeredSiteKey = ""
    @State private var registeredCategoryID = ""
    @State private var registeredFirstItemID = ""
    @State private var registeredItemCount = 0

    private let twoColumns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
    private let threeColumns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    private var heroCandidates: [MediaItem] {
        Array(session.items.filter { !$0.isConfigCenterEntry }.prefix(8))
    }

    private var heroItem: MediaItem? {
        let candidates = heroCandidates
        guard !candidates.isEmpty else { return nil }
        return candidates[min(heroIndex, candidates.count - 1) % candidates.count]
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                if let hero = heroItem {
                    immersiveHero(hero)
                    categoryPills
                    horizontalSections
                } else {
                    topCards
                }
                sectionHeader
                if !session.filterGroups.isEmpty {
                    filterBar
                }
                contentArea
                footerArea
            }
            .padding(.bottom, 104)
        }
        .refreshable {
            await session.refreshCurrent()
        }
        .onChange(of: session.selectedCategoryID) { _, _ in heroIndex = 0 }
        .onChange(of: session.items.first?.id) { _, _ in heroIndex = 0 }
        .task(id: "\(session.selectedSiteID ?? "")|\(session.selectedCategoryID ?? "home")|\(session.items.count)|\(session.items.first?.id ?? "")|\(session.items.last?.id ?? "")") {
            registerVisibleItems()
        }
    }

    private func registerVisibleItems() {
        let siteKey = session.selectedSite?.key ?? ""
        guard !siteKey.isEmpty else { return }
        let categoryID = session.selectedCategoryID ?? "home"
        let firstID = session.items.first?.id ?? ""
        if registeredSiteKey != siteKey || registeredCategoryID != categoryID || registeredFirstItemID != firstID || session.items.count < registeredItemCount {
            registeredSiteKey = siteKey
            registeredCategoryID = categoryID
            registeredFirstItemID = firstID
            registeredItemCount = 0
        }
        let siteName = session.selectedSiteName
        let category = session.sectionTitle
        let libraryID = session.libraryID
        let libraryName = session.library.displayName
        if session.items.count > registeredItemCount {
            let fresh = Array(session.items[registeredItemCount...])
            registeredItemCount = session.items.count
            app.tvMetadata.register(items: fresh, siteKey: siteKey, siteName: siteName, category: category, libraryID: libraryID, libraryName: libraryName)
        }
        if let homeItems = session.home?.items, !homeItems.isEmpty {
            app.tvMetadata.register(items: homeItems, siteKey: siteKey, siteName: siteName, category: "推荐", libraryID: libraryID, libraryName: libraryName)
        }
    }

    // MARK: Immersive hero

    private func immersiveHero(_ item: MediaItem) -> some View {
        let siteKey = session.selectedSite?.key ?? ""
        let candidates = heroCandidates
        let gradient = Self.categoryGradients[(heroIndex % Self.categoryGradients.count + Self.categoryGradients.count) % Self.categoryGradients.count]
        let poster = app.tvMetadata.posterURL(for: item, siteKey: siteKey)
        let backdrop = app.tvMetadata.backdropURL(for: item, siteKey: siteKey) ?? poster
        let title = app.tvMetadata.displayTitle(for: item, siteKey: siteKey)
        let rating = app.tvMetadata.displayRating(for: item, siteKey: siteKey)
        let year = app.tvMetadata.displayYear(for: item, siteKey: siteKey) ?? item.year
        let overview = app.tvMetadata.displayOverview(for: item, siteKey: siteKey)
        return ZStack(alignment: .bottomLeading) {
            GeometryReader { geometry in
                Group {
                    if let backdrop, ImageURL.resolve(backdrop, origin: session.posterOrigin) != nil {
                        PosterImage(rawURL: backdrop)
                            .frame(width: geometry.size.width, height: geometry.size.height)
                            .clipped()
                            .blur(radius: 24)
                            .scaleEffect(1.12)
                            .opacity(0.82)
                    } else {
                        LinearGradient(colors: gradient, startPoint: .topLeading, endPoint: .bottomTrailing)
                    }
                }
            }
            LinearGradient(
                colors: [Color.black.opacity(0.16), Color(hex: 0x0D0B12).opacity(0.62), Color(hex: 0x0D0B12).opacity(0.94)],
                startPoint: .top,
                endPoint: .bottom
            )
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .bottom, spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color.white.opacity(0.08))
                        PosterImage(rawURL: poster)
                    }
                    .frame(width: 126, height: 184)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.16), lineWidth: 0.8))
                    .shadow(color: .black.opacity(0.45), radius: 16, x: 0, y: 8)

                    VStack(alignment: .leading, spacing: 7) {
                        Text(title)
                            .font(.system(size: 24, weight: .heavy))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                        HStack(spacing: 6) {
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
                                .font(.system(size: 12.5))
                                .foregroundStyle(.white.opacity(0.82))
                                .lineLimit(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack(spacing: 10) {
                    Button {
                        app.path.append(.detail(MediaRoute(siteKey: siteKey, item: item)))
                    } label: {
                        Text("查看详情")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Color(hex: 0x1D1408))
                            .padding(.horizontal, 18)
                            .frame(height: 40)
                            .background(Color.thAccent, in: Capsule(style: .continuous))
                    }
                    .buttonStyle(.plain)

                    if candidates.count > 1 {
                        Button {
                            withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                                heroIndex = (heroIndex + 1) % candidates.count
                            }
                        } label: {
                            Label("换一部", systemImage: "arrow.triangle.2.circlepath")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .frame(height: 40)
                                .background(.ultraThinMaterial, in: Capsule(style: .continuous))
                                .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.2), lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 16)
        }
        .frame(height: 320)
        .clipped()
    }

    private var categoryPills: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if let home = session.home, !home.items.isEmpty {
                    categoryPill(
                        title: "推荐",
                        selected: session.selectedCategoryID == nil && session.hasLoadedSite && !session.isLoading
                    ) {
                        Task { await session.showHomeFeatured() }
                    }
                }
                ForEach(session.home?.categories ?? []) { category in
                    categoryPill(title: category.name, selected: session.selectedCategoryID == category.id) {
                        guard session.selectedCategoryID != category.id else { return }
                        Task { await session.selectCategory(category) }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
        }
    }

    private func categoryPill(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(selected ? Color(hex: 0x1D1408) : Color.white.opacity(0.88))
                .padding(.horizontal, 14)
                .frame(height: 36)
                .background(
                    Capsule(style: .continuous)
                        .fill(selected ? Color.thAccent : Color.white.opacity(0.08))
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(selected ? Color.clear : Color.white.opacity(0.12), lineWidth: 0.7)
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: Horizontal rows

    @ViewBuilder
    private var horizontalSections: some View {
        ForEach(app.homeLayout) { preference in
            if preference.visible {
                homeSection(preference.section)
            }
        }
    }

    @ViewBuilder
    private func homeSection(_ section: HomeSectionKind) -> some View {
        let siteKey = session.selectedSite?.key ?? ""
        switch section {
        case .hot:
            let hot = (session.home?.items.isEmpty == false ? session.home?.items : session.items) ?? []
            if !hot.isEmpty {
                posterRow(title: section.title, items: Array(hot.prefix(12)), siteKey: siteKey)
            }
        case .latest:
            if !session.items.isEmpty {
                posterRow(title: section.title, items: Array(session.items.prefix(12)), siteKey: siteKey)
            }
        case .watching:
            let recent = app.uniqueRecentHistory
            if !recent.isEmpty {
                historyRow(entries: Array(recent.prefix(12)))
            }
        }
    }

    private func posterRow(title: String, items: [MediaItem], siteKey: String) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title)
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(Color.thText)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(items) { item in
                        if item.isConfigCenterEntry {
                            Button {
                                if let url = session.websiteURL { app.path.append(.webCenter(url)) }
                            } label: {
                                PosterCard(item: item, large: false, siteKey: siteKey)
                                    .frame(width: 118)
                            }
                            .buttonStyle(.plain)
                        } else {
                            Button {
                                app.path.append(.detail(MediaRoute(siteKey: siteKey, item: item)))
                            } label: {
                                PosterCard(item: item, large: false, siteKey: siteKey)
                                    .frame(width: 118)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 18)
            }
        }
        .padding(.top, 16)
    }

    private func historyRow(entries: [PlaybackHistoryEntry]) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("正在追剧")
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(Color.thText)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(entries) { entry in
                        Button {
                            Task { await app.openHistoryEntry(entry) }
                        } label: {
                            PosterCard(
                                item: MediaItem(
                                    id: entry.itemID,
                                    title: entry.itemTitle,
                                    poster: entry.posterURL,
                                    remarks: entry.completed == true ? "已看完" : entry.episodeName
                                ),
                                large: false,
                                siteKey: entry.siteKey
                            )
                            .frame(width: 118)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 18)
            }
        }
        .padding(.top, 16)
    }

    // MARK: Top feature cards

    private var topCards: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 11) {
                TopFeatureCard(
                    title: "搜索",
                    poster: nil,
                    gradient: [Color(hex: 0x7B4A1F), Color(hex: 0x3A2417)],
                    isSelected: false,
                    icon: "magnifyingglass",
                    action: { app.path.append(.search) }
                )
                TopFeatureCard(
                    title: "正在追剧",
                    poster: app.uniqueRecentHistory.first?.posterURL,
                    gradient: [Color(hex: 0x3B2A45), Color(hex: 0x1C1824)],
                    isSelected: false,
                    icon: "play.circle",
                    action: { app.path.append(.history) }
                )
                if let home = session.home, !home.items.isEmpty {
                    TopFeatureCard(
                        title: "推荐",
                        poster: home.items.first?.poster,
                        gradient: [Color(hex: 0x4D2A44), Color(hex: 0x1C1624)],
                        isSelected: session.selectedCategoryID == nil && session.hasLoadedSite && !session.isLoading,
                        icon: nil,
                        action: { Task { await session.showHomeFeatured() } }
                    )
                }
                ForEach(Array((session.home?.categories ?? []).enumerated()), id: \.element.id) { index, category in
                    TopFeatureCard(
                        title: category.name,
                        poster: posterForCategory(index),
                        gradient: Self.categoryGradients[index % Self.categoryGradients.count],
                        isSelected: session.selectedCategoryID == category.id,
                        icon: nil,
                        action: {
                            guard session.selectedCategoryID != category.id else { return }
                            Task { await session.selectCategory(category) }
                        }
                    )
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 4)
        }
    }

    private static let categoryGradients: [[Color]] = [
        [Color(hex: 0x5B3B66), Color(hex: 0x21182B)],
        [Color(hex: 0x3B4E65), Color(hex: 0x171C28)],
        [Color(hex: 0x6A3A2F), Color(hex: 0x261714)],
        [Color(hex: 0x2E5A55), Color(hex: 0x12211F)],
        [Color(hex: 0x5A4A22), Color(hex: 0x211B0E)]
    ]

    private func posterForCategory(_ index: Int) -> String? {
        guard let featured = session.home?.items, !featured.isEmpty else { return nil }
        return featured[index % featured.count].poster
    }

    // MARK: Section header & filters

    private var sectionHeader: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                Text(session.sectionTitle)
                    .font(.system(size: 23, weight: .bold))
                    .foregroundStyle(Color.thText)
                HStack(spacing: 5) {
                    Image(systemName: "folder")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text(session.selectedSiteName)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                }
                .foregroundStyle(Color.thSecondary)
            }
            Spacer(minLength: 10)
            if session.hasLoadedSite && !session.isLoading {
                Text("\(session.totalCount) 部")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.58))
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 24)
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(session.filterGroups) { group in
                    let selectedValue = session.selectedFilters[group.key]
                    let selectedLabel = group.options.first { $0.value == selectedValue }?.label ?? "全部"
                    Menu {
                        Button("全部") {
                            Task { await session.setFilter(key: group.key, value: "") }
                        }
                        ForEach(group.options.filter { !$0.value.isEmpty }) { option in
                            Button(option.label) {
                                Task { await session.setFilter(key: group.key, value: option.value) }
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text("\(group.name)：\(selectedLabel)")
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9.5, weight: .bold))
                        }
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(selectedValue != nil ? Color.thAccent : Color.white.opacity(0.86))
                        .padding(.horizontal, 12)
                        .frame(height: 34)
                        .glassPill(selected: selectedValue != nil)
                    }
                }
                if session.hasActiveFilters {
                    Button {
                        Task { await session.clearAllFilters() }
                    } label: {
                        Text("重置")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(Color.thAccent)
                            .padding(.horizontal, 13)
                            .frame(height: 34)
                            .glassPill(selected: true)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 18)
        }
        .padding(.top, 12)
    }

    // MARK: Content

    @ViewBuilder
    private var contentArea: some View {
        if session.isLoading && session.items.isEmpty {
            VStack(spacing: 14) {
                ProgressView()
                    .tint(Color.thAccent)
                    .scaleEffect(1.15)
                Text("正在读取 \(session.loadingTitle)…")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.thText.opacity(0.92))
                Text(session.selectedSiteName)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.thTertiary)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 88)
            .padding(.bottom, 40)
        } else if let error = session.loadError, session.items.isEmpty {
            ErrorNoticeCard(
                title: error.title,
                message: error.message,
                detail: error.detail,
                primaryTitle: "重试",
                primaryAction: {
                    Task { await session.refreshCurrent() }
                },
                secondaryTitle: "切换站点",
                secondaryAction: { withAnimation { showSourcePicker = true } }
            )
            .padding(.horizontal, 18)
            .padding(.top, 18)
        } else if session.items.isEmpty && session.hasLoadedSite {
            emptyCard
                .padding(.horizontal, 18)
                .padding(.top, 18)
        } else if !session.items.isEmpty {
            posterGrid
        } else {
            Color.clear.frame(height: 1)
        }
    }

    private var emptyCard: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(Color.thAccent.opacity(0.14))
                    Image(systemName: "tray")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color.thAccent)
                }
                .frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("这里暂时没有内容")
                        .font(.thHeadline(17))
                        .foregroundStyle(Color.thText)
                    Text("\(session.selectedSiteName) · \(session.sectionTitle)")
                        .font(.thCaption(12))
                        .foregroundStyle(Color.thSecondary)
                        .lineLimit(1)
                }
            }
            Text("猫源站点返回的条目会随时变化，也可能需要先在“源设置中心”登录网盘账号。可以切换分类、刷新，或换一个站点再试。")
                .font(.system(size: 13.5))
                .foregroundStyle(Color.thSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button {
                    withAnimation { showSourcePicker = true }
                } label: {
                    Text("切换站点")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(Color(hex: 0x1D1408))
                        .padding(.horizontal, 17)
                        .frame(height: 40)
                        .background(Color.thAccent, in: Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
                Button {
                    Task { await session.refreshCurrent() }
                } label: {
                    Text("刷新")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(Color.thText)
                        .padding(.horizontal, 17)
                        .frame(height: 40)
                        .background(Color.white.opacity(0.08), in: Capsule(style: .continuous))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8))
                }
                .buttonStyle(.plain)
                if session.websiteURL != nil {
                    Button {
                        if let url = session.websiteURL { app.path.append(.webCenter(url)) }
                    } label: {
                        Text("源设置中心")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(Color.thAccent)
                            .padding(.horizontal, 15)
                            .frame(height: 40)
                            .glassPill(selected: true)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 22)
    }

    private var posterGrid: some View {
        let siteKey = session.selectedSite?.key ?? ""
        let items = session.items
        return VStack(spacing: 0) {
            if items.count >= 2 {
                LazyVGrid(columns: twoColumns, spacing: 12) {
                    ForEach(Array(items.prefix(2))) { item in
                        cardLink(item, large: true, siteKey: siteKey)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                if items.count > 2 {
                    LazyVGrid(columns: threeColumns, spacing: 10) {
                        ForEach(Array(items.dropFirst(2))) { item in
                            cardLink(item, large: false, siteKey: siteKey)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                }
            } else if items.count == 1 {
                LazyVGrid(columns: twoColumns, spacing: 12) {
                    cardLink(items[0], large: true, siteKey: siteKey)
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
            }
        }
    }

    @ViewBuilder
    private func cardLink(_ item: MediaItem, large: Bool, siteKey: String) -> some View {
        if item.isConfigCenterEntry {
            Button {
                if let url = session.websiteURL {
                    app.path.append(.webCenter(url))
                } else {
                    app.showBanner("这是源配置中心入口，但当前没有可用的本机 /website 地址", kind: .info)
                }
            } label: {
                PosterCard(item: item, large: large, siteKey: siteKey)
            }
            .buttonStyle(.plain)
        } else {
            NavigationLink(value: AppRoute.detail(MediaRoute(siteKey: siteKey, item: item))) {
                PosterCard(item: item, large: large, siteKey: siteKey)
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var footerArea: some View {
        if session.hasMore {
            VStack(spacing: 9) {
                if let error = session.loadMoreError {
                    Text(error.localizedSummary)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.thRed)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }
                Button {
                    Task { await session.loadMore() }
                } label: {
                    HStack(spacing: 8) {
                        if session.isLoadingMore {
                            ProgressView().tint(Color.thAccent).scaleEffect(0.85)
                        } else {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 12, weight: .bold))
                        }
                        Text(session.isLoadingMore ? "正在加载…" : (session.loadMoreError != nil ? "重试加载更多" : "加载更多"))
                            .font(.system(size: 14.5, weight: .semibold))
                    }
                    .foregroundStyle(Color.thAccent)
                    .frame(maxWidth: 280)
                    .frame(height: 46)
                    .glassPill(selected: true)
                }
                .buttonStyle(.plain)
                .disabled(session.isLoadingMore)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 20)
        } else if session.items.count > 2 {
            Text("已加载 \(session.items.count) 部")
                .font(.system(size: 12))
                .foregroundStyle(Color.thTertiary)
                .frame(maxWidth: .infinity)
                .padding(.top, 20)
        }
    }
}

// MARK: - Top feature card

private struct TopFeatureCard: View {
    let title: String
    let poster: String?
    let gradient: [Color]
    let isSelected: Bool
    let icon: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                if let poster, let url = ImageURL.resolve(poster, origin: nil) {
                    AsyncImage(url: url, transaction: Transaction(animation: nil)) { phase in
                        if case .success(let image) = phase {
                            image.resizable().scaledToFill()
                        } else {
                            gradientView
                        }
                    }
                    .frame(width: 122, height: 88)
                    .clipped()
                    .blur(radius: 9)
                    Color.black.opacity(0.36)
                } else {
                    gradientView
                }
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 30, weight: .medium))
                        .foregroundStyle(.white.opacity(0.13))
                        .offset(x: 34, y: 12)
                }
                Text(title)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .shadow(color: .black.opacity(0.55), radius: 6, x: 0, y: 2)
                    .padding(.horizontal, 10)
                if isSelected {
                    VStack {
                        Spacer()
                        Capsule()
                            .fill(Color.thAccent)
                            .frame(width: 28, height: 3.5)
                            .padding(.bottom, 8)
                    }
                }
            }
            .frame(width: 122, height: 88)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(isSelected ? Color.white.opacity(0.20) : Color.white.opacity(0.08), lineWidth: 0.8)
            )
            .shadow(color: .black.opacity(0.26), radius: 12, x: 0, y: 8)
        }
        .buttonStyle(.plain)
    }

    private var gradientView: some View {
        LinearGradient(colors: gradient, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}
