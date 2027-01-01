import SwiftUI

// MARK: - Settings

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var showAddLibrary = false

    var body: some View {
        ZStack {
            AmbientBackground(style: .settings)
                .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        BackCircleButton()
                        Spacer()
                    }
                    .padding(.top, 4)

                    ScreenTitle(title: "设置")

                    runtimeBanner

                    VStack(alignment: .leading, spacing: 9) {
                        SectionCaption(title: "观看体验")
                        SettingsCard {
                            SettingsRow(
                                icon: "slider.horizontal.3",
                                title: "首页布局",
                                subtitle: "调整首页横向分区的显示顺序与隐藏状态",
                                trailingText: "\(app.visibleHomeSectionCount)/\(app.homeLayout.count) 个分区"
                            ) { app.path.append(.homeLayout) }
                            RowDivider()
                            SettingsRow(
                                icon: "play.rectangle.on.rectangle",
                                title: "外部播放器",
                                subtitle: "Infuse、SenPlayer 交接、本机代理与进度回调"
                            ) { app.path.append(.externalPlayers) }
                            RowDivider()
                            SettingsRow(
                                icon: "bookmark.fill",
                                title: "我的收藏与追剧",
                                subtitle: "收藏整部影片/线路/剧集，查看外部播放器回传的进度与已看完状态",
                                trailingText: "\(app.favoritesForActiveLibrary.count) 收藏 · \(app.sortedHistoryForActiveLibrary().count) 记录"
                            ) { app.path.append(.history) }
                            RowDivider()
                            SettingsRow(
                                icon: "rectangle.stack.fill",
                                title: "我的片单",
                                subtitle: "创建自定义片单合集，从详情、海报墙、搜索与收藏加入影片",
                                trailingText: "\(app.collections.count) 个片单"
                            ) { app.path.append(.collections) }
                        }
                    }

                    VStack(alignment: .leading, spacing: 9) {
                        SectionCaption(title: "影片元数据")
                        SettingsCard {
                            SettingsRow(
                                icon: "text.below.photo.fill",
                                title: "TMDB 元数据",
                                subtitle: "中文片名、标题 Logo、背景图与演职员；填写密钥后详情页可手动匹配",
                                trailingText: TMDBService.hasAPIKey ? "已配置" : "未配置"
                            ) { app.path.append(.metadata) }
                            RowDivider()
                            SettingsRow(
                                icon: "rectangle.grid.3x2.fill",
                                title: "海报墙",
                                subtitle: "独立浏览已收录影片，按分类、年份与备注筛选；支持 3/4/5 列密度",
                                trailingText: "\(app.tvMetadata.wallCount) 部"
                            ) { app.path.append(.posterWall) }
                        }
                    }

                    VStack(alignment: .leading, spacing: 9) {
                        SectionCaption(title: "网盘账号")
                        SettingsCard {
                            SettingsRow(
                                icon: "arrow.triangle.2.circlepath.icloud",
                                title: "云同步",
                                subtitle: "邮箱登录后把来源、观看记录、自定义海报与网盘凭据备份到云端",
                                trailingText: app.cloudSync.isLoggedIn ? "已登录" : "未登录"
                            ) { app.path.append(.cloudSync) }
                            RowDivider()
                            SettingsRow(
                                icon: "key.horizontal.fill",
                                title: "网盘账号中心",
                                subtitle: "扫码或 Cookie 登录夸克、UC、百度、115 等，自动同步到所有猫源"
                            ) { app.path.append(.cloudAccounts) }
                        }
                    }

                    VStack(alignment: .leading, spacing: 9) {
                        SectionCaption(title: "片库与同步")
                        SettingsCard {
                            SettingsRow(
                                icon: "film.stack",
                                title: "媒体库",
                                subtitle: "添加、编辑和发现 Open 服务与猫源订阅",
                                trailingText: "\(app.libraries.count) 个"
                            ) { app.path.append(.libraries) }
                            RowDivider()
                            SettingsRow(
                                icon: "plus.rectangle.on.folder",
                                title: "添加媒体库",
                                subtitle: "粘贴链接自动识别，或从文件本地上传"
                            ) { showAddLibrary = true }
                        }
                    }

                    VStack(alignment: .leading, spacing: 9) {
                        SectionCaption(title: "进阶与支持")
                        SettingsCard {
                            SettingsRow(
                                icon: "doc.text.magnifyingglass",
                                title: "诊断日志",
                                subtitle: "连接步骤、超时、校验与脚本运行记录",
                                trailingText: app.diagnostics.isEmpty ? nil : "\(app.diagnostics.count) 条"
                            ) { app.path.append(.diagnostics) }
                            RowDivider()
                            SettingsRow(
                                icon: "info.circle",
                                title: "关于 TurboHub",
                                subtitle: "版本、架构边界与使用帮助"
                            ) { app.path.append(.about) }
                        }
                    }

                    Text("TurboHub 不提供片源、不内置播放内核。请只添加你信任并有权访问的来源。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.thTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                        .padding(.top, 2)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 40)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.dark)
        .fullScreenCover(isPresented: $showAddLibrary) {
            ConnectLibraryView(context: .sheet)
                .environment(app)
        }
    }

    private var runtimeBanner: some View {
        Button {
            app.path.append(.about)
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(Color.thAccent.opacity(0.18))
                    Image(systemName: "shippingbox.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(Color(hex: 0xF2B65C))
                }
                .frame(width: 50, height: 50)
                VStack(alignment: .leading, spacing: 4) {
                    Text("TurboHub 本机脚本运行时")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Color(hex: 0xF2B65C))
                    Text(NodeHostClient.isRuntimeBundled ? "Node 26 · 无 JIT · 仅在确认信任后运行猫源脚本" : "未检测到 node_main.mjs，请检查应用构建资源")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.86))
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.45))
            }
            .padding(.horizontal, 16)
            .frame(height: 92)
            .background(
                ZStack {
                    LinearGradient(colors: [Color(hex: 0x2B1C0E), Color(hex: 0x151013), Color(hex: 0x10131A)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Circle()
                        .fill(Color(hex: 0xC98B32).opacity(0.36))
                        .frame(width: 150, height: 150)
                        .blur(radius: 34)
                        .offset(x: 120, y: -8)
                    Circle()
                        .fill(Color(hex: 0x6F4A1E).opacity(0.34))
                        .frame(width: 100, height: 100)
                        .blur(radius: 26)
                        .offset(x: 58, y: 34)
                }
                .clipShape(RoundedRectangle(cornerRadius: 23, style: .continuous))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 23, style: .continuous)
                    .strokeBorder(Color(hex: 0xF2B65C).opacity(0.22), lineWidth: 0.8)
            )
            .shadow(color: .black.opacity(0.28), radius: 16, x: 0, y: 10)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Libraries list

private struct EditingLibrary: Identifiable {
    let id: UUID
}

struct LibrariesView: View {
    @Environment(AppModel.self) private var app
    @State private var showAddLibrary = false
    @State private var editingLibrary: EditingLibrary?

    var body: some View {
        ZStack {
            AmbientBackground(style: .settings)
                .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        BackCircleButton()
                        Spacer()
                        GlassCircleButton(systemName: "plus", size: 42) {
                            showAddLibrary = true
                        }
                        .accessibilityLabel("添加媒体库")
                    }
                    .padding(.top, 4)

                    ScreenTitle(title: "媒体库", subtitle: "选择一个来源连接，或添加新的 Open 服务与猫源订阅")

                    if app.libraries.isEmpty {
                        emptyCard
                    } else {
                        ForEach(app.libraries) { library in
                            libraryCard(library)
                        }
                    }

                    Text("媒体库会在下次打开应用时自动连接上次使用的来源；猫源脚本只有在你确认指纹后才会运行。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.thTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                        .padding(.top, 2)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 36)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.dark)
        .fullScreenCover(isPresented: $showAddLibrary) {
            ConnectLibraryView(context: .sheet)
                .environment(app)
        }
        .sheet(item: $editingLibrary) { item in
            SourceSettingsView(libraryID: item.id)
                .environment(app)
        }
    }

    private var emptyCard: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 10) {
                Image(systemName: "film.stack")
                    .foregroundStyle(Color.thAccent)
                Text("还没有媒体库")
                    .font(.thHeadline(17))
                    .foregroundStyle(Color.thText)
            }
            Text("可以粘贴 CatPaw 的 index.js.md5 / dist.zip 地址，或填写 Open 服务的 /config 地址；也支持从文件本地上传。")
                .font(.system(size: 13.5))
                .foregroundStyle(Color.thSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                showAddLibrary = true
            } label: {
                Text("添加媒体库")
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

    private func libraryCard(_ library: MediaLibrary) -> some View {
        let isActive = app.activeLibraryID == library.id
        let isConnected = app.session?.libraryID == library.id && app.activationError == nil
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                app.path.removeAll()
                Task { await app.activateLibrary(id: library.id) }
            } label: {
                HStack(alignment: .top, spacing: 13) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(.ultraThinMaterial)
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8)
                        Text(library.emoji)
                            .font(.system(size: 28))
                    }
                    .frame(width: 56, height: 56)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 7) {
                            Text(library.displayName)
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(Color.thText)
                                .lineLimit(1)
                            if isActive {
                                InfoBadge(text: isConnected ? "当前 · 已连接" : "当前", color: isConnected ? .thGreen : .thAccent)
                            }
                        }
                        Text("\(library.kindLabel) · \(library.hostLabel)")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(Color.thSecondary)
                            .lineLimit(1)
                        Text(detailLine(library))
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color.thTertiary)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.thTertiary)
                        .padding(.top, 18)
                }
                .padding(14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Divider().overlay(Color.white.opacity(0.08)).padding(.leading, 84)

            HStack(spacing: 0) {
                Button {
                    editingLibrary = EditingLibrary(id: library.id)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("源设置")
                            .font(.system(size: 13.5, weight: .semibold))
                    }
                    .foregroundStyle(Color.thAccent)
                    .frame(maxWidth: .infinity)
                    .frame(height: 42)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Divider().frame(height: 18).overlay(Color.white.opacity(0.10))

                Button {
                    app.path.removeAll()
                    Task { await app.activateLibrary(id: library.id) }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text(isActive && isConnected ? "重新连接" : "连接")
                            .font(.system(size: 13.5, weight: .semibold))
                    }
                    .foregroundStyle(Color.thText)
                    .frame(maxWidth: .infinity)
                    .frame(height: 42)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 6)
        }
        .glassCard(radius: 23, tint: isActive ? Color(hex: 0x231C16) : Color(hex: 0x18151D), tintOpacity: 0.72)
        .overlay(
            RoundedRectangle(cornerRadius: 23, style: .continuous)
                .strokeBorder(isActive ? Color.thAccent.opacity(0.34) : Color.clear, lineWidth: 1)
                .allowsHitTesting(false)
        )
    }

    private func detailLine(_ library: MediaLibrary) -> String {
        switch library.kind {
        case .openService:
            let count = library.config?.videoSites.count ?? 0
            let hostPath = URL(string: library.endpoint?.configURL ?? "")?.path ?? "/config"
            return "\(count) 个视频站点 · \(hostPath)"
        case .catPaw:
            if let script = library.script {
                let md5 = script.checksumVerified ? "MD5 已验证" : (script.checksumProvided ? "已读取 MD5" : "未提供 MD5")
                let source = library.isLocalImport ? "本地上传" : "远程订阅"
                let sites = library.config?.videoSites.count ?? 0
                let siteText = sites > 0 ? " · \(sites) 个站点" : ""
                return "\(source) · \(md5) · SHA-256 \(script.scriptSHA256.prefix(10))…\(siteText)"
            }
            return "CatPaw 订阅"
        }
    }
}

// MARK: - Source settings

struct SourceSettingsView: View {
    let libraryID: UUID

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var didLoad = false
    @State private var manualName = ""
    @State private var manualEmoji = ""
    @State private var preferMetadata = true

    @State private var isInspecting = false
    @State private var steps: [InspectionStep] = []
    @State private var failure: SourceFailure?
    @State private var pendingTrust: TrustPayload?
    @State private var showDeleteConfirm = false

    private let quickEmojis = ["🎬", "📺", "🍿", "🐱", "🎞️", "🌙", "🔥", "🧭"]

    private var library: MediaLibrary? {
        app.libraries.first { $0.id == libraryID }
    }

    private var previewIdentity: LibraryIdentity {
        guard let library else {
            return LibraryIdentity(name: "媒体库", emoji: "🎬", usedLibraryMetadata: false)
        }
        return LibraryNameResolver.resolve(
            manualName: manualName,
            manualEmoji: manualEmoji,
            preferMetadata: preferMetadata,
            metadata: library.metadata ?? library.config?.metadata,
            fallbackName: library.isLocalImport ? "本地猫源" : library.hostLabel
        )
    }

    var body: some View {
        ZStack {
            AmbientBackground(style: .settings)
                .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 17) {
                    HStack {
                        GlassCircleButton(systemName: "chevron.left", size: 42) { dismiss() }
                        Spacer()
                    }
                    .padding(.top, 6)

                    if let library {
                        header(library)
                        displayCard(library)
                        sourceInfoCard(library)
                        actionsCard(library)
                        diagnosticsSection
                    } else {
                        ScreenTitle(title: "媒体库不存在", subtitle: "它可能已经被删除")
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 40)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            guard !didLoad, let library else { return }
            didLoad = true
            manualName = library.manualName ?? ""
            manualEmoji = library.manualEmoji ?? ""
            preferMetadata = library.preferLibraryMetadata
        }
        .sheet(item: $pendingTrust) { payload in
            TrustSheet(
                payload: payload,
                onTrust: {
                    pendingTrust = nil
                    Task { await applyInspection(payload.inspection) }
                },
                onCancel: { pendingTrust = nil }
            )
        }
        .confirmationDialog("删除这个媒体库？", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("删除“\(library?.displayName ?? "")”", role: .destructive) {
                let id = libraryID
                dismiss()
                Task { await app.deleteLibrary(id: id) }
            }
            Button("取消", role: .cancel) { }
        } message: {
            Text("会同时删除本地保存的脚本、该媒体库的观看记录和连接信息。")
        }
    }

    @ViewBuilder
    private func header(_ library: MediaLibrary) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("源设置")
                .font(.thCaption(13))
                .foregroundStyle(Color.thAccent)
                .fontWeight(.semibold)
            Text("\(library.emoji) \(library.displayName)")
                .font(.thDisplay(30))
                .foregroundStyle(Color.thText)
                .fixedSize(horizontal: false, vertical: true)
            Text("\(library.kindLabel) · \(library.hostLabel)")
                .font(.thBody(13.5))
                .foregroundStyle(Color.thSecondary)
        }
        .padding(.horizontal, 4)
    }

    private func displayCard(_ library: MediaLibrary) -> some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("显示名称与图标")
                .font(.thHeadline(16))
                .foregroundStyle(Color.thText)

            HStack(spacing: 9) {
                TextField("🎬", text: $manualEmoji)
                    .font(.system(size: 22))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Color.thText)
                    .frame(width: 54, height: 46)
                    .background(Color.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 0.8))
                    .onChange(of: manualEmoji) { _, newValue in
                        if newValue.count > 8 { manualEmoji = String(newValue.prefix(8)) }
                    }
                TextField("可选简称", text: $manualName)
                    .font(.system(size: 15))
                    .foregroundStyle(Color.thText)
                    .padding(.horizontal, 13)
                    .frame(height: 46)
                    .background(Color.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 0.8))
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(quickEmojis, id: \.self) { item in
                        Button { manualEmoji = item } label: {
                            Text(item)
                                .font(.system(size: 17))
                                .frame(width: 34, height: 32)
                                .background(manualEmoji == item ? Color.thAccent.opacity(0.22) : Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(manualEmoji == item ? Color.thAccent.opacity(0.8) : Color.white.opacity(0.08), lineWidth: 0.7))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Color.thAccent)
                    .frame(width: 24)
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 3) {
                    Text("优先使用媒体库元数据")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(Color.thText)
                    Text("开启后，如果来源返回自己的名称或图标，会覆盖这里填写的简称与图标。")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.thSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 6)
                Toggle("", isOn: $preferMetadata)
                    .labelsHidden()
                    .tint(Color.thAccent)
            }
            .padding(13)
            .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 15, style: .continuous))

            HStack(spacing: 8) {
                Image(systemName: "eye")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.thAccent)
                Text("当前预览：\(previewIdentity.emoji) \(previewIdentity.name)" + (previewIdentity.usedLibraryMetadata ? " · 正在使用媒体库元数据" : ""))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Color.thSecondary)
                    .lineLimit(2)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 2)

            PrimaryAmberButton(title: "保存显示设置", systemImage: "checkmark") {
                app.updateLibrarySettings(
                    id: libraryID,
                    manualName: manualName,
                    manualEmoji: manualEmoji,
                    preferMetadata: preferMetadata
                )
                app.showBanner("显示设置已保存", kind: .success)
                dismiss()
            }
        }
        .padding(17)
        .glassCard(radius: 24)
    }

    private func sourceInfoCard(_ library: MediaLibrary) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("来源信息")
                .font(.thHeadline(16))
                .foregroundStyle(Color.thText)
                .padding(.horizontal, 16)
                .padding(.top, 15)
                .padding(.bottom, 8)

            infoRow("类型", library.kindLabel)
            RowDivider()
            if library.kind == .openService {
                infoRow("服务基址", library.endpoint?.baseURL ?? "—", mono: true)
                RowDivider()
                infoRow("配置地址", library.endpoint?.configURL ?? "—", mono: true)
                RowDivider()
                infoRow("站点数量", "\(library.config?.videoSites.count ?? 0) 个视频站点")
                if let metadata = library.metadata ?? library.config?.metadata, !metadata.isEmpty {
                    RowDivider()
                    infoRow("媒体库元数据", [metadata.name, metadata.emoji].compactMap { $0 }.joined(separator: " "))
                }
            } else if let script = library.script {
                infoRow("来源地址", library.inputURL ?? (library.isLocalImport ? "本地上传" : "—"), mono: library.inputURL != nil)
                RowDivider()
                infoRow("主脚本", "\(script.scriptEntryName ?? "index.js") · \(bytes(script.scriptBytes))")
                RowDivider()
                infoRow("MD5 校验", md5Text(script), mono: true)
                RowDivider()
                infoRow("实际 MD5", script.actualMD5, mono: true)
                RowDivider()
                infoRow("SHA-256 指纹", script.scriptSHA256, mono: true)
                if let configSHA = script.configSHA256 {
                    RowDivider()
                    infoRow("配置 SHA-256", configSHA, mono: true)
                }
                RowDivider()
                infoRow("已确认信任", formattedDate(script.trustedAt))
                RowDivider()
                infoRow("站点数量", "\(library.config?.videoSites.count ?? 0) 个视频站点")
            }
            if let last = library.lastConnectedAt {
                RowDivider()
                infoRow("上次连接", formattedDate(last))
            }
        }
        .glassCard(radius: 22)
    }

    @ViewBuilder
    private func actionsCard(_ library: MediaLibrary) -> some View {
        VStack(spacing: 0) {
            if library.kind == .catPaw && !library.isLocalImport {
                SettingsRow(
                    icon: "arrow.triangle.2.circlepath",
                    title: "重新校验并更新脚本",
                    subtitle: "重新读取 MD5 与 index.js；指纹变化时会再次请求你确认",
                    iconColor: .thAccent,
                    showChevron: false
                ) {
                    Task { await recheckAndUpdate(library) }
                }
                .disabled(isInspecting)
                RowDivider()
            }

            if library.kind == .catPaw, app.session?.libraryID == library.id, let url = app.session?.websiteURL {
                SettingsRow(
                    icon: "slider.horizontal.3",
                    title: "打开源设置中心",
                    subtitle: "登录网盘账号（如夸克、115、百度）或调整源配置",
                    iconColor: .thAccent,
                    showChevron: false
                ) {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        app.path.append(.webCenter(url))
                    }
                }
                RowDivider()
            }

            SettingsRow(
                icon: "trash",
                title: "删除这个媒体库",
                subtitle: "同时移除本地脚本与这个媒体库的观看记录",
                iconColor: .thRed,
                showChevron: false
            ) {
                showDeleteConfirm = true
            }
        }
        .glassCard(radius: 22)
    }

    private var diagnosticsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            if isInspecting {
                HStack(spacing: 10) {
                    ProgressView().tint(Color.thAccent).scaleEffect(0.9)
                    Text("正在重新校验脚本并连接…")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(Color.thText)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassCard(radius: 18, tint: Color(hex: 0x1F1820), tintOpacity: 0.68)
            }
            if !steps.isEmpty {
                InspectionStepsCard(steps: steps, title: "更新诊断")
            }
            if let failure, !isInspecting {
                ErrorNoticeCard(
                    title: failure.title,
                    message: failure.message,
                    detail: failure.detail,
                    primaryTitle: library?.kind == .catPaw && !(library?.isLocalImport ?? true) ? "重新检测" : "关闭",
                    primaryAction: {
                        if let library, library.kind == .catPaw, !library.isLocalImport {
                            Task { await recheckAndUpdate(library) }
                        } else {
                            self.failure = nil
                        }
                    },
                    secondaryTitle: "清空诊断",
                    secondaryAction: {
                        self.failure = nil
                        self.steps = []
                    }
                )
            }
        }
        .padding(.top, 2)
    }

    // MARK: - Helpers

    private func infoRow(_ title: String, _ value: String, mono: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.thSecondary)
                .frame(width: 86, alignment: .leading)
            Text(value)
                .font(.system(size: mono ? 11.5 : 13.5, weight: mono ? .regular : .medium, design: mono ? .monospaced : .default))
                .foregroundStyle(Color.thText)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
    }

    private func md5Text(_ script: ScriptApproval) -> String {
        if script.checksumVerified, let expected = script.expectedMD5 {
            return "一致 · \(expected)"
        }
        if script.checksumProvided, let expected = script.expectedMD5 {
            return "已读取 · \(expected)"
        }
        return "未提供（仅记录 SHA-256 指纹）"
    }

    private func bytes(_ count: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(count), countStyle: .file)
    }

    private func formattedDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日 HH:mm"
        return formatter.string(from: date)
    }

    @MainActor
    private func recheckAndUpdate(_ library: MediaLibrary) async {
        guard !isInspecting else { return }
        let target = library.script?.checksumURL ?? library.script?.sourceURL ?? library.inputURL ?? ""
        guard !target.isEmpty else {
            failure = SourceFailure.invalidInput("这个媒体库没有可重新检测的远程地址")
            return
        }
        isInspecting = true
        failure = nil
        steps = [InspectionStep(title: "重新读取校验值并校验 index.js", state: .running)]
        let inspection = await app.inspectCatPaw(rawInput: target)
        steps = inspection.steps
        if let inspectionFailure = inspection.failure {
            failure = inspectionFailure
            isInspecting = false
            return
        }
        guard let package = inspection.package else {
            failure = SourceFailure(kind: .decoding, title: "重新检测没有通过", message: "没有生成可验证的脚本包", retryable: true)
            isInspecting = false
            return
        }
        if package.approval.scriptSHA256 == library.script?.scriptSHA256 {
            // Identical bytes to a script the user already trusted: apply without asking again.
            await applyInspection(inspection)
        } else {
            isInspecting = false
            pendingTrust = TrustPayload(inspection: inspection, isReplacement: true, libraryID: libraryID)
        }
    }

    @MainActor
    private func applyInspection(_ inspection: CatPawInspection) async {
        guard let package = inspection.package else { return }
        isInspecting = true
        failure = nil
        steps = inspection.steps + [InspectionStep(title: "保存并重新连接", state: .running)]
        let started = Date()
        do {
            let updated = try await app.replaceCatPawBundle(libraryID: libraryID, inspection: inspection)
            let elapsed = Int(Date().timeIntervalSince(started) * 1000)
            steps[steps.count - 1] = .success("保存并重新连接", detail: "\(updated.config?.videoSites.count ?? 0) 个站点 · SHA-256 \(package.approval.scriptSHA256.prefix(16))…", durationMs: elapsed)
            isInspecting = false
            app.showBanner("脚本已更新并重新连接", kind: .success)
        } catch {
            let failure = (error as? SourceFailure) ?? SourceFailure(kind: .script, title: "更新脚本失败", message: error.readableMessage, retryable: true)
            self.failure = failure
            steps[steps.count - 1] = .failure("保存并重新连接", detail: failure.localizedSummary + (failure.detail.map { "\n\($0)" } ?? ""), durationMs: Int(Date().timeIntervalSince(started) * 1000))
            isInspecting = false
        }
    }
}
