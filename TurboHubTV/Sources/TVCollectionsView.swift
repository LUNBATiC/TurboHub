import SwiftUI

struct TVCollectionPickerTarget: Identifiable {
    let id = UUID()
    let libraryID: UUID
    let libraryName: String
    let siteKey: String
    let siteName: String
    let item: MediaItem
    let posterURL: String?
    let posterOrigin: String?

    init(
        libraryID: UUID,
        libraryName: String,
        siteKey: String,
        siteName: String,
        item: MediaItem,
        posterURL: String? = nil,
        posterOrigin: String? = nil
    ) {
        self.libraryID = libraryID
        self.libraryName = libraryName
        self.siteKey = siteKey
        self.siteName = siteName
        self.item = item
        self.posterURL = posterURL
        self.posterOrigin = posterOrigin
    }
}

struct TVCollectionsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var showEditor = false

    private let twoColumns = [
        GridItem(.flexible(), spacing: 24),
        GridItem(.flexible(), spacing: 24)
    ]

    var body: some View {
        ZStack {
            TVAmbientBackground(style: .settings)
                .ignoresSafeArea()
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(spacing: 14) {
                        Button { dismiss() } label: {
                            Label("返回", systemImage: "chevron.left")
                        }
                        .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                        Spacer()
                        Button {
                            showEditor = true
                        } label: {
                            Label("新建片单", systemImage: "plus")
                        }
                        .buttonStyle(TVGlassButtonStyle(prominent: true)).focusEffectDisabled()
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("我的片单")
                            .font(.system(size: 44, weight: .bold))
                            .foregroundStyle(Color.thText)
                        Text("创建自定义片单合集，把想看的影片整理到一起；片单保存在本机并纳入云同步。")
                            .font(.system(size: 20))
                            .foregroundStyle(Color.thSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if app.collections.isEmpty {
                        emptyState
                    } else {
                        LazyVGrid(columns: twoColumns, spacing: 24) {
                            ForEach(app.collections) { collection in
                                collectionCard(collection)
                            }
                        }
                    }
                }
                .padding(.horizontal, 40)
                .padding(.vertical, 34)
                .padding(.bottom, 40)
            }
        }
        .preferredColorScheme(.dark)
        .environment(\.posterOrigin, app.session?.posterOrigin)
        .sheet(isPresented: $showEditor) {
            TVCollectionEditorView()
                .environment(app)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "rectangle.stack.badge.plus")
                .font(.system(size: 56, weight: .light))
                .foregroundStyle(Color.thAccent)
            Text("还没有片单")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(Color.thText)
            Text("可以从影片详情页、海报墙、聚合搜索结果和我的收藏里把影片加入指定片单。")
                .font(.system(size: 20))
                .foregroundStyle(Color.thSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 900)
            Button {
                showEditor = true
            } label: {
                Label("新建片单", systemImage: "plus")
            }
            .buttonStyle(TVGlassButtonStyle(prominent: true)).focusEffectDisabled()
        }
        .padding(34)
        .frame(maxWidth: .infinity)
        .tvGlassCard(radius: 26)
    }

    private func collectionCard(_ collection: MediaCollection) -> some View {
        Button {
            app.path.append(.collectionDetail(collection.id))
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                collectionCover(collection)
                    .frame(height: 220)
                    .clipped()
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        Text(collection.icon)
                            .font(.system(size: 30))
                        Text(collection.name)
                            .font(.system(size: 27, weight: .bold))
                            .foregroundStyle(Color.thText)
                            .lineLimit(1)
                    }
                    Text("\(collection.items.count) 部影片")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color.thAccent)
                    if let summary = collection.summary, !summary.isEmpty {
                        Text(summary)
                            .font(.system(size: 16))
                            .foregroundStyle(Color.thSecondary)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .background(
                LinearGradient(colors: [Color.white.opacity(0.10), Color.white.opacity(0.03)], startPoint: .topLeading, endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: 26, style: .continuous)
            )
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.36), Color.white.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.22), radius: 18, x: 0, y: 10)
        }
        .buttonStyle(TVCardButtonStyle(radius: 26, scale: 1.03)).focusEffectDisabled()
    }

    @ViewBuilder
    private func collectionCover(_ collection: MediaCollection) -> some View {
        if collection.items.isEmpty {
            ZStack {
                LinearGradient(colors: [Color(hex: 0x3A2A4A), Color(hex: 0x1B1624)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "rectangle.stack.fill")
                    .font(.system(size: 54, weight: .light))
                    .foregroundStyle(.white.opacity(0.22))
            }
        } else {
            GeometryReader { geometry in
                HStack(spacing: 1) {
                    ForEach(Array(collection.items.prefix(3))) { entry in
                        PosterImage(rawURL: entry.posterURL)
                            .frame(width: max(1, geometry.size.width / 3), height: geometry.size.height)
                            .clipped()
                            .environment(\.posterOrigin, entry.posterOrigin ?? app.session?.posterOrigin)
                    }
                }
            }
        }
    }
}

// MARK: - Detail

struct TVCollectionDetailView: View {
    let collectionID: UUID

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var showEditor = false
    @State private var showDeleteConfirm = false

    private var collection: MediaCollection? {
        app.collection(id: collectionID)
    }

    var body: some View {
        ZStack {
            PosterAmbientBackground(posterURL: heroCoverURL, style: .detail)
            if let collection {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 24) {
                        HStack(spacing: 14) {
                            Button { dismiss() } label: {
                                Label("返回", systemImage: "chevron.left")
                            }
                            .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                            Spacer()
                            Button {
                                showEditor = true
                            } label: {
                                Label("编辑片单", systemImage: "pencil")
                            }
                            .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                            Button {
                                showDeleteConfirm = true
                            } label: {
                                Label("删除片单", systemImage: "trash")
                            }
                            .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                        }

                        hero(collection)

                        if collection.items.isEmpty {
                            emptyItemsCard
                        } else {
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text("片单影片")
                                    .font(.system(size: 30, weight: .bold))
                                    .foregroundStyle(Color.thText)
                                Text("\(collection.items.count) 部")
                                    .font(.system(size: 18, weight: .medium))
                                    .foregroundStyle(Color.thSecondary)
                            }
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 210, maximum: 280), spacing: 24)], spacing: 28) {
                                ForEach(collection.items) { entry in
                                    collectionItemCard(entry)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 40)
                    .padding(.vertical, 30)
                    .padding(.bottom, 40)
                }
            } else {
                VStack(spacing: 14) {
                    Image(systemName: "rectangle.stack")
                        .font(.system(size: 46, weight: .light))
                        .foregroundStyle(Color.thSecondary)
                    Text("片单不存在")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(Color.thText)
                    Text("这个片单可能已经被删除。")
                        .font(.system(size: 20))
                        .foregroundStyle(Color.thSecondary)
                }
            }
        }
        .preferredColorScheme(.dark)
        .environment(\.posterOrigin, app.session?.posterOrigin)
        .sheet(isPresented: $showEditor) {
            if let collection {
                TVCollectionEditorView(editing: collection)
                    .environment(app)
            }
        }
        .confirmationDialog("删除这个片单？", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("删除「\(collection?.name ?? "片单")」", role: .destructive) {
                app.deleteCollection(id: collectionID)
                dismiss()
            }
            Button("取消", role: .cancel) { }
        } message: {
            Text("片单内的条目记录会一起移除，不会删除媒体库与站点内容。")
        }
    }

    private var heroCoverURL: String? {
        guard let first = collection?.items.first else { return nil }
        if let poster = first.posterURL, !poster.isEmpty { return poster }
        return app.tvMetadata.posterURL(for: first.mediaItem, siteKey: first.siteKey)
    }

    private func hero(_ collection: MediaCollection) -> some View {
        ZStack(alignment: .bottomLeading) {
            if let cover = heroCoverURL {
                PosterImage(rawURL: cover)
                    .frame(maxWidth: .infinity)
                    .frame(height: 360)
                    .clipped()
                    .blur(radius: 16)
                    .scaleEffect(1.08)
                    .opacity(0.78)
                    .environment(\.posterOrigin, collection.items.first?.posterOrigin ?? app.session?.posterOrigin)
            } else {
                LinearGradient(colors: [Color(hex: 0x3A2A4A), Color(hex: 0x1B1624)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .frame(height: 360)
            }
            LinearGradient(
                colors: [Color.black.opacity(0.10), Color(hex: 0x0D0B12).opacity(0.42), Color(hex: 0x0D0B12).opacity(0.82)],
                startPoint: .top,
                endPoint: .bottom
            )
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Text(collection.icon)
                        .font(.system(size: 52))
                    Text(collection.name)
                        .font(.system(size: 46, weight: .heavy))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                }
                if let summary = collection.summary, !summary.isEmpty {
                    Text(summary)
                        .font(.system(size: 21))
                        .foregroundStyle(.white.opacity(0.84))
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("\(collection.items.count) 部影片")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(Color.thAccent)
            }
            .padding(.horizontal, 34)
            .padding(.bottom, 26)
        }
        .frame(height: 360)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(
                    LinearGradient(colors: [Color.white.opacity(0.36), Color.white.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 1
                )
        )
        .shadow(color: .black.opacity(0.24), radius: 20, x: 0, y: 10)
    }

    private var emptyItemsCard: some View {
        VStack(spacing: 16) {
            Image(systemName: "rectangle.stack.badge.plus")
                .font(.system(size: 54, weight: .light))
                .foregroundStyle(Color.thAccent)
            Text("片单还是空的")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(Color.thText)
            Text("可以在影片详情页、海报墙、聚合搜索结果或我的收藏里把影片加入这个片单。")
                .font(.system(size: 20))
                .foregroundStyle(Color.thSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 860)
        }
        .padding(34)
        .frame(maxWidth: .infinity)
        .tvGlassCard(radius: 26)
    }

    private func collectionItemCard(_ entry: MediaCollectionItem) -> some View {
        VStack(spacing: 12) {
            Button {
                Task { await app.openCollectionItem(entry) }
            } label: {
                TVPosterCard(item: entry.mediaItem, siteKey: entry.siteKey)
                    .environment(\.posterOrigin, entry.posterOrigin ?? app.session?.posterOrigin)
            }
            .buttonStyle(TVCardButtonStyle(radius: 24, scale: 1.055)).focusEffectDisabled()

            HStack {
                Button("移除") {
                    app.removeCollectionItem(collectionID: collectionID, entryID: entry.id)
                }
                .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                Spacer(minLength: 0)
            }
        }
    }
}

// MARK: - Editor

struct TVCollectionEditorView: View {
    let editing: MediaCollection?

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var icon: String
    @State private var summary: String

    private let presetIcons = ["🎬", "📺", "🍿", "⭐️", "❤️", "🔥", "🌙", "🎭", "🧭", "🎞️", "📚", "✨"]

    init(editing: MediaCollection? = nil) {
        self.editing = editing
        _name = State(initialValue: editing?.name ?? "")
        _icon = State(initialValue: editing?.icon ?? "🎬")
        _summary = State(initialValue: editing?.summary ?? "")
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ZStack {
            TVAmbientBackground(style: .settings)
                .ignoresSafeArea()
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    HStack {
                        Text(editing == nil ? "新建片单" : "编辑片单")
                            .font(.system(size: 40, weight: .bold))
                            .foregroundStyle(Color.thText)
                        Spacer()
                        Button("关闭") { dismiss() }
                            .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                    }

                    VStack(alignment: .leading, spacing: 18) {
                        HStack(spacing: 14) {
                            TextField("🎬", text: $icon)
                                .textFieldStyle(.plain)
                                .font(.system(size: 34))
                                .multilineTextAlignment(.center)
                                .frame(width: 96, height: 64)
                                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .onChange(of: icon) { _, value in
                                    if value.count > 8 { icon = String(value.prefix(8)) }
                                }
                            TextField("片单名称（必填）", text: $name)
                                .textFieldStyle(.plain)
                                .font(.system(size: 24))
                                .padding(.horizontal, 18)
                                .frame(height: 64)
                                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(presetIcons, id: \.self) { emoji in
                                    Button {
                                        icon = emoji
                                    } label: {
                                        Text(emoji)
                                            .font(.system(size: 30))
                                            .frame(width: 68, height: 60)
                                            .background(icon == emoji ? Color.thAccent.opacity(0.2) : Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                                    .strokeBorder(icon == emoji ? Color.thAccent.opacity(0.85) : Color.white.opacity(0.08), lineWidth: 0.8)
                                            )
                                    }
                                    .buttonStyle(TVCardButtonStyle(radius: 16, scale: 1.05)).focusEffectDisabled()
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        TextField("简介（可选）", text: $summary, axis: .vertical)
                            .textFieldStyle(.plain)
                            .font(.system(size: 22))
                            .lineLimit(2...4)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 14)
                            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .padding(24)
                    .tvGlassCard(radius: 26)

                    HStack(spacing: 14) {
                        Button {
                            if let editing {
                                _ = app.updateCollection(id: editing.id, name: name, icon: icon, summary: summary)
                            } else {
                                _ = app.createCollection(name: name, icon: icon, summary: summary)
                            }
                            dismiss()
                        } label: {
                            Label(editing == nil ? "创建片单" : "保存修改", systemImage: "checkmark")
                        }
                        .buttonStyle(TVGlassButtonStyle(prominent: true)).focusEffectDisabled()
                        .disabled(trimmedName.isEmpty)
                        .opacity(trimmedName.isEmpty ? 0.5 : 1)
                        Spacer()
                    }
                }
                .padding(.horizontal, 40)
                .padding(.vertical, 34)
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Picker

struct TVCollectionPickerView: View {
    let target: TVCollectionPickerTarget

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    private let twoColumns = [
        GridItem(.flexible(), spacing: 18),
        GridItem(.flexible(), spacing: 18)
    ]

    var body: some View {
        ZStack {
            TVAmbientBackground(style: .settings)
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("加入片单")
                            .font(.system(size: 40, weight: .bold))
                            .foregroundStyle(Color.thText)
                        Text(target.item.title)
                            .font(.system(size: 21, weight: .medium))
                            .foregroundStyle(Color.thSecondary)
                            .lineLimit(2)
                    }
                    Spacer()
                    Button("完成") { dismiss() }
                        .buttonStyle(TVGlassButtonStyle(prominent: true)).focusEffectDisabled()
                }

                if app.collections.isEmpty {
                    VStack(spacing: 16) {
                        Image(systemName: "rectangle.stack.badge.plus")
                            .font(.system(size: 52, weight: .light))
                            .foregroundStyle(Color.thAccent)
                        Text("还没有片单")
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(Color.thText)
                        Text("先到“设置 → 我的片单”新建一个片单，再把这部影片放进去。")
                            .font(.system(size: 20))
                            .foregroundStyle(Color.thSecondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 820)
                        Button {
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                                app.path.append(.collections)
                            }
                        } label: {
                            Label("去我的片单", systemImage: "rectangle.stack")
                        }
                        .buttonStyle(TVGlassButtonStyle(prominent: true)).focusEffectDisabled()
                    }
                    .frame(maxWidth: .infinity, minHeight: 360)
                    .tvGlassCard(radius: 26)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVGrid(columns: twoColumns, spacing: 18) {
                            ForEach(app.collections) { collection in
                                collectionRow(collection)
                            }
                        }
                        .padding(.bottom, 30)
                    }
                    Text("点选片单即可加入；再次点选会把这部影片从该片单移出。")
                        .font(.system(size: 17))
                        .foregroundStyle(Color.thTertiary)
                }
            }
            .padding(.horizontal, 40)
            .padding(.vertical, 32)
        }
        .preferredColorScheme(.dark)
    }

    private func collectionRow(_ collection: MediaCollection) -> some View {
        let contains = app.isInCollection(
            collectionID: collection.id,
            libraryID: target.libraryID,
            siteKey: target.siteKey,
            itemID: target.item.id
        )
        return Button {
            let entry = app.makeCollectionItem(
                item: target.item,
                libraryID: target.libraryID,
                libraryName: target.libraryName,
                siteKey: target.siteKey,
                siteName: target.siteName,
                posterURL: target.posterURL,
                posterOrigin: target.posterOrigin
            )
            _ = app.toggleCollectionItem(collectionID: collection.id, entry: entry)
        } label: {
            HStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.white.opacity(0.07))
                    Text(collection.icon)
                        .font(.system(size: 32))
                }
                .frame(width: 66, height: 66)
                VStack(alignment: .leading, spacing: 5) {
                    Text(collection.name)
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(Color.thText)
                        .lineLimit(1)
                    Text("\(collection.items.count) 部影片" + (collection.summary.map { " · \($0)" } ?? ""))
                        .font(.system(size: 16))
                        .foregroundStyle(Color.thSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: contains ? "checkmark.circle.fill" : "plus.circle")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(contains ? Color.thAccent : Color.thSecondary)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .tvGlassCard(radius: 22, tint: Color(hex: 0x1A1824), tintOpacity: 0.66)
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(contains ? Color.thAccent.opacity(0.55) : Color.clear, lineWidth: 0.9)
                    .allowsHitTesting(false)
            )
        }
        .buttonStyle(TVCardButtonStyle(radius: 22, scale: 1.03)).focusEffectDisabled()
    }
}
