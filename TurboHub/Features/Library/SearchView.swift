import SwiftUI

struct SearchView: View {
    let session: ActiveSession

    @Environment(AppModel.self) private var app
    @State private var query = ""
    @State private var showSitePicker = false
    @FocusState private var searchFocused: Bool

    private let threeColumns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            AmbientBackground(style: .home)
                .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    topBar
                    titleBlock
                    searchBar
                    if session.selectedSite?.searchable == false {
                        unsupportedNotice
                    }
                    resultsArea
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 104)
            }
            .scrollDismissesKeyboard(.interactively)

            if showSitePicker {
                SourcePickerOverlay(
                    session: session,
                    isPresented: $showSitePicker,
                    onSelect: { site in
                        Task { await app.chooseSite(site) }
                        query = ""
                    },
                    onSettings: {
                        withAnimation(.easeOut(duration: 0.18)) { showSitePicker = false }
                        app.path.append(.settings)
                    },
                    onSearch: {
                        withAnimation(.easeOut(duration: 0.18)) { showSitePicker = false }
                    },
                    onAddLibrary: {
                        withAnimation(.easeOut(duration: 0.18)) { showSitePicker = false }
                        app.path.append(.libraries)
                    },
                    onRefresh: {
                        withAnimation(.easeOut(duration: 0.18)) { showSitePicker = false }
                        Task { await app.refreshActiveLibrary() }
                    }
                )
                .zIndex(10)
            }
        }
        .environment(\.posterOrigin, session.posterOrigin)
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.dark)
        .onAppear {
            if query.isEmpty, !session.submittedQuery.isEmpty {
                query = session.submittedQuery
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 380_000_000)
                if !session.hasSearched { searchFocused = true }
            }
        }
        .onChange(of: session.selectedSiteID) { _, _ in
            query = ""
        }
        .task(id: "\(session.selectedSiteID ?? "")|\(session.submittedQuery)|\(session.searchItems.count)|\(session.searchItems.last?.id ?? "")") {
            let siteKey = session.selectedSite?.key ?? ""
            guard !siteKey.isEmpty, !session.searchItems.isEmpty else { return }
            app.tvMetadata.register(
                items: session.searchItems,
                siteKey: siteKey,
                siteName: session.selectedSiteName,
                category: "搜索"
            )
        }
    }

    // MARK: - Header

    private var topBar: some View {
        HStack(spacing: 10) {
            BackCircleButton()
            Spacer()
            Button {
                searchFocused = false
                withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) { showSitePicker = true }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "folder.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.thAccent)
                    Text(session.selectedSiteName)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Color.thText)
                        .lineLimit(1)
                        .frame(maxWidth: 170)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color.thSecondary)
                }
                .padding(.horizontal, 13)
                .frame(height: 40)
                .glassPill(selected: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("切换搜索站点")
        }
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("搜索")
                .font(.thDisplay(34))
                .foregroundStyle(Color.thText)
            Text("在“\(session.selectedSiteName)”内查找片名或关键词。需要换站时，点右上角的站点名称。")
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
                        session.clearSearch()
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
                Text("搜索")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color(hex: 0x1D1408))
                    .padding(.horizontal, 18)
                    .frame(height: 48)
                    .background(
                        LinearGradient(colors: [Color(hex: 0xF3B75A), Color(hex: 0xE2952F)], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 15, style: .continuous)
                    )
            }
            .buttonStyle(.plain)
            .disabled(session.searchLoading || query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .opacity(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1)
        }
    }

    private var unsupportedNotice: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(Color.thAccent)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 4) {
                Text("当前站点没有开启搜索")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(Color.thText)
                Text("“\(session.selectedSiteName)”的配置里 searchable 为 false。切换到一个支持搜索的站点即可，例如带“分享”或“4K”的站点。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.thSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 18, tint: Color(hex: 0x2A1E16), tintOpacity: 0.62)
    }

    // MARK: - Results

    @ViewBuilder
    private var resultsArea: some View {
        if session.searchLoading {
            VStack(spacing: 13) {
                ProgressView().tint(Color.thAccent).scaleEffect(1.12)
                Text("正在搜索“\(session.submittedQuery)”…")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.thText.opacity(0.92))
                Text("由站点“\(session.selectedSiteName)”返回结果")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.thTertiary)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 60)
        } else if let error = session.searchError {
            ErrorNoticeCard(
                title: error.title,
                message: error.message,
                detail: error.detail,
                primaryTitle: "重试",
                primaryAction: { runSearch() },
                secondaryTitle: "切换站点",
                secondaryAction: { withAnimation { showSitePicker = true } }
            )
            .padding(.top, 4)
        } else if !session.hasSearched {
            VStack(spacing: 12) {
                ZStack {
                    Circle().fill(Color.thAccent.opacity(0.12))
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(Color.thAccent)
                }
                .frame(width: 62, height: 62)
                Text("输入关键词开始搜索")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Color.thText)
                Text("TurboHub 会直接调用当前站点的 /search 接口，只显示这个站点返回的结果。")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.thSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 48)
        } else if session.searchItems.isEmpty {
            VStack(spacing: 12) {
                ZStack {
                    Circle().fill(Color.white.opacity(0.06))
                    Image(systemName: "sparkle.magnifyingglass")
                        .font(.system(size: 24, weight: .medium))
                        .foregroundStyle(Color.thSecondary)
                }
                .frame(width: 62, height: 62)
                Text("没有找到“\(session.submittedQuery)”")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Color.thText)
                Text("可以换个更短的关键词，或者切换到其他站点再搜一次。")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.thSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18)
                Button {
                    withAnimation { showSitePicker = true }
                } label: {
                    Text("切换站点")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(Color(hex: 0x1D1408))
                        .padding(.horizontal, 20)
                        .frame(height: 42)
                        .background(Color.thAccent, in: Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 42)
        } else {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text("搜索结果")
                        .font(.system(size: 21, weight: .bold))
                        .foregroundStyle(Color.thText)
                    Spacer()
                    Text("\(session.searchTotal ?? session.searchItems.count) 部 · \(session.selectedSiteName)")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.thSecondary)
                        .lineLimit(1)
                }
                LazyVGrid(columns: threeColumns, spacing: 10) {
                    ForEach(session.searchItems) { item in
                        searchCard(item)
                    }
                }
                searchFooter
            }
            .padding(.top, 4)
        }
    }

    @ViewBuilder
    private func searchCard(_ item: MediaItem) -> some View {
        if item.isConfigCenterEntry {
            Button {
                if let url = session.websiteURL {
                    app.path.append(.webCenter(url))
                } else {
                    app.showBanner("这是源配置中心入口，但当前没有可用的本机 /website 地址", kind: .info)
                }
            } label: {
                PosterCard(item: item, large: false, siteKey: session.selectedSite?.key ?? "")
            }
            .buttonStyle(.plain)
        } else {
            NavigationLink(value: AppRoute.detail(MediaRoute(siteKey: session.selectedSite?.key ?? "", item: item))) {
                PosterCard(item: item, large: false, siteKey: session.selectedSite?.key ?? "")
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var searchFooter: some View {
        if session.searchPage < session.searchPageCount {
            VStack(spacing: 9) {
                if let error = session.searchLoadMoreError {
                    Text(error.localizedSummary)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.thRed)
                        .multilineTextAlignment(.center)
                }
                Button {
                    Task { await session.loadMoreSearch() }
                } label: {
                    HStack(spacing: 8) {
                        if session.searchLoadingMore {
                            ProgressView().tint(Color.thAccent).scaleEffect(0.85)
                        } else {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 12, weight: .bold))
                        }
                        Text(session.searchLoadingMore ? "正在加载…" : "加载更多")
                            .font(.system(size: 14.5, weight: .semibold))
                    }
                    .foregroundStyle(Color.thAccent)
                    .frame(maxWidth: 280)
                    .frame(height: 46)
                    .glassPill(selected: true)
                }
                .buttonStyle(.plain)
                .disabled(session.searchLoadingMore)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 6)
        } else if session.searchItems.count > 0 {
            Text("已显示全部 \(session.searchItems.count) 个结果")
                .font(.system(size: 12))
                .foregroundStyle(Color.thTertiary)
                .frame(maxWidth: .infinity)
                .padding(.top, 6)
        }
    }

    private func runSearch() {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty, !session.searchLoading else { return }
        searchFocused = false
        Task { await session.submitSearch(keyword) }
    }
}
