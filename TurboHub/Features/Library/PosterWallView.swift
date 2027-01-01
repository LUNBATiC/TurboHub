import SwiftUI

/// Independent browse mode for every item TurboHub has seen. Uses the same TMDB hub as the home
/// poster cards and the Apple TV wall, so custom posters, TMDB artwork and site posters all show here.
struct PosterWallView: View {
    @Environment(AppModel.self) private var app
    @State private var query = ""
    @State private var selectedCategory = "全部分类"
    @State private var selectedYear = "全部年份"
    @State private var selectedRemarks = "全部备注"
    @State private var columns = 3
    @State private var showClearCache = false
    @State private var collectionTarget: CollectionPickerTarget?

    private var entries: [TVPosterWallEntry] {
        app.tvMetadata.wallEntries.values.sorted { $0.lastSeenAt > $1.lastSeenAt }
    }

    private var categories: [String] {
        let values = Set(entries.compactMap { app.tvMetadata.displayCategory(for: $0) })
        return ["全部分类"] + values.sorted()
    }

    private var years: [String] {
        let values = Set(entries.compactMap { app.tvMetadata.displayYear(for: $0.item, siteKey: $0.siteKey) })
        return ["全部年份"] + values.sorted(by: >)
    }

    private var remarksList: [String] {
        let values = Set(entries.compactMap { app.tvMetadata.displayRemarks(for: $0.item) })
        return ["全部备注"] + values.sorted()
    }

    private var filtered: [TVPosterWallEntry] {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return entries.filter { entry in
            let title = app.tvMetadata.displayTitle(for: entry.item, siteKey: entry.siteKey)
            let year = app.tvMetadata.displayYear(for: entry.item, siteKey: entry.siteKey) ?? ""
            let category = app.tvMetadata.displayCategory(for: entry) ?? ""
            let remarks = app.tvMetadata.displayRemarks(for: entry.item) ?? ""
            let titleMatches = keyword.isEmpty
                || title.localizedCaseInsensitiveContains(keyword)
                || entry.item.title.localizedCaseInsensitiveContains(keyword)
            let categoryMatches = selectedCategory == "全部分类" || category == selectedCategory
            let yearMatches = selectedYear == "全部年份" || year == selectedYear
            let remarksMatches = selectedRemarks == "全部备注" || remarks == selectedRemarks
            return titleMatches && categoryMatches && yearMatches && remarksMatches
        }
    }

    private var gridColumns: [GridItem] {
        let spacing: CGFloat = columns >= 5 ? 6 : (columns == 4 ? 8 : 10)
        return Array(repeating: GridItem(.flexible(), spacing: spacing, alignment: .top), count: columns)
    }

    var body: some View {
        ZStack {
            AmbientBackground(style: .home)
                .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 15) {
                    topBar
                    ScreenTitle(
                        title: "海报墙",
                        subtitle: "独立浏览已收录的影片；优先显示自定义与 TMDB 海报，匹配不到时自动回退站点海报。"
                    )
                    statusCard
                    if !entries.isEmpty {
                        searchField
                        filterBar
                    }
                    contentArea
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 104)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.dark)
        .environment(\.posterOrigin, app.session?.posterOrigin)
        .confirmationDialog("清除全部缓存？", isPresented: $showClearCache, titleVisibility: .visible) {
            Button("清除全部缓存", role: .destructive) {
                app.tvMetadata.clearAllCaches()
                app.showBanner("已清除全部海报缓存", kind: .info)
            }
            Button("取消", role: .cancel) { }
        } message: {
            Text("会删除本机保存的 TMDB 元数据缓存、评分、下载的海报图片和海报墙收录记录；自定义海报与手动匹配会保留。")
        }
        .sheet(item: $collectionTarget) { target in
            CollectionPickerSheet(target: target)
                .environment(app)
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            BackCircleButton()
            Spacer()
            GlassCircleButton(systemName: "arrow.clockwise", size: 44) {
                app.tvMetadata.refreshAll()
            }
            .opacity(TMDBService.hasAPIKey && !app.tvMetadata.isSyncing ? 1 : 0.45)
            .disabled(!TMDBService.hasAPIKey || app.tvMetadata.isSyncing)
            .accessibilityLabel("刷新海报数据")
            GlassCircleButton(systemName: "trash", size: 44) {
                showClearCache = true
            }
            .accessibilityLabel("清除全部缓存")
        }
        .padding(.top, 4)
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(Color.thAccent.opacity(0.16))
                    Image(systemName: "rectangle.grid.3x2.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color.thAccent)
                }
                .frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(entries.count) 部已收录")
                        .font(.system(size: 15.5, weight: .bold))
                        .foregroundStyle(Color.thText)
                    Text("\(app.tvMetadata.cachedCount) 部已匹配 TMDB · \(app.tvMetadata.overriddenCount) 部自定义 · \(filtered.count) 部符合筛选")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.thSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                InfoBadge(text: TMDBService.hasAPIKey ? "TMDB 已配置" : "TMDB 未配置", color: TMDBService.hasAPIKey ? .thGreen : .thSecondary)
            }
            if app.tvMetadata.isSyncing {
                HStack(spacing: 7) {
                    ProgressView().tint(Color.thAccent).scaleEffect(0.72)
                    Text("正在后台更新海报数据 \(app.tvMetadata.syncDone)/\(max(app.tvMetadata.syncTotal, 1))")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.thSecondary)
                }
            }
            if let error = app.tvMetadata.lastSyncError, !error.isEmpty {
                Text(error)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.thAccent)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 20, tint: Color(hex: 0x211A22), tintOpacity: 0.66)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.thAccent)
            TextField("搜索片名", text: $query)
                .font(.system(size: 15))
                .foregroundStyle(Color.thText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Color.thTertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 13)
        .frame(height: 44)
        .background(Color.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 0.8))
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterMenu(title: "分类", icon: "square.grid.2x2", selection: $selectedCategory, allLabel: "全部分类", options: categories)
                filterMenu(title: "年份", icon: "calendar", selection: $selectedYear, allLabel: "全部年份", options: years)
                filterMenu(title: "备注", icon: "tag", selection: $selectedRemarks, allLabel: "全部备注", options: remarksList)
                Menu {
                    ForEach([3, 4, 5], id: \.self) { count in
                        Button {
                            columns = count
                        } label: {
                            Label("\(count) 列显示", systemImage: columns == count ? "checkmark" : "rectangle.grid.\(count)x2")
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "square.grid.2x2")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text("\(columns) 列")
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9.5, weight: .bold))
                    }
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.86))
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .glassPill(selected: false)
                }
                if selectedCategory != "全部分类" || selectedYear != "全部年份" || selectedRemarks != "全部备注" || !query.isEmpty {
                    Button {
                        selectedCategory = "全部分类"
                        selectedYear = "全部年份"
                        selectedRemarks = "全部备注"
                        query = ""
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
        }
    }

    private func filterMenu(title: String, icon: String, selection: Binding<String>, allLabel: String, options: [String]) -> some View {
        let active = selection.wrappedValue != allLabel
        return Menu {
            ForEach(options, id: \.self) { option in
                Button {
                    selection.wrappedValue = option
                } label: {
                    if option == selection.wrappedValue {
                        Label(option, systemImage: "checkmark")
                    } else {
                        Text(option)
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11.5, weight: .semibold))
                Text(active ? "\(title)：\(selection.wrappedValue)" : title)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9.5, weight: .bold))
            }
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(active ? Color.thAccent : Color.white.opacity(0.86))
            .padding(.horizontal, 12)
            .frame(height: 34)
            .frame(maxWidth: 200)
            .glassPill(selected: active)
        }
    }

    @ViewBuilder
    private var contentArea: some View {
        if entries.isEmpty {
            emptyCard
        } else if filtered.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(Color.thSecondary)
                Text("没有符合筛选条件的影片")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Color.thText)
                Text("可以换一个分类、年份或备注，也可以重置筛选。")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.thSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 48)
        } else {
            LazyVGrid(columns: gridColumns, spacing: columns >= 5 ? 12 : 14) {
                ForEach(filtered) { entry in
                    wallCard(entry)
                }
            }
        }
    }

    private func wallCard(_ entry: TVPosterWallEntry) -> some View {
        ZStack(alignment: .topLeading) {
            Button {
                app.path.append(.detail(MediaRoute(siteKey: entry.siteKey, item: entry.item)))
            } label: {
                wallCardContent(entry)
            }
            .buttonStyle(.plain)

            Button {
                if let target = collectionTarget(for: entry) {
                    collectionTarget = target
                } else {
                    app.showBanner("当前没有可用的媒体库，无法加入片单", kind: .info)
                }
            } label: {
                Image(systemName: "text.badge.plus")
                    .font(.system(size: columns >= 5 ? 9 : 11, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: columns >= 5 ? 22 : 26, height: columns >= 5 ? 22 : 26)
                    .background(Color.black.opacity(0.66), in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.24), lineWidth: 0.6))
            }
            .buttonStyle(.plain)
            .padding(columns >= 5 ? 5 : 7)
            .accessibilityLabel("加入片单")
        }
    }

    private func wallCardContent(_ entry: TVPosterWallEntry) -> some View {
        let poster = app.tvMetadata.posterURL(for: entry.item, siteKey: entry.siteKey)
        let title = app.tvMetadata.displayTitle(for: entry.item, siteKey: entry.siteKey)
        let year = app.tvMetadata.displayYear(for: entry.item, siteKey: entry.siteKey)
        let rating = app.tvMetadata.displayRating(for: entry.item, siteKey: entry.siteKey)
        let compact = columns >= 5
        return VStack(alignment: .leading, spacing: compact ? 4 : 6) {
            ZStack(alignment: .topTrailing) {
                Color.clear
                    .aspectRatio(0.68, contentMode: .fit)
                    .overlay(PosterImage(rawURL: poster))
                    .clipped()
                if app.tvMetadata.isCustomized(siteKey: entry.siteKey, itemID: entry.item.id) {
                    Image(systemName: "paintbrush.pointed.fill")
                        .font(.system(size: compact ? 8 : 10, weight: .bold))
                        .foregroundStyle(Color(hex: 0x1D1408))
                        .padding(compact ? 4 : 5)
                        .background(Color.thAccent, in: Circle())
                        .padding(compact ? 4 : 6)
                }
                if let rating, rating > 0 {
                    Text(String(format: "★ %.1f", rating))
                        .font(.system(size: compact ? 8.5 : 10, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, compact ? 4 : 6)
                        .frame(height: compact ? 17 : 20)
                        .background(Color.black.opacity(0.66), in: Capsule(style: .continuous))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        .padding(compact ? 4 : 6)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: compact ? 9 : 13, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: compact ? 9 : 13, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.7)
            )
            .shadow(color: .black.opacity(0.26), radius: 8, x: 0, y: 5)

            Text(title)
                .font(.system(size: compact ? 10.5 : (columns == 4 ? 12 : 13.5), weight: .semibold))
                .foregroundStyle(Color.thText)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            if let meta = cardMeta(entry: entry, year: year) {
                Text(meta)
                    .font(.system(size: compact ? 9 : (columns == 4 ? 10 : 11), weight: .medium))
                    .foregroundStyle(Color.thSecondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func collectionTarget(for entry: TVPosterWallEntry) -> CollectionPickerTarget? {
        guard let libraryID = entry.libraryID ?? app.session?.libraryID ?? app.activeLibraryID else { return nil }
        let libraryName = entry.libraryName ?? app.session?.library.displayName ?? app.activeLibrary?.displayName ?? "当前媒体库"
        return CollectionPickerTarget(
            libraryID: libraryID,
            libraryName: libraryName,
            siteKey: entry.siteKey,
            siteName: entry.siteName ?? app.session?.selectedSiteName ?? "当前站点",
            item: entry.item,
            posterURL: app.tvMetadata.posterURL(for: entry.item, siteKey: entry.siteKey),
            posterOrigin: entry.libraryID == app.session?.libraryID ? app.session?.posterOrigin : nil
        )
    }

    private func cardMeta(entry: TVPosterWallEntry, year: String?) -> String? {
        let remarks = app.tvMetadata.displayRemarks(for: entry.item)
        let parts = [year, remarks, entry.siteName].compactMap { value -> String? in
            guard let value, !value.isEmpty else { return nil }
            return value
        }
        return parts.isEmpty ? nil : parts.prefix(2).joined(separator: " · ")
    }

    private var emptyCard: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(Color.thAccent.opacity(0.14))
                    Image(systemName: "rectangle.grid.3x2")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color.thAccent)
                }
                .frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("海报墙正在收集站点内容")
                        .font(.thHeadline(17))
                        .foregroundStyle(Color.thText)
                    Text("TMDB Key：\(TMDBService.hasAPIKey ? "已配置" : "未配置")")
                        .font(.thCaption(12))
                        .foregroundStyle(Color.thSecondary)
                }
            }
            Text("在首页、分类或搜索里浏览过的影片会自动加入海报墙，并在后台查询 TMDB 中文片名、标题 Logo、海报与评分。配置 TMDB API Key 后可以自动补齐更多资料。")
                .font(.system(size: 13.5))
                .foregroundStyle(Color.thSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                app.path.append(.metadata)
            } label: {
                Text("配置影片元数据")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(Color(hex: 0x1D1408))
                    .padding(.horizontal, 17)
                    .frame(height: 40)
                    .background(Color.thAccent, in: Capsule(style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 22)
    }
}
