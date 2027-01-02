import SwiftUI

/// Full, focusable list page for one home category shelf. Opened from the "更多" pill at the end of a row title.
struct TVShelfListView: View {
    let title: String
    let siteKey: String
    let category: MediaCategory?
    let posterOrigin: String?
    let onClose: () -> Void

    @Environment(AppModel.self) private var app
    @State private var items: [MediaItem]
    @State private var page: Int
    @State private var hasMore: Bool
    @State private var isLoadingMore = false
    @State private var loadError: String?
    @FocusState private var focus: Focus?

    private enum Focus: Hashable {
        case back
        case item(String)
        case more
    }

    init(
        title: String,
        siteKey: String,
        initialItems: [MediaItem],
        category: MediaCategory?,
        initialPage: Int,
        initialHasMore: Bool,
        posterOrigin: String?,
        onClose: @escaping () -> Void
    ) {
        self.title = title
        self.siteKey = siteKey
        self.category = category
        self.posterOrigin = posterOrigin
        self.onClose = onClose
        _items = State(initialValue: initialItems)
        _page = State(initialValue: initialPage)
        _hasMore = State(initialValue: initialHasMore)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            TVAmbientBackground().ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 20) {
                    Button {
                        onClose()
                    } label: {
                        Label("返回", systemImage: "chevron.left")
                    }
                    .buttonStyle(TVGlassButtonStyle())
                    .focused($focus, equals: .back)

                    Text(title)
                        .font(.system(size: 40, weight: .heavy))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text("\(items.count) 部")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(.white.opacity(0.62))
                    Spacer(minLength: 20)
                }
                .padding(.horizontal, 52)
                .padding(.top, 56)
                .padding(.bottom, 18)

                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 24, alignment: .top), count: 6), spacing: 58) {
                        ForEach(items) { item in
                            Button {
                                app.path.append(.detail(MediaRoute(siteKey: siteKey, item: item)))
                            } label: {
                                TVPosterCard(item: item, siteKey: siteKey)
                            }
                            .buttonStyle(TVBareStyle())
                            .focused($focus, equals: .item(item.id))
                        }
                    }
                    .padding(.horizontal, 52)
                    .padding(.top, 18)
                    .padding(.bottom, 34)

                    if hasMore, category != nil {
                        HStack {
                            Spacer()
                            Button {
                                Task { await loadMore() }
                            } label: {
                                if isLoadingMore {
                                    HStack(spacing: 10) {
                                        ProgressView().tint(.white)
                                        Text("正在加载…")
                                    }
                                } else {
                                    Text("加载更多")
                                }
                            }
                            .buttonStyle(TVGlassButtonStyle(prominent: true))
                            .focused($focus, equals: .more)
                            .disabled(isLoadingMore)
                            Spacer()
                        }
                        .padding(.bottom, 70)
                    } else {
                        Color.clear.frame(height: 70)
                    }

                    if let loadError {
                        Text(loadError)
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(Color.thRed)
                            .padding(.horizontal, 52)
                            .padding(.bottom, 60)
                    }
                }
                .scrollClipDisabled()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .focusEffectDisabled()
        .environment(\.posterOrigin, posterOrigin)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                if focus == nil {
                    focus = items.first.map { Focus.item($0.id) } ?? .back
                }
            }
        }
        .task {
            if items.isEmpty, hasMore, category != nil {
                await loadMore()
            }
        }
    }

    private var focusIsMore: Bool {
        if case .some(.more) = focus { return true }
        return false
    }

    @MainActor
    private func loadMore() async {
        guard !isLoadingMore, hasMore, let category else { return }
        guard let session = app.session else {
            loadError = "当前没有已连接的媒体库"
            return
        }
        let site = session.sites.first { $0.key == siteKey } ?? session.selectedSite
        guard let site else {
            loadError = "找不到条目所属的站点"
            return
        }
        isLoadingMore = true
        loadError = nil
        defer { isLoadingMore = false }
        do {
            let result = try await session.client.category(site: site, categoryID: category.id, page: page + 1, filters: [:])
            var seen = Set(items.map(\.id))
            let fresh = result.items.filter { seen.insert($0.id).inserted }
            items.append(contentsOf: fresh)
            page = result.page
            hasMore = result.hasMore
            app.tvMetadata.register(
                items: fresh,
                siteKey: site.key,
                siteName: site.name,
                category: category.name,
                libraryID: session.libraryID,
                libraryName: session.library.displayName
            )
            if focus == nil {
                focus = items.first.map { Focus.item($0.id) } ?? .back
            } else if !hasMore, focusIsMore {
                focus = items.last.map { Focus.item($0.id) } ?? .back
            }
        } catch {
            loadError = error.localizedDescription
        }
    }
}
