import SwiftUI

struct TVPosterWallView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var selectedYear = "全部年份"
    @State private var selectedCategory = "全部分类"
    @State private var selectedRemarks = "全部备注"
    @State private var columns = 4
    @State private var editingEntry: TVPosterWallEntry?
    @State private var showClearCache = false
    @State private var collectionTarget: TVCollectionPickerTarget?
    @State private var orderKeys: [String] = []
    @FocusState private var focusedEntryKey: String?
    @State private var didInitialFocus = false

    private var entries: [TVPosterWallEntry] {
        let map = app.tvMetadata.wallEntries
        if orderKeys.isEmpty {
            return map.values.sorted { $0.lastSeenAt > $1.lastSeenAt }
        }
        return orderKeys.compactMap { map[$0] }
    }

    private func syncOrder() {
        let map = app.tvMetadata.wallEntries
        if orderKeys.isEmpty {
            orderKeys = map.values.sorted { $0.lastSeenAt > $1.lastSeenAt }.map(\.key)
            return
        }
        let existing = Set(map.keys)
        orderKeys.removeAll { !existing.contains($0) }
        let known = Set(orderKeys)
        let additions = map.values
            .filter { !known.contains($0.key) }
            .sorted { $0.lastSeenAt > $1.lastSeenAt }
            .map(\.key)
        if !additions.isEmpty {
            orderKeys.append(contentsOf: additions)
        }
    }

    private var years: [String] {
        let values = Set(entries.compactMap { app.tvMetadata.displayYear(for: $0.item, siteKey: $0.siteKey) })
        return ["全部年份"] + values.sorted(by: >)
    }

    private var categories: [String] {
        let values = Set(entries.compactMap { app.tvMetadata.displayCategory(for: $0) })
        return ["全部分类"] + values.sorted()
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
            let titleMatches = keyword.isEmpty || title.localizedCaseInsensitiveContains(keyword) || entry.item.title.localizedCaseInsensitiveContains(keyword)
            let yearMatches = selectedYear == "全部年份" || year == selectedYear
            let categoryMatches = selectedCategory == "全部分类" || category == selectedCategory
            let remarksMatches = selectedRemarks == "全部备注" || remarks == selectedRemarks
            return titleMatches && yearMatches && categoryMatches && remarksMatches
        }
    }

    var body: some View {
        ZStack {
            TVAmbientBackground()
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    filters
                    if entries.isEmpty {
                        emptyState
                    } else if filtered.isEmpty {
                        Text("没有符合筛选条件的条目")
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(Color.thSecondary)
                            .frame(maxWidth: .infinity, minHeight: 260)
                    } else {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 42, alignment: .top), count: columns), spacing: 92) {
                            ForEach(filtered) { entry in
                                Button {
                                    app.path.append(.detail(MediaRoute(siteKey: entry.siteKey, item: entry.item)))
                                } label: {
                                    TVPosterCard(item: entry.item, siteKey: entry.siteKey, source: entry.siteName, captionLift: 56)
                                        .environment(\.posterOrigin, entry.libraryID == app.session?.libraryID ? app.session?.posterOrigin : nil)
                                }
                                .buttonStyle(TVBareStyle())
                                .opacity(focusedEntryKey == nil || focusedEntryKey == entry.key ? 1 : 0.85)
                                .zIndex(focusedEntryKey == entry.key ? 1 : 0)
                                .focusEffectDisabled()
                                .focused($focusedEntryKey, equals: entry.key)
                                .contextMenu {
                                    Button {
                                        editingEntry = entry
                                    } label: {
                                        Label("编辑海报", systemImage: "paintbrush.pointed")
                                    }
                                    Button {
                                        if let target = collectionTarget(for: entry) {
                                            collectionTarget = target
                                        } else {
                                            app.showBanner("当前没有可用的媒体库，无法加入片单", kind: .info)
                                        }
                                    } label: {
                                        Label("加入片单", systemImage: "text.badge.plus")
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 36)
                .padding(.vertical, 30)
                .padding(.bottom, 40)
            }
        }
        .preferredColorScheme(.dark)
        .focusEffectDisabled()
        .task { syncOrder() }
        .onChange(of: Set(app.tvMetadata.wallEntries.keys)) { _, _ in syncOrder() }
        .task(id: filtered.first?.key) {
            guard !didInitialFocus, let first = filtered.first?.key else { return }
            didInitialFocus = true
            try? await Task.sleep(nanoseconds: 160_000_000)
            if focusedEntryKey == nil { focusedEntryKey = first }
        }
        .onAppear {
            guard focusedEntryKey == nil, let first = filtered.first?.key else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                if focusedEntryKey == nil { focusedEntryKey = first }
            }
        }
        .sheet(item: $editingEntry) { entry in
            TVPosterEditorView(entry: entry)
                .environment(app)
        }
        .sheet(item: $collectionTarget) { target in
            TVCollectionPickerView(target: target)
                .environment(app)
        }
        .confirmationDialog("清除全部缓存？", isPresented: $showClearCache, titleVisibility: .visible) {
            Button("清除全部缓存", role: .destructive) {
                app.tvMetadata.clearAllCaches()
                orderKeys = []
                app.showBanner("已清除全部海报缓存", kind: .info)
            }
            Button("取消", role: .cancel) { }
        } message: {
            Text("会删除本机保存的 TMDB 元数据缓存、评分、下载的海报图片和海报墙收录记录；你的自定义海报与手动匹配会保留。")
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 24) {
            VStack(alignment: .leading, spacing: 6) {
                Text("海报墙")
                    .font(.system(size: 46, weight: .heavy))
                    .foregroundStyle(Color.thText)
                Text("TMDB 海报会自动补齐并保存；站点列表与海报墙同步更新。按分类、年份和备注筛选，点按海报进入详情，长按海报可编辑海报或加入片单。")
                    .font(.system(size: 19))
                    .foregroundStyle(Color.thSecondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 24)
            Button { dismiss() } label: { Label("返回", systemImage: "chevron.left") }
                .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
            Button {
                app.tvMetadata.refreshAll()
            } label: {
                Label(app.tvMetadata.isSyncing ? "更新中 \(app.tvMetadata.syncDone)/\(app.tvMetadata.syncTotal)" : "刷新海报数据", systemImage: "arrow.clockwise")
            }
            .buttonStyle(TVGlassButtonStyle(prominent: true)).focusEffectDisabled()
            .disabled(!TMDBService.hasAPIKey || app.tvMetadata.isSyncing)
            Menu {
                Button("清除全部缓存", systemImage: "trash") { showClearCache = true }
                ForEach([3, 4, 5], id: \.self) { count in
                    Button("\(count) 列显示", systemImage: columns == count ? "checkmark" : "rectangle.grid.\(count)x2") {
                        columns = count
                    }
                }
            } label: { Label("视图", systemImage: "slider.horizontal.3") }
                .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
        }
    }

    private var filters: some View {
        HStack(spacing: 16) {
            TextField("搜索片名", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 21))
                .padding(.horizontal, 18)
                .frame(height: 52)
                .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .frame(maxWidth: 420)
            Menu {
                ForEach(categories, id: \.self) { category in Button(category) { selectedCategory = category } }
            } label: { Label(selectedCategory, systemImage: "square.grid.2x2") }
                .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
            Menu {
                ForEach(years, id: \.self) { year in Button(year) { selectedYear = year } }
            } label: { Label(selectedYear, systemImage: "calendar") }
                .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
            Menu {
                ForEach(remarksList, id: \.self) { remark in Button(remark) { selectedRemarks = remark } }
            } label: { Label(selectedRemarks, systemImage: "tag") }
                .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
            Spacer()
            Text("\(filtered.count) / \(entries.count) 部 · \(app.tvMetadata.cachedCount) 部已匹配 · \(app.tvMetadata.overriddenCount) 部自定义")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Color.thSecondary)
                .lineLimit(1)
        }
    }

    private func wallCard(_ entry: TVPosterWallEntry) -> some View {
        let poster = app.tvMetadata.posterURL(for: entry.item, siteKey: entry.siteKey)
        let title = app.tvMetadata.displayTitle(for: entry.item, siteKey: entry.siteKey)
        let year = app.tvMetadata.displayYear(for: entry.item, siteKey: entry.siteKey)
        return VStack(alignment: .leading, spacing: 9) {
            ZStack(alignment: .topTrailing) {
                Color.clear
                    .aspectRatio(0.70, contentMode: .fit)
                    .overlay(PosterImage(rawURL: poster))
                    .clipped()
                if app.tvMetadata.isCustomized(siteKey: entry.siteKey, itemID: entry.item.id) {
                    Image(systemName: "paintbrush.pointed.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color(hex: 0x1D1408))
                        .padding(9)
                        .background(Color.thAccent, in: Circle())
                        .padding(10)
                }
                if let rating = app.tvMetadata.displayRating(for: entry.item, siteKey: entry.siteKey) {
                    Text(String(format: "★ %.1f", rating))
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .frame(height: 27)
                        .background(.black.opacity(0.68), in: Capsule())
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        .padding(10)
                }
            }
            Text(title)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Color.thText)
                .lineLimit(2)
            Text([year, entry.siteName, entry.item.remarks].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Color.thSecondary)
                .lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .tvGlassCard(radius: 22, tint: Color(hex: 0x1D1728), tintOpacity: 0.45)
    }

    private var emptyState: some View {
        VStack(spacing: 18) {
            Image(systemName: "rectangle.grid.3x2")
                .font(.system(size: 60, weight: .light))
                .foregroundStyle(Color.thAccent)
            Text("海报墙正在收集站点内容")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(Color.thText)
            Text("先浏览首页或分类，条目会自动加入海报墙并在后台查询 TMDB。已配置 Key：\(TMDBService.hasAPIKey ? "是" : "否")")
                .font(.system(size: 20))
                .foregroundStyle(Color.thSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 900)
        }
        .frame(maxWidth: .infinity, minHeight: 420)
        .padding(30)
        .tvGlassCard(radius: 28)
    }

    private func collectionTarget(for entry: TVPosterWallEntry) -> TVCollectionPickerTarget? {
        guard let libraryID = entry.libraryID ?? app.session?.libraryID ?? app.activeLibraryID else { return nil }
        let libraryName = entry.libraryName ?? app.session?.library.displayName ?? app.activeLibrary?.displayName ?? "当前媒体库"
        return TVCollectionPickerTarget(
            libraryID: libraryID,
            libraryName: libraryName,
            siteKey: entry.siteKey,
            siteName: entry.siteName ?? app.session?.selectedSiteName ?? "当前站点",
            item: entry.item,
            posterURL: app.tvMetadata.posterURL(for: entry.item, siteKey: entry.siteKey),
            posterOrigin: entry.libraryID == app.session?.libraryID ? app.session?.posterOrigin : nil
        )
    }
}

struct TVPosterEditorView: View {
    let entry: TVPosterWallEntry
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var posterURL = ""
    @State private var backdropURL = ""
    @State private var title = ""
    @State private var overview = ""
    @State private var showPicker = false
    @State private var loading = false
    @State private var message: String?

    private var currentSelection: TMDBSelection? {
        app.tvMetadata.selection(siteKey: entry.siteKey, itemID: entry.item.id)
    }

    private var candidates: (posters: [String], backdrops: [String]) {
        app.tvMetadata.artworkCandidates(siteKey: entry.siteKey, itemID: entry.item.id)
    }

    var body: some View {
        ZStack {
            TVAmbientBackground(style: .settings).ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("编辑海报资料")
                                .font(.system(size: 38, weight: .bold))
                                .foregroundStyle(Color.thText)
                            Text(entry.item.title)
                                .font(.system(size: 19, weight: .medium))
                                .foregroundStyle(Color.thSecondary)
                        }
                        Spacer()
                        Button("关闭") { dismiss() }.buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                    }
                    if let message {
                        Text(message).font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.thGreen)
                    }
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 14) {
                            PosterImage(rawURL: resolvedPoster)
                                .frame(width: 150, height: 214)
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            PosterImage(rawURL: resolvedBackdrop)
                                .frame(maxWidth: .infinity)
                                .frame(height: 214)
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            if loading { ProgressView().tint(Color.thAccent) }
                        }
                        TextField("自定义海报图片 URL（https://…）", text: $posterURL)
                            .textFieldStyle(.plain)
                            .font(.system(size: 20))
                            .padding(.horizontal, 14)
                            .frame(height: 48)
                            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        TextField("自定义背景图 URL（可选）", text: $backdropURL)
                            .textFieldStyle(.plain)
                            .font(.system(size: 20))
                            .padding(.horizontal, 14)
                            .frame(height: 48)
                            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        TextField("显示片名（留空使用站点 / TMDB）", text: $title)
                            .textFieldStyle(.plain)
                            .font(.system(size: 20))
                            .padding(.horizontal, 14)
                            .frame(height: 48)
                            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        TextField("自定义简介（留空使用站点 / TMDB）", text: $overview, axis: .vertical)
                            .lineLimit(3...6)
                            .textFieldStyle(.plain)
                            .font(.system(size: 20))
                            .padding(.horizontal, 14)
                            .frame(height: 48)
                            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        if !candidates.posters.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("TMDB 海报候选（点选即可设为自定义海报）")
                                    .font(.system(size: 19, weight: .bold))
                                    .foregroundStyle(Color.thText)
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 12) {
                                        ForEach(Array(candidates.posters.prefix(14)), id: \.self) { url in
                                            Button {
                                                posterURL = url
                                                message = "已选择一张 TMDB 海报，保存后立即同步"
                                            } label: {
                                                PosterImage(rawURL: url)
                                                    .frame(width: 108, height: 154)
                                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                            }
                                            .buttonStyle(TVCardButtonStyle(radius: 12, scale: 1.04)).focusEffectDisabled()
                                        }
                                    }
                                    .padding(.vertical, 6)
                                }
                            }
                        }
                        if !candidates.backdrops.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("TMDB 背景图候选")
                                    .font(.system(size: 19, weight: .bold))
                                    .foregroundStyle(Color.thText)
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 12) {
                                        ForEach(Array(candidates.backdrops.prefix(10)), id: \.self) { url in
                                            Button {
                                                backdropURL = url
                                                message = "已选择一张 TMDB 背景图，保存后立即同步"
                                            } label: {
                                                PosterImage(rawURL: url)
                                                    .frame(width: 220, height: 124)
                                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                            }
                                            .buttonStyle(TVCardButtonStyle(radius: 12, scale: 1.04)).focusEffectDisabled()
                                        }
                                    }
                                    .padding(.vertical, 6)
                                }
                            }
                        }
                        HStack(spacing: 12) {
                            Button {
                                showPicker = true
                            } label: {
                                Label(currentSelection == nil ? "搜索并匹配 TMDB" : "更换 TMDB 匹配", systemImage: "magnifyingglass")
                            }
                            .buttonStyle(TVGlassButtonStyle(prominent: true)).focusEffectDisabled()
                            Button {
                                save()
                            } label: { Label("保存并更新海报墙", systemImage: "checkmark") }
                                .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                            Button("清除自定义") {
                                app.tvMetadata.clearOverride(siteKey: entry.siteKey, itemID: entry.item.id)
                                posterURL = ""
                                backdropURL = ""
                                title = ""
                                overview = ""
                                message = "已恢复站点原本资料与海报"
                            }
                            .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                            Button {
                                app.tvMetadata.refresh(item: entry.item, siteKey: entry.siteKey)
                                loading = true
                            } label: { Label("强制更新 TMDB", systemImage: "arrow.clockwise") }
                                .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                        }
                    }
                    .padding(24)
                    .tvGlassCard(radius: 26)
                }
                .padding(.horizontal, 40)
                .padding(.vertical, 34)
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showPicker) {
            TVTMDBSearchSheet(
                initialQuery: TMDBService.cleanTitle(entry.item.title),
                current: currentSelection
            ) { selected in
                Task { await applySelection(selected) }
            }
        }
        .task {
            let current = app.tvMetadata.override(siteKey: entry.siteKey, itemID: entry.item.id)
            posterURL = current?.posterURL ?? ""
            backdropURL = current?.backdropURL ?? ""
            title = current?.title ?? ""
            overview = current?.overview ?? ""
            await loadCandidatesIfNeeded()
        }
        .onChange(of: app.tvMetadata.revision) { _, _ in
            if let current = app.tvMetadata.cached(siteKey: entry.siteKey, itemID: entry.item.id) {
                loading = false
                if message == nil { message = "TMDB 数据已更新：\(current.title)" }
            }
        }
    }

    private var resolvedPoster: String? {
        let custom = posterURL.trimmingCharacters(in: .whitespacesAndNewlines)
        return custom.isEmpty ? app.tvMetadata.posterURL(for: entry.item, siteKey: entry.siteKey) : custom
    }

    private var resolvedBackdrop: String? {
        let custom = backdropURL.trimmingCharacters(in: .whitespacesAndNewlines)
        return custom.isEmpty ? app.tvMetadata.backdropURL(for: entry.item, siteKey: entry.siteKey) : custom
    }

    @MainActor
    private func loadCandidatesIfNeeded() async {
        guard candidates.posters.isEmpty, let selection = currentSelection else { return }
        loading = true
        defer { loading = false }
        let season = TMDBService.seasonHint(from: entry.item.title) ?? 1
        if let details = await TMDBService.fetchDetails(selection: selection, season: season) {
            app.tvMetadata.importDetails(details, item: entry.item, siteKey: entry.siteKey, manualSelection: false)
        }
    }

    @MainActor
    private func applySelection(_ selection: TMDBSelection?) async {
        guard let selection else {
            app.tvMetadata.clearSelection(siteKey: entry.siteKey, itemID: entry.item.id)
            message = "恢复自动匹配，正在重新获取资料"
            return
        }
        loading = true
        if let details = await TMDBService.fetchDetails(selection: selection, season: TMDBService.seasonHint(from: entry.item.title) ?? 1) {
            app.tvMetadata.importDetails(details, item: entry.item, siteKey: entry.siteKey, manualSelection: true)
            message = "已匹配 TMDB：\(details.title)，海报墙已同步更新"
        } else {
            loading = false
            message = "TMDB 没有返回详情，请检查网络后重试"
        }
    }

    private func save() {
        app.tvMetadata.updateOverride(siteKey: entry.siteKey, itemID: entry.item.id) { value in
            value.posterURL = posterURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : posterURL.trimmingCharacters(in: .whitespacesAndNewlines)
            value.backdropURL = backdropURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : backdropURL.trimmingCharacters(in: .whitespacesAndNewlines)
            value.title = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : title.trimmingCharacters(in: .whitespacesAndNewlines)
            value.overview = overview.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : overview.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        message = "已保存自定义资料，并同步到海报墙"
    }
}


struct TVTMDBSearchSheet: View {
    let initialQuery: String
    let current: TMDBSelection?
    let onSelect: (TMDBSelection?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [TMDBSearchResult] = []
    @State private var isSearching = false
    @State private var message: String?

    var body: some View {
        ZStack {
            TVAmbientBackground(style: .settings).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("匹配 TMDB")
                            .font(.system(size: 38, weight: .bold))
                            .foregroundStyle(Color.thText)
                        Text("选择正确的影片后，海报、评分、简介和剧集信息会一起更新。")
                            .font(.system(size: 19))
                            .foregroundStyle(Color.thSecondary)
                    }
                    Spacer()
                    Button("关闭") { dismiss() }.buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                }
                HStack(spacing: 12) {
                    TextField("输入片名重新搜索", text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 24))
                        .padding(.horizontal, 18)
                        .frame(height: 58)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .onSubmit { Task { await search() } }
                    Button("搜索") { Task { await search() } }
                        .buttonStyle(TVGlassButtonStyle(prominent: true)).focusEffectDisabled()
                        .disabled(isSearching || query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button("恢复自动匹配") {
                        onSelect(nil)
                        dismiss()
                    }
                    .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                }
                if let message {
                    Text(message)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Color.thSecondary)
                }
                if isSearching {
                    TVSpinnerRow(text: "正在搜索 TMDB…")
                        .frame(maxWidth: .infinity, minHeight: 240)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(spacing: 12) {
                            ForEach(results) { result in
                                Button {
                                    onSelect(TMDBSelection(id: result.id, mediaType: result.mediaType))
                                    dismiss()
                                } label: {
                                    HStack(alignment: .top, spacing: 18) {
                                        TMDBImageView(urlString: result.posterURL, contentMode: .fill, accentPlaceholder: true)
                                            .frame(width: 92, height: 138)
                                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                        VStack(alignment: .leading, spacing: 7) {
                                            HStack(spacing: 10) {
                                                Text(result.title)
                                                    .font(.system(size: 26, weight: .bold))
                                                    .foregroundStyle(Color.thText)
                                                    .lineLimit(2)
                                                InfoBadge(text: result.typeLabel, color: result.mediaType == "tv" ? .thAccent : .thBlue)
                                                if current?.id == result.id {
                                                    InfoBadge(text: "当前匹配", color: .thGreen)
                                                }
                                            }
                                            if let original = result.originalTitle, original != result.title {
                                                Text(original)
                                                    .font(.system(size: 17))
                                                    .foregroundStyle(Color.thSecondary)
                                                    .lineLimit(1)
                                            }
                                            if let year = result.year {
                                                Text(year)
                                                    .font(.system(size: 17, weight: .semibold))
                                                    .foregroundStyle(Color.thAccent)
                                            }
                                            if let overview = result.overview, !overview.isEmpty {
                                                Text(overview)
                                                    .font(.system(size: 17))
                                                    .foregroundStyle(Color.thSecondary)
                                                    .lineLimit(2)
                                            }
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .padding(16)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .tvGlassCard(radius: 20)
                                }
                                .buttonStyle(TVCardButtonStyle(radius: 20, scale: 1.02)).focusEffectDisabled()
                            }
                        }
                        .padding(.bottom, 30)
                    }
                    .frame(minHeight: 260)
                }
            }
            .padding(.horizontal, 40)
            .padding(.vertical, 32)
        }
        .preferredColorScheme(.dark)
        .task {
            query = initialQuery
            await search()
        }
    }

    @MainActor
    private func search() async {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return }
        isSearching = true
        message = nil
        defer { isSearching = false }
        results = await TMDBService.search(query: keyword)
        if results.isEmpty {
            message = TMDBService.hasAPIKey ? "没有找到匹配，换一个片名试试" : "还没有配置 TMDB API Key"
        }
    }
}
