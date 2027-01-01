import SwiftUI

struct CollectionsView: View {
    @Environment(AppModel.self) private var app
    @State private var showEditor = false

    private let twoColumns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        ZStack {
            AmbientBackground(style: .home)
                .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 15) {
                    HStack {
                        BackCircleButton()
                        Spacer()
                        GlassCircleButton(systemName: "plus", size: 44) {
                            showEditor = true
                        }
                        .accessibilityLabel("新建片单")
                    }
                    .padding(.top, 4)

                    ScreenTitle(
                        title: "我的片单",
                        subtitle: "创建自定义片单合集，把想看的影片整理到一起；片单保存在本机并纳入云同步。"
                    )

                    if app.collections.isEmpty {
                        emptyCard
                    } else {
                        HStack {
                            Text("\(app.collections.count) 个片单")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Color.thSecondary)
                            Spacer()
                            Text("点入片单可编辑或移除影片")
                                .font(.system(size: 11.5))
                                .foregroundStyle(Color.thTertiary)
                        }
                        LazyVGrid(columns: twoColumns, spacing: 12) {
                            ForEach(app.collections) { collection in
                                collectionCard(collection)
                            }
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 104)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.dark)
        .environment(\.posterOrigin, app.session?.posterOrigin)
        .sheet(isPresented: $showEditor) {
            CollectionEditorView()
                .environment(app)
        }
    }

    private var emptyCard: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(Color.thAccent.opacity(0.14))
                    Image(systemName: "rectangle.stack.badge.plus")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color.thAccent)
                }
                .frame(width: 42, height: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text("还没有片单")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Color.thText)
                    Text("创建一个片单合集，把想看的影片放进来")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color.thSecondary)
                }
            }
            Text("可以从影片详情页、海报墙、聚合搜索结果和我的收藏里把影片加入指定片单，片单里以海报网格展示并支持随时移除。")
                .font(.system(size: 13.5))
                .foregroundStyle(Color.thSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                showEditor = true
            } label: {
                Text("新建片单")
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(Color(hex: 0x1D1408))
                    .padding(.horizontal, 18)
                    .frame(height: 42)
                    .background(Color.thAccent, in: Capsule(style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 22)
    }

    private func collectionCard(_ collection: MediaCollection) -> some View {
        Button {
            app.path.append(.collectionDetail(collection.id))
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                collectionCover(collection)
                    .frame(height: 118)
                    .clipped()
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(collection.icon)
                            .font(.system(size: 19))
                        Text(collection.name)
                            .font(.system(size: 15.5, weight: .bold))
                            .foregroundStyle(Color.thText)
                            .lineLimit(1)
                    }
                    Text("\(collection.items.count) 部影片")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.thAccent)
                    if let summary = collection.summary, !summary.isEmpty {
                        Text(summary)
                            .font(.system(size: 11))
                            .foregroundStyle(Color.thSecondary)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color(hex: 0x1A1722))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8)
            )
            .shadow(color: .black.opacity(0.30), radius: 12, x: 0, y: 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func collectionCover(_ collection: MediaCollection) -> some View {
        if collection.items.isEmpty {
            ZStack {
                LinearGradient(colors: [Color(hex: 0x3A2A4A), Color(hex: 0x1B1624)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "rectangle.stack.fill")
                    .font(.system(size: 30, weight: .light))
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

// MARK: - Collection detail

struct CollectionDetailView: View {
    let collectionID: UUID

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var showEditor = false
    @State private var showDeleteConfirm = false

    private let threeColumns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    private var collection: MediaCollection? {
        app.collection(id: collectionID)
    }

    var body: some View {
        ZStack(alignment: .top) {
            AmbientBackground(style: .detail)
                .ignoresSafeArea()

            if let collection {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        hero(collection)
                        VStack(alignment: .leading, spacing: 15) {
                            if collection.items.isEmpty {
                                emptyItemsCard
                            } else {
                                HStack(alignment: .firstTextBaseline) {
                                    Text("片单影片")
                                        .font(.system(size: 21, weight: .bold))
                                        .foregroundStyle(Color.thText)
                                    Text("\(collection.items.count) 部")
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(Color.thSecondary)
                                    Spacer()
                                    Text("点右上角可移除")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(Color.thTertiary)
                                }
                                LazyVGrid(columns: threeColumns, spacing: 12) {
                                    ForEach(collection.items) { entry in
                                        collectionItemCard(entry)
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 18)
                        .padding(.top, 16)
                        .padding(.bottom, 42)
                    }
                }
                .ignoresSafeArea(edges: .top)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "rectangle.stack")
                        .font(.system(size: 34, weight: .light))
                        .foregroundStyle(Color.thSecondary)
                    Text("片单不存在")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Color.thText)
                    Text("这个片单可能已经被删除。")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.thSecondary)
                }
            }

            topBar
        }
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.dark)
        .environment(\.posterOrigin, app.session?.posterOrigin)
        .sheet(isPresented: $showEditor) {
            if let collection {
                CollectionEditorView(editing: collection)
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

    private var topBar: some View {
        HStack {
            BackCircleButton()
            Spacer()
            if let collection {
                Menu {
                    Button {
                        showEditor = true
                    } label: {
                        Label("编辑片单", systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        showDeleteConfirm = true
                    } label: {
                        Label("删除片单", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color.thText)
                        .frame(width: 44, height: 44)
                        .background(.ultraThinMaterial, in: Circle())
                        .background(Color.white.opacity(0.06), in: Circle())
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.8))
                        .shadow(color: .black.opacity(0.22), radius: 8, x: 0, y: 4)
                }
                .accessibilityLabel("片单操作：编辑或删除")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }

    private func hero(_ collection: MediaCollection) -> some View {
        ZStack(alignment: .bottomLeading) {
            GeometryReader { geometry in
                if let cover = heroCoverURL(collection) {
                    PosterImage(rawURL: cover)
                        .frame(width: geometry.size.width, height: 320)
                        .clipped()
                        .blur(radius: 18)
                        .scaleEffect(1.12)
                        .opacity(0.75)
                        .environment(\.posterOrigin, collection.items.first?.posterOrigin ?? app.session?.posterOrigin)
                } else {
                    LinearGradient(colors: [Color(hex: 0x3A2A4A), Color(hex: 0x1B1624)], startPoint: .topLeading, endPoint: .bottomTrailing)
                }
            }
            LinearGradient(
                colors: [Color.black.opacity(0.16), Color(hex: 0x0D0B12).opacity(0.58), Color(hex: 0x0D0B12).opacity(0.96)],
                startPoint: .top,
                endPoint: .bottom
            )
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 9) {
                    Text(collection.icon)
                        .font(.system(size: 30))
                    Text(collection.name)
                        .font(.system(size: 27, weight: .heavy))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                }
                if let summary = collection.summary, !summary.isEmpty {
                    Text(summary)
                        .font(.system(size: 13.5))
                        .foregroundStyle(.white.opacity(0.84))
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("\(collection.items.count) 部影片 · 更新于 \(relativeTime(collection.updatedAt))")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.thAccent)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 18)
        }
        .frame(height: 300)
        .clipped()
    }

    private func heroCoverURL(_ collection: MediaCollection) -> String? {
        guard let first = collection.items.first else { return nil }
        if let poster = first.posterURL, !poster.isEmpty { return poster }
        return app.tvMetadata.posterURL(for: first.mediaItem, siteKey: first.siteKey)
    }

    private var emptyItemsCard: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle().fill(Color.thAccent.opacity(0.14))
                Image(systemName: "rectangle.stack.badge.plus")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(Color.thAccent)
            }
            .frame(width: 64, height: 64)
            Text("片单还是空的")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Color.thText)
            Text("可以在影片详情页、海报墙、聚合搜索结果或我的收藏里点“加入片单”，把影片放进这个片单。")
                .font(.system(size: 13))
                .foregroundStyle(Color.thSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 34)
        .glassCard(radius: 22)
    }

    private func collectionItemCard(_ entry: MediaCollectionItem) -> some View {
        ZStack(alignment: .topTrailing) {
            Button {
                Task { await app.openCollectionItem(entry) }
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Color.clear
                        .aspectRatio(0.68, contentMode: .fit)
                        .overlay(PosterImage(rawURL: entry.posterURL))
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 0.7))
                    Text(entry.itemTitle)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.thText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    if let meta = itemMeta(entry) {
                        Text(meta)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Color.thSecondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    app.removeCollectionItem(collectionID: collectionID, entryID: entry.id)
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(Color.black.opacity(0.68), in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.6))
            }
            .buttonStyle(.plain)
            .padding(5)
            .accessibilityLabel("从片单移除")
        }
        .environment(\.posterOrigin, entry.posterOrigin ?? app.session?.posterOrigin)
    }

    private func itemMeta(_ entry: MediaCollectionItem) -> String? {
        let parts = [entry.year, entry.remarks, entry.siteName].compactMap { value -> String? in
            guard let value, !value.isEmpty else { return nil }
            return value
        }
        return parts.isEmpty ? nil : parts.prefix(2).joined(separator: " · ")
    }

    private func relativeTime(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}

// MARK: - Collection editor

struct CollectionEditorView: View {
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
            AmbientBackground(style: .plain)
                .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 15) {
                    Capsule()
                        .fill(Color.white.opacity(0.22))
                        .frame(width: 38, height: 5)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)

                    HStack {
                        Text(editing == nil ? "新建片单" : "编辑片单")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(Color.thText)
                        Spacer()
                        Button {
                            dismiss()
                        } label: {
                            Text("关闭")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Color.thSecondary)
                                .padding(.horizontal, 12)
                                .frame(height: 34)
                                .glassPill(selected: false)
                        }
                        .buttonStyle(.plain)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Text("名称与图标")
                            .font(.system(size: 15.5, weight: .bold))
                            .foregroundStyle(Color.thText)
                        HStack(spacing: 8) {
                            TextField("🎬", text: $icon)
                                .font(.system(size: 24))
                                .multilineTextAlignment(.center)
                                .foregroundStyle(Color.thText)
                                .frame(width: 56, height: 48)
                                .background(Color.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8))
                                .onChange(of: icon) { _, value in
                                    if value.count > 8 { icon = String(value.prefix(8)) }
                                }
                            TextField("片单名称（必填）", text: $name)
                                .font(.system(size: 15))
                                .foregroundStyle(Color.thText)
                                .padding(.horizontal, 13)
                                .frame(height: 48)
                                .background(Color.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8))
                        }
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 7) {
                                ForEach(presetIcons, id: \.self) { emoji in
                                    Button {
                                        icon = emoji
                                    } label: {
                                        Text(emoji)
                                            .font(.system(size: 19))
                                            .frame(width: 38, height: 36)
                                            .background(icon == emoji ? Color.thAccent.opacity(0.22) : Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                                            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(icon == emoji ? Color.thAccent.opacity(0.85) : Color.white.opacity(0.08), lineWidth: 0.7))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        TextField("简介（可选）", text: $summary, axis: .vertical)
                            .font(.system(size: 14))
                            .foregroundStyle(Color.thText)
                            .lineLimit(2...4)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 11)
                            .background(Color.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8))
                    }
                    .padding(15)
                    .glassCard(radius: 22)

                    PrimaryAmberButton(
                        title: editing == nil ? "创建片单" : "保存修改",
                        systemImage: "checkmark",
                        isEnabled: !trimmedName.isEmpty
                    ) {
                        if let editing {
                            _ = app.updateCollection(id: editing.id, name: name, icon: icon, summary: summary)
                        } else {
                            _ = app.createCollection(name: name, icon: icon, summary: summary)
                        }
                        dismiss()
                    }

                    Text("片单只保存在本机与你的云同步备份里，不会上传到其他服务。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.thTertiary)
                        .padding(.horizontal, 4)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 30)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
    }
}
