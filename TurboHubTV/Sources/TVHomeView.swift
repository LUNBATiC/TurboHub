import SwiftUI

struct TVHomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(TVCompanionServer.self) private var companion
    @State private var showSitePicker = false
    @State private var showPairing = false

    var body: some View {
        ZStack {
            AmbientBackground(style: .home)
                .ignoresSafeArea()

            if let session = app.session, app.activationError == nil {
                browseContent(session: session)
                    .environment(\.posterOrigin, session.posterOrigin)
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
                            .buttonStyle(.borderedProminent)
                        Button("打开配对页") {
                            companion.refreshPairingAddress()
                            showPairing = true
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(.horizontal, 100)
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
        .sheet(isPresented: $showSitePicker) {
            if let session = app.session {
                TVSitePickerSheet(session: session)
                    .environment(app)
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
                .padding(.horizontal, 66)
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
                            .buttonStyle(.borderedProminent)
                        Button("刷新") { Task { await app.refreshActiveLibrary() } }
                            .buttonStyle(.bordered)
                    }
                }
                Spacer()
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 20) {
                        if let categories = session.home?.categories, !categories.isEmpty {
                            categoryBar(session: session, categories: categories)
                        }
                        posterGrid(session: session)
                    }
                    .padding(.horizontal, 66)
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
                showSitePicker = true
            } label: {
                Label("切换站点", systemImage: "square.stack.3d.up.fill")
            }
            .buttonStyle(.bordered)

            Button {
                app.path.append(.search)
            } label: {
                Label("搜索", systemImage: "magnifyingglass")
            }
            .buttonStyle(.bordered)

            Button {
                showPairing = true
            } label: {
                Label("手机配置", systemImage: "qrcode")
            }
            .buttonStyle(.bordered)

            Button {
                Task { await app.refreshActiveLibrary() }
            } label: {
                Label("刷新", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)

            Button {
                app.path.append(.settings)
            } label: {
                Label("设置", systemImage: "gearshape.fill")
            }
            .buttonStyle(.bordered)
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
                            .padding(.horizontal, 18)
                            .padding(.vertical, 9)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(selected ? Color.thAccent : Color.white.opacity(0.12))
                    .foregroundStyle(selected ? Color(hex: 0x1D1408) : Color.thText)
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
                        PosterCard(item: item, large: true)
                    }
                    .buttonStyle(.card)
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
                    .buttonStyle(.borderedProminent)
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
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            AmbientBackground(style: .settings)
                .ignoresSafeArea()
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
                    Button("关闭") { dismiss() }
                        .buttonStyle(.bordered)
                }
                ScrollView(showsIndicators: false) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 340, maximum: 520), spacing: 16)], spacing: 16) {
                        ForEach(session.sites) { site in
                            Button {
                                Task {
                                    await app.chooseSite(site)
                                    dismiss()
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
                            }
                            .buttonStyle(.card)
                        }
                    }
                    .padding(.bottom, 30)
                }
            }
            .padding(.horizontal, 60)
            .padding(.vertical, 34)
        }
        .preferredColorScheme(.dark)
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
                        .buttonStyle(.bordered)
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
                .padding(.horizontal, 66)

                HStack(spacing: 12) {
                    TextField("输入片名关键词", text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 23))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .onSubmit { submit() }
                    Button("搜索") { submit() }
                        .buttonStyle(.borderedProminent)
                        .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.horizontal, 66)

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
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 280), spacing: 26)], spacing: 28) {
                                    ForEach(session.searchItems) { item in
                                        Button {
                                            app.path.append(.detail(MediaRoute(siteKey: session.selectedSite?.key ?? "", item: item)))
                                        } label: {
                                            PosterCard(item: item, large: true)
                                        }
                                        .buttonStyle(.card)
                                    }
                                }
                                if session.searchPage < session.searchPageCount {
                                    HStack {
                                        Spacer()
                                        Button(session.searchLoadingMore ? "正在加载…" : "加载更多") {
                                            Task { await session.loadMoreSearch() }
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .disabled(session.searchLoadingMore)
                                        Spacer()
                                    }
                                }
                            }
                            .padding(.horizontal, 66)
                            .padding(.bottom, 50)
                        }
                        .environment(\.posterOrigin, session.posterOrigin)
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
