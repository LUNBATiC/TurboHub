import SwiftUI

struct SearchView: View {
    @Environment(AppModel.self) private var app
    @State private var query = ""
    @State private var pendingRecentSite: RecentSearchSite?
    @State private var collectionTarget: CollectionPickerTarget?
    @FocusState private var searchFocused: Bool

    private let threeColumns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    private var search: AggregateSearchModel { app.aggregateSearch }
    private var posterOrigin: String? { app.session?.posterOrigin }
    private var registrationFingerprint: String {
        search.sites.map { "\($0.id)|\($0.items.count)|\($0.items.last?.id ?? "")" }.joined(separator: ";")
    }

    var body: some View {
        ZStack {
            AmbientBackground(style: .home)
                .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    topBar
                    titleBlock
                    searchBar
                    if !search.hasSearched {
                        idleSuggestions
                    } else {
                        if search.sites.isEmpty {
                            emptySourcesCard
                        } else {
                            siteStatusCard
                            siteFilterBar
                            resultsToolbar
                            resultsArea
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 104)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .environment(\.posterOrigin, posterOrigin)
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.dark)
        .onAppear {
            if query.isEmpty, !search.submittedQuery.isEmpty {
                query = search.submittedQuery
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 380_000_000)
                if !search.hasSearched { searchFocused = true }
            }
        }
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
            CollectionPickerSheet(target: target)
                .environment(app)
        }
    }

    // MARK: Header

    private var topBar: some View {
        HStack(spacing: 10) {
            BackCircleButton()
            Spacer()
            Text(search.hasSearched ? "\(search.sites.count) 个站点 · \(search.totalResultCount) 个结果" : "\(app.libraries.count) 个媒体库")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Color.thSecondary)
                .padding(.horizontal, 12)
                .frame(height: 34)
                .glassPill(selected: false)
        }
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("聚合搜索")
                .font(.thDisplay(34))
                .foregroundStyle(Color.thText)
            Text("输入一次关键词，并发搜索所有媒体库里开启搜索的站点；结果按站点分组并随返回逐步出现。")
                .font(.thBody(13.5))
                .foregroundStyle(Color.thSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.thAccent)
                TextField("输入片名、演员或关键词", text: $query)
                    .font(.system(size: 15.5))
                    .foregroundStyle(Color.thText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($searchFocused)
                    .submitLabel(.search)
                    .onSubmit { runSearch() }
                if !query.isEmpty {
                    Button {
                        query = ""
                        pendingRecentSite = nil
                        search.clearSearch()
                        searchFocused = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Color.thTertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 13)
            .frame(height: 48)
            .background(Color.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 0.8))

            Button {
                runSearch()
            } label: {
                Text(search.isSearching ? "重新搜索" : "搜索")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color(hex: 0x1D1408))
                    .padding(.horizontal, 16)
                    .frame(height: 48)
                    .background(
                        LinearGradient(colors: [Color(hex: 0xF3B75A), Color(hex: 0xE2952F)], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 15, style: .continuous)
                    )
            }
            .buttonStyle(.plain)
            .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .opacity(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1)
        }
    }

    // MARK: Idle suggestions

    @ViewBuilder
    private var idleSuggestions: some View {
        if !search.history.isEmpty {
            historyCard
        }
        if !search.recentSites.isEmpty {
            recentSitesCard
        }
        if search.history.isEmpty && search.recentSites.isEmpty {
            VStack(spacing: 12) {
                ZStack {
                    Circle().fill(Color.thAccent.opacity(0.12))
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(Color.thAccent)
                }
                .frame(width: 62, height: 62)
                Text("输入关键词开始聚合搜索")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Color.thText)
                Text("TurboHub 会并发调用每个媒体库中所有开启搜索的站点，并显示每个站点的成功、失败与耗时。")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.thSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 40)
        }
    }

    private var historyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("搜索历史")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color.thText)
                Spacer()
                Button {
                    search.clearHistory()
                } label: {
                    Text("清空")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.thSecondary)
                }
                .buttonStyle(.plain)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(search.history, id: \.self) { term in
                        Button {
                            query = term
                            pendingRecentSite = nil
                            runSearch()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "clock.arrow.circlepath")
                                    .font(.system(size: 11, weight: .semibold))
                                Text(term)
                                    .lineLimit(1)
                            }
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.86))
                            .padding(.horizontal, 12)
                            .frame(height: 34)
                            .glassPill(selected: false)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
        .glassCard(radius: 20, tint: Color(hex: 0x1C1824), tintOpacity: 0.66)
    }

    private var recentSitesCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("最近使用的站点")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color.thText)
                Spacer()
                if pendingRecentSite != nil {
                    Button {
                        pendingRecentSite = nil
                    } label: {
                        Text("取消限定")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(Color.thAccent)
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("点选一个站点后，下一次搜索会默认只看该站点的结果。")
                .font(.system(size: 11.5))
                .foregroundStyle(Color.thTertiary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(search.recentSites) { recent in
                        Button {
                            selectRecent(recent)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(recent.siteName)
                                    .font(.system(size: 13, weight: .semibold))
                                    .lineLimit(1)
                                Text(recent.libraryName)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(Color.thSecondary)
                                    .lineLimit(1)
                            }
                            .foregroundStyle(pendingRecentSite?.id == recent.id ? Color.thAccent : Color.white.opacity(0.88))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .frame(maxWidth: 180, alignment: .leading)
                            .glassPill(selected: pendingRecentSite?.id == recent.id)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
        .glassCard(radius: 20, tint: Color(hex: 0x171D26), tintOpacity: 0.66)
    }

    // MARK: Site status & filters

    private var siteStatusCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if search.isSearching {
                    ProgressView().tint(Color.thAccent).scaleEffect(0.78)
                } else {
                    Image(systemName: search.failedCount > 0 ? "exclamationmark.triangle.fill" : "checkmark.seal.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(search.failedCount > 0 ? Color.thAccent : Color.thGreen)
                }
                Text(search.isSearching
                     ? "正在搜索 \(search.completedCount)/\(search.sites.count) 个站点"
                     : "搜索完成 · \(search.sites.count) 个站点")
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(Color.thText)
                Spacer(minLength: 4)
                Text("成功 \(search.successCount) · 失败 \(search.failedCount)")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color.thSecondary)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(search.sites) { site in
                        siteStatusPill(site)
                    }
                }
            }

            if !search.failedSites.isEmpty {
                VStack(spacing: 6) {
                    ForEach(search.failedSites) { site in
                        failedSiteRow(site)
                    }
                }
            }
        }
        .padding(14)
        .glassCard(radius: 20, tint: Color(hex: 0x1B1724), tintOpacity: 0.7)
    }

    private func siteStatusPill(_ site: AggregateSearchSite) -> some View {
        HStack(spacing: 7) {
            siteStatusIcon(site)
            VStack(alignment: .leading, spacing: 1) {
                Text(site.siteName)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.thText)
                    .lineLimit(1)
                Text("\(site.libraryName) · \(siteStatusDetail(site))")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(siteStatusColor(site))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: 220, alignment: .leading)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(siteStatusColor(site).opacity(site.status == .failed ? 0.42 : 0.12), lineWidth: 0.8)
        )
    }

    private func failedSiteRow(_ site: AggregateSearchSite) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "xmark.octagon.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.thRed)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(site.siteName) · \(site.libraryName)")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.thText)
                    .lineLimit(1)
                Text(site.error?.localizedSummary ?? "搜索失败")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.thSecondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 4)
            Button {
                search.retrySite(site.id, app: app)
            } label: {
                Text("重试")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(Color.thAccent)
                    .padding(.horizontal, 11)
                    .frame(height: 30)
                    .glassPill(selected: true)
            }
            .buttonStyle(.plain)
        }
        .padding(9)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    @ViewBuilder
    private func siteStatusIcon(_ site: AggregateSearchSite) -> some View {
        switch site.status {
        case .waiting:
            Image(systemName: "circle.dotted")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.thTertiary)
        case .running:
            ProgressView().tint(Color.thAccent).scaleEffect(0.66).frame(width: 15, height: 15)
        case .succeeded:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.thGreen)
        case .failed:
            Image(systemName: "xmark.octagon.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.thRed)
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

    private func siteStatusDetail(_ site: AggregateSearchSite) -> String {
        let time = AggregateSearchModel.elapsedText(site.elapsedMs)
        let base: String
        switch site.status {
        case .waiting: base = "等待"
        case .running: base = "搜索中"
        case .succeeded: base = "成功 · \(site.resultCount) 部"
        case .failed: base = "失败"
        }
        return time.isEmpty ? base : "\(base) · \(time)"
    }

    private var siteFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterChip(title: "全部", count: search.totalResultCount, selected: search.selectedSiteFilterID == nil) {
                    search.selectSiteFilter(nil)
                }
                ForEach(search.sites) { site in
                    filterChip(
                        title: "\(site.libraryEmoji) \(site.siteName)",
                        count: site.items.count,
                        selected: search.selectedSiteFilterID == site.id
                    ) {
                        search.selectSiteFilter(site.id)
                    }
                }
            }
        }
    }

    private func filterChip(title: String, count: Int, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title)
                    .lineLimit(1)
                Text("\(count)")
                    .font(.system(size: 10.5, weight: .bold))
                    .opacity(0.75)
            }
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(selected ? Color.thAccent : Color.white.opacity(0.86))
            .padding(.horizontal, 12)
            .frame(height: 34)
            .frame(maxWidth: 210)
            .glassPill(selected: selected)
        }
        .buttonStyle(.plain)
    }

    private var resultsToolbar: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(search.mergeSameTitle
                     ? "合并后 \(search.mergedGroups.count) 组"
                     : "\(search.visibleHits.count) 个结果")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(Color.thText)
                if let filterID = search.selectedSiteFilterID,
                   let site = search.sites.first(where: { $0.id == filterID }) {
                    Text("只看 \(site.libraryName) · \(site.siteName)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.thSecondary)
                }
            }
            Spacer(minLength: 6)
            Button {
                search.mergeSameTitle.toggle()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: search.mergeSameTitle ? "checkmark.circle.fill" : "square.stack.3d.up")
                        .font(.system(size: 12, weight: .semibold))
                    Text("合并同名")
                }
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(search.mergeSameTitle ? Color.thAccent : Color.white.opacity(0.86))
                .padding(.horizontal, 12)
                .frame(height: 34)
                .glassPill(selected: search.mergeSameTitle)
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Results

    @ViewBuilder
    private var resultsArea: some View {
        if let error = search.lastError, search.sites.isEmpty {
            messageCard(icon: "exclamationmark.triangle", title: "暂时无法搜索", message: error)
        } else if search.visibleHits.isEmpty && search.visibleSites.contains(where: \.isRunning) {
            VStack(spacing: 13) {
                ProgressView().tint(Color.thAccent).scaleEffect(1.1)
                Text("正在并发搜索“\(search.submittedQuery)”…")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.thText.opacity(0.92))
                Text("已完成 \(search.completedCount)/\(search.sites.count) 个站点，结果会在返回时逐个出现")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.thTertiary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 34)
        } else if search.visibleHits.isEmpty {
            VStack(spacing: 12) {
                ZStack {
                    Circle().fill(Color.white.opacity(0.06))
                    Image(systemName: "sparkle.magnifyingglass")
                        .font(.system(size: 24, weight: .medium))
                        .foregroundStyle(Color.thSecondary)
                }
                .frame(width: 62, height: 62)
                Text(emptyResultTitle)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Color.thText)
                    .multilineTextAlignment(.center)
                if let failureHint {
                    Text(failureHint)
                        .font(.system(size: 13))
                        .foregroundStyle(Color.thSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 18)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 34)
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
        VStack(alignment: .leading, spacing: 16) {
            ForEach(search.visibleSitesWithResults) { site in
                VStack(alignment: .leading, spacing: 9) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(site.libraryEmoji) \(site.siteName)")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(Color.thText)
                            .lineLimit(1)
                        Text(site.libraryName)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color.thSecondary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text("\(site.resultCount) 部")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color.thSecondary)
                    }
                    LazyVGrid(columns: threeColumns, spacing: 10) {
                        ForEach(site.items) { item in
                            searchCard(search.hit(for: site, item: item))
                        }
                    }
                    if site.page < site.pageCount {
                        loadMoreRow(site)
                    }
                }
            }
        }
    }

    private func searchCard(_ hit: AggregateSearchHit) -> some View {
        ZStack(alignment: .topTrailing) {
            Button {
                open(hit)
            } label: {
                PosterCard(item: hit.item, large: false, siteKey: hit.siteKey)
            }
            .buttonStyle(.plain)

            Button {
                collectionTarget = collectionTargetForHit(hit)
            } label: {
                Image(systemName: "text.badge.plus")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(Color.black.opacity(0.66), in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.24), lineWidth: 0.6))
            }
            .buttonStyle(.plain)
            .padding(7)
            .accessibilityLabel("加入片单")
        }
        .environment(\.posterOrigin, hit.posterOrigin ?? posterOrigin)
    }

    private func collectionTargetForHit(_ hit: AggregateSearchHit) -> CollectionPickerTarget {
        CollectionPickerTarget(
            libraryID: hit.libraryID,
            libraryName: hit.libraryName,
            siteKey: hit.siteKey,
            siteName: hit.siteName,
            item: hit.item,
            posterURL: app.tvMetadata.posterURL(for: hit.item, siteKey: hit.siteKey),
            posterOrigin: hit.posterOrigin ?? posterOrigin
        )
    }

    private func loadMoreRow(_ site: AggregateSearchSite) -> some View {
        VStack(spacing: 7) {
            if let error = site.loadMoreError {
                Text(error.localizedSummary)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.thRed)
                    .multilineTextAlignment(.center)
            }
            Button {
                search.loadMore(siteID: site.id, app: app)
            } label: {
                HStack(spacing: 8) {
                    if site.isLoadingMore {
                        ProgressView().tint(Color.thAccent).scaleEffect(0.85)
                    } else {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 12, weight: .bold))
                    }
                    Text(site.isLoadingMore ? "正在加载…" : "加载 \(site.siteName) 更多")
                        .font(.system(size: 14, weight: .semibold))
                }
                .foregroundStyle(Color.thAccent)
                .frame(maxWidth: 300)
                .frame(height: 42)
                .glassPill(selected: true)
            }
            .buttonStyle(.plain)
            .disabled(site.isLoadingMore)
        }
    }

    private var mergedResults: some View {
        LazyVStack(spacing: 12) {
            ForEach(search.mergedGroups) { group in
                mergedGroupCard(group)
            }
        }
    }

    private func mergedGroupCard(_ group: AggregateSearchGroup) -> some View {
        let primary = group.primary
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                if let primary {
                    PosterImage(rawURL: posterURL(for: primary))
                        .frame(width: 78, height: 112)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8))
                        .environment(\.posterOrigin, primary.posterOrigin ?? posterOrigin)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(group.title)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color.thText)
                        .lineLimit(2)
                    if let primary {
                        let meta = mergedMeta(primary)
                        if !meta.isEmpty {
                            Text(meta)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Color.thSecondary)
                                .lineLimit(2)
                        }
                    }
                    Text("\(group.hits.count) 个来源 · \(group.sourceCount) 个站点")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.thAccent)
                }
                Spacer(minLength: 0)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(group.hits) { hit in
                        HStack(spacing: 5) {
                            Button {
                                open(hit)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(hit.libraryEmoji) \(hit.siteName)")
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(Color.thText)
                                        .lineLimit(1)
                                    Text([hit.libraryName, hit.item.remarks].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(Color.thSecondary)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 11)
                                .padding(.vertical, 8)
                                .frame(maxWidth: 200, alignment: .leading)
                                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8))
                            }
                            .buttonStyle(.plain)

                            Button {
                                collectionTarget = collectionTargetForHit(hit)
                            } label: {
                                Image(systemName: "text.badge.plus")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(Color.thAccent)
                                    .frame(width: 28, height: 28)
                                    .glassPill(selected: false)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("把 \(hit.siteName) 的来源加入片单")
                        }
                    }
                }
            }
        }
        .padding(12)
        .glassCard(radius: 20, tint: Color(hex: 0x1A1824), tintOpacity: 0.68)
    }

    private func posterURL(for hit: AggregateSearchHit) -> String? {
        app.tvMetadata.posterURL(for: hit.item, siteKey: hit.siteKey)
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

    private var emptySourcesCard: some View {
        messageCard(
            icon: "exclamationmark.triangle",
            title: "没有可搜索的站点",
            message: search.lastError ?? "请先在媒体库中添加来源，并确认站点配置里开启了搜索。"
        )
    }

    private func messageCard(icon: String, title: String, message: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.thAccent)
                Text(title)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Color.thText)
            }
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(Color.thSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 20)
    }

    // MARK: Actions

    private func selectRecent(_ recent: RecentSearchSite) {
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            pendingRecentSite = pendingRecentSite?.id == recent.id ? nil : recent
        } else {
            pendingRecentSite = recent
            runSearch()
        }
    }

    private func runSearch() {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return }
        searchFocused = false
        let focus = pendingRecentSite
        pendingRecentSite = nil
        search.submit(keyword, app: app, focusing: focus)
    }

    private func open(_ hit: AggregateSearchHit) {
        search.recordRecentSite(hit)
        Task { await app.openAggregateSearchHit(hit) }
    }
}
