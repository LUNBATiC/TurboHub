import SwiftUI

struct TVSettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(TVCompanionServer.self) private var companion
    @Environment(\.dismiss) private var dismiss
    @State private var showPairing = false

    var body: some View {
        ZStack {
            TVAmbientBackground(style: .settings)
                .ignoresSafeArea()
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 24) {
                    HStack {
                        Button {
                            dismiss()
                        } label: {
                            Label("返回", systemImage: "chevron.left")
                        }
                        .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                        Spacer()
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("设置")
                            .font(.system(size: 46, weight: .bold))
                            .foregroundStyle(Color.thText)
                        Text("版本 \(TVAppInfo.versionText) · Apple TV 版设置。来源与 Cookie 输入建议使用手机扫码完成。")
                            .font(.system(size: 21))
                            .foregroundStyle(Color.thSecondary)
                    }

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 20), GridItem(.flexible(), spacing: 20)], spacing: 20) {
                        settingsTile(icon: "square.stack.3d.up.fill", title: "媒体库与来源", subtitle: librarySummary, emphasized: false) {
                            app.path.append(.libraries)
                        }
                        settingsTile(icon: "qrcode", title: "手机扫码配置", subtitle: "在手机上添加来源、登录网盘、填写 TMDB", emphasized: true) {
                            companion.refreshPairingAddress()
                            showPairing = true
                        }
                        settingsTile(icon: "key.horizontal.fill", title: "网盘账号", subtitle: "扫码或 Cookie 登录，所有猫源共用", emphasized: false) {
                            app.path.append(.cloudAccounts)
                        }
                        settingsTile(icon: "arrow.triangle.2.circlepath.icloud", title: "云同步", subtitle: app.cloudSync.isLoggedIn ? "已登录 \(app.cloudSync.email ?? "")" : "邮箱登录后备份来源、观看记录、海报与网盘凭据", emphasized: true) {
                            app.path.append(.cloudSync)
                        }
                        settingsTile(icon: "text.below.photo.fill", title: "影片元数据", subtitle: TMDBService.hasAPIKey ? "TMDB 已配置" : "TMDB 未配置", emphasized: false) {
                            app.path.append(.metadata)
                        }
                        settingsTile(icon: "rectangle.grid.3x2.fill", title: "海报墙", subtitle: "\(app.tvMetadata.wallCount) 部已收录 · 自定义与 TMDB 海报", emphasized: false) {
                            app.path.append(.posterWall)
                        }
                        settingsTile(icon: "play.tv.fill", title: "外部播放器", subtitle: "Infuse / SenPlayer / Rex", emphasized: false) {
                            app.path.append(.externalPlayers)
                        }
                        settingsTile(icon: "slider.horizontal.3", title: "首页布局", subtitle: "\(app.visibleHomeSectionCount)/\(app.homeLayout.count) 个分区显示 · 调整顺序与隐藏", emphasized: false) {
                            app.path.append(.homeLayout)
                        }
                        settingsTile(icon: "rectangle.stack.fill", title: "我的片单", subtitle: "\(app.collections.count) 个片单 · 创建合集并整理影片", emphasized: false) {
                            app.path.append(.collections)
                        }
                        settingsTile(icon: "bookmark.fill", title: "我的收藏与追剧", subtitle: "\(app.favoritesForActiveLibrary.count) 个收藏 · \(app.sortedHistoryForActiveLibrary().count) 条观看记录", emphasized: false) {
                            app.path.append(.history)
                        }
                        settingsTile(icon: "doc.text.magnifyingglass", title: "诊断日志", subtitle: "\(app.diagnostics.count) 条记录", emphasized: false) {
                            app.path.append(.diagnostics)
                        }
                        settingsTile(icon: "info.circle.fill", title: "关于 TurboHub", subtitle: "架构、隐私与协议说明", emphasized: false) {
                            app.path.append(.about)
                        }
                    }
                }
                .padding(.horizontal, 40)
                .padding(.vertical, 34)
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showPairing) {
            TVPairingSheet()
                .environment(companion)
        }
    }

    private var librarySummary: String {
        if let active = app.activeLibrary {
            "\(app.libraries.count) 个来源 · 当前 \(active.displayName)"
        } else {
            "\(app.libraries.count) 个来源"
        }
    }

    private func settingsTile(icon: String, title: String, subtitle: String, emphasized: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: icon)
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(emphasized ? Color.thAccent : Color.thText)
                    .frame(width: 44)
                VStack(alignment: .leading, spacing: 5) {
                    Text(title)
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(Color.thText)
                    Text(subtitle)
                        .font(.system(size: 16))
                        .foregroundStyle(Color.thSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.thTertiary)
            }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .tvGlassCard(radius: 26, tint: Color(hex: 0x231C30), tintOpacity: 0.62)
        }
        .buttonStyle(TVCardButtonStyle(radius: 26, scale: 1.025)).focusEffectDisabled()
    }
}

// MARK: - Sources

struct TVSourcesView: View {
    @Environment(AppModel.self) private var app
    @Environment(TVCompanionServer.self) private var companion
    @Environment(\.dismiss) private var dismiss
    @State private var showPairing = false
    @State private var pendingDeleteID: UUID?

    var body: some View {
        ZStack {
            TVAmbientBackground(style: .settings)
                .ignoresSafeArea()
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    HStack {
                        Button { dismiss() } label: {
                            Label("返回", systemImage: "chevron.left")
                        }
                        .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                        Spacer()
                        Button {
                            companion.refreshPairingAddress()
                            showPairing = true
                        } label: {
                            Label("手机扫码添加来源", systemImage: "qrcode")
                        }
                        .buttonStyle(TVGlassButtonStyle(prominent: true)).focusEffectDisabled()
                    }
                    Text("媒体库与来源")
                        .font(.system(size: 44, weight: .bold))
                        .foregroundStyle(Color.thText)
                    Text("在手机上添加猫源或 Open 服务，并确认脚本指纹；这里可以切换、刷新或删除已有来源。")
                        .font(.system(size: 21))
                        .foregroundStyle(Color.thSecondary)

                    HStack(alignment: .top, spacing: 34) {
                        VStack(spacing: 16) {
                            ForEach(app.libraries) { library in
                                sourceCard(library)
                            }
                            if app.libraries.isEmpty {
                                Text("还没有来源，请用手机扫码添加")
                                    .font(.system(size: 21, weight: .semibold))
                                    .foregroundStyle(Color.thSecondary)
                                    .padding(30)
                                    .frame(maxWidth: .infinity)
                                    .tvGlassCard(radius: 24)
                            }
                        }
                        .frame(maxWidth: .infinity)

                        VStack(spacing: 12) {
                            TVPairingPanel(side: 250)
                            Text("手机配对页可添加、编辑、切换与删除来源")
                                .font(.system(size: 16))
                                .foregroundStyle(Color.thSecondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(22)
                        .frame(width: 360)
                        .tvGlassCard(radius: 26)
                    }
                }
                .padding(.horizontal, 40)
                .padding(.vertical, 34)
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showPairing) {
            TVPairingSheet()
                .environment(companion)
        }
    }

    private func sourceCard(_ library: MediaLibrary) -> some View {
        let active = app.activeLibraryID == library.id
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Text(library.emoji)
                    .font(.system(size: 30))
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(library.displayName)
                            .font(.system(size: 24, weight: .bold))
                            .foregroundStyle(Color.thText)
                            .lineLimit(1)
                        InfoBadge(text: library.kindLabel, color: library.kind == .catPaw ? .thAccent : .thBlue)
                        if active {
                            InfoBadge(text: "当前", color: .thGreen)
                        }
                    }
                    Text(library.hostLabel)
                        .font(.system(size: 16))
                        .foregroundStyle(Color.thSecondary)
                        .lineLimit(1)
                }
                Spacer()
            }
            if let script = library.script {
                Text("SHA-256 \(script.scriptSHA256.prefix(24))…")
                    .font(.system(size: 14, design: .monospaced))
                    .foregroundStyle(Color.thTertiary)
                    .lineLimit(1)
            }
            HStack(spacing: 12) {
                if !active {
                    Button("设为当前") {
                        Task { await app.activateLibrary(id: library.id) }
                    }
                    .buttonStyle(TVGlassButtonStyle(prominent: true)).focusEffectDisabled()
                }
                if active {
                    Button("刷新") {
                        Task { await app.refreshActiveLibrary() }
                    }
                    .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                }
                Button(pendingDeleteID == library.id ? "再按一次确认删除" : "删除") {
                    if pendingDeleteID == library.id {
                        pendingDeleteID = nil
                        Task { await app.deleteLibrary(id: library.id) }
                    } else {
                        pendingDeleteID = library.id
                    }
                }
                .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .tvGlassCard(radius: 22)
    }
}

// MARK: - Cloud accounts

struct TVCloudAccountsView: View {
    @Environment(AppModel.self) private var app
    @Environment(TVCompanionServer.self) private var companion
    @Environment(\.dismiss) private var dismiss
    @State private var credentials: JSONValue?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var unsupportedMessage: String?
    @State private var busyProvider: TVCloudProvider?
    @State private var showPairing = false

    private var runtimeLibrary: MediaLibrary? { app.cloudRuntimeLibrary() }
    private var configuredCount: Int {
        guard let credentials else { return 0 }
        return TVCloudProvider.allCases.filter { $0.isConfigured(in: credentials) }.count
    }

    var body: some View {
        ZStack {
            TVAmbientBackground(style: .settings)
                .ignoresSafeArea()
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    HStack {
                        Button { dismiss() } label: {
                            Label("返回", systemImage: "chevron.left")
                        }
                        .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                        Spacer()
                        Button {
                            Task { await reload() }
                        } label: {
                            Label("刷新状态", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                        Button {
                            companion.refreshPairingAddress()
                            showPairing = true
                        } label: {
                            Label("手机填写 Cookie", systemImage: "qrcode")
                        }
                        .buttonStyle(TVGlassButtonStyle(prominent: true)).focusEffectDisabled()
                    }
                    Text("网盘账号")
                        .font(.system(size: 44, weight: .bold))
                        .foregroundStyle(Color.thText)
                    Text("扫码登录或用手机填写 Cookie，一次登录即可同步到所有猫源。凭据只保存在 Apple TV 本机。")
                        .font(.system(size: 21))
                        .foregroundStyle(Color.thSecondary)

                    pinnedSourceCard

                    if runtimeLibrary == nil {
                        Text("先添加一个猫源订阅，才能借用它的配置中心登录网盘。")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(Color.thSecondary)
                            .padding(26)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .tvGlassCard(radius: 24)
                    } else if isLoading, credentials == nil {
                        TVSpinnerRow(text: "正在读取网盘登录状态…")
                    } else if let errorMessage, credentials == nil {
                        TVFailureCard(
                            failure: SourceFailure(kind: .runtime, title: "读取网盘登录状态失败", message: errorMessage, retryable: true),
                            retry: { Task { await reload() } }
                        )
                    } else if let unsupportedMessage, credentials == nil {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("这个猫源没有提供账号接口")
                                .font(.system(size: 26, weight: .bold))
                                .foregroundStyle(Color.thText)
                            Text(unsupportedMessage)
                                .font(.system(size: 20))
                                .foregroundStyle(Color.thSecondary)
                            Text("可以在手机上打开源设置中心用它自己的网页登录，或切换支持账号接口的猫源。")
                                .font(.system(size: 18))
                                .foregroundStyle(Color.thSecondary)
                        }
                        .padding(24)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .tvGlassCard(radius: 24)
                    } else if let credentials {
                        Text("已登录 \(configuredCount) / \(TVCloudProvider.allCases.count) 个主要网盘")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(Color.thSecondary)
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 18), GridItem(.flexible(), spacing: 18)], spacing: 18) {
                            ForEach(TVCloudProvider.allCases) { provider in
                                providerCard(provider, data: credentials)
                            }
                        }
                    }
                }
                .padding(.horizontal, 40)
                .padding(.vertical, 34)
            }
        }
        .preferredColorScheme(.dark)
        .task { await reload() }
        .sheet(isPresented: $showPairing) {
            TVPairingSheet()
                .environment(companion)
        }
    }

    private var pinnedSourceCard: some View {
        let catPawLibraries = app.libraries.filter { $0.kind == .catPaw }
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("网盘登录使用的猫源")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(Color.thText)
                Spacer()
                Text("固定后始终使用它的账号登录接口，不随首页站点切换")
                    .font(.system(size: 15))
                    .foregroundStyle(Color.thSecondary)
            }
            if catPawLibraries.isEmpty {
                Text("还没有猫源。先在手机配对页添加 9280 猫源或其它猫源，再回来固定登录源。")
                    .font(.system(size: 18))
                    .foregroundStyle(Color.thSecondary)
            } else {
                ForEach(catPawLibraries) { library in
                    let pinned = app.pinnedCloudLibraryID == library.id
                    HStack(spacing: 14) {
                        Image(systemName: pinned ? "pin.fill" : "pin")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(pinned ? Color.thAccent : Color.thSecondary)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(library.displayName)
                                .font(.system(size: 21, weight: .semibold))
                                .foregroundStyle(Color.thText)
                            Text(library.hostLabel)
                                .font(.system(size: 14, design: .monospaced))
                                .foregroundStyle(Color.thTertiary)
                                .lineLimit(1)
                        }
                        Spacer()
                        if pinned { InfoBadge(text: "已固定", color: .thGreen) }
                        Button(pinned ? "取消固定" : "固定为登录源") {
                            app.setPinnedCloudLibrary(pinned ? nil : library.id)
                        }
                        .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                    }
                    .padding(14)
                    .background(
                        TVGlassSurface(shape: RoundedRectangle(cornerRadius: TVGlassStyle.radius, style: .continuous))
                    )
                }
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .tvGlassCard(radius: 24)
    }

    private func providerCard(_ provider: TVCloudProvider, data: JSONValue) -> some View {
        let configured = provider.isConfigured(in: data)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: provider.symbol)
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(configured ? Color.thAccent : Color.thSecondary)
                    .frame(width: 34)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(provider.title)
                            .font(.system(size: 23, weight: .bold))
                            .foregroundStyle(Color.thText)
                        InfoBadge(text: configured ? "已登录" : "未登录", color: configured ? .thGreen : .thSecondary)
                    }
                    Text(provider.hint)
                        .font(.system(size: 15))
                        .foregroundStyle(Color.thSecondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                if let qrProvider = provider.qrProvider {
                    Button(busyProvider == provider ? "正在获取…" : "在电视上显示二维码") {
                        Task { await startLogin(provider, qrProvider: qrProvider) }
                    }
                    .buttonStyle(TVGlassButtonStyle(prominent: true)).focusEffectDisabled()
                    .disabled(busyProvider != nil)
                }
                Button("手机填写") {
                    companion.refreshPairingAddress()
                    showPairing = true
                }
                .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .tvGlassCard(radius: 22)
    }

    @MainActor
    private func reload() async {
        guard runtimeLibrary != nil else {
            isLoading = false
            credentials = nil
            unsupportedMessage = nil
            return
        }
        if credentials == nil { isLoading = true }
        errorMessage = nil
        unsupportedMessage = nil
        do {
            credentials = try await app.fetchCloudCredentials()
        } catch {
            if let failure = error as? SourceFailure, failure.kind == .unsupported || failure.status == 404 {
                unsupportedMessage = "这个猫源没有提供 /website/api/credentials 账号接口。"
            } else {
                errorMessage = error.readableMessage
            }
        }
        isLoading = false
    }

    @MainActor
    private func startLogin(_ provider: TVCloudProvider, qrProvider: String) async {
        guard busyProvider == nil else { return }
        busyProvider = provider
        defer { busyProvider = nil }
        do {
            let task = try await app.startCloudLogin(provider: qrProvider)
            companion.qrLogin = TVQRSession(title: provider.title, provider: task.provider, task: task)
        } catch {
            app.showBanner(error.readableMessage, kind: .error)
        }
    }
}

// MARK: - Metadata settings

struct TVMetadataSettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(TVCompanionServer.self) private var companion
    @Environment(\.dismiss) private var dismiss
    @State private var showPairing = false

    var body: some View {
        ZStack {
            TVAmbientBackground(style: .settings)
                .ignoresSafeArea()
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    HStack {
                        Button { dismiss() } label: {
                            Label("返回", systemImage: "chevron.left")
                        }
                        .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                        Spacer()
                        Button {
                            companion.refreshPairingAddress()
                            showPairing = true
                        } label: {
                            Label("用手机填写 TMDB Key", systemImage: "qrcode")
                        }
                        .buttonStyle(TVGlassButtonStyle(prominent: true)).focusEffectDisabled()
                    }
                    Text("影片元数据")
                        .font(.system(size: 44, weight: .bold))
                        .foregroundStyle(Color.thText)
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 10) {
                            Image(systemName: TMDBService.hasAPIKey ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                                .font(.system(size: 26, weight: .semibold))
                                .foregroundStyle(TMDBService.hasAPIKey ? Color.thGreen : Color.thAccent)
                            Text(TMDBService.hasAPIKey ? "TMDB 已配置" : "TMDB 未配置")
                                .font(.system(size: 28, weight: .bold))
                                .foregroundStyle(Color.thText)
                        }
                        Text("TMDB 的中文片名、海报、评分、简介、演职员与每集资料会优先显示在详情页；未匹配时自动回退站点数据，不影响播放。")
                            .font(.system(size: 21))
                            .foregroundStyle(Color.thSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("在手机上配对后进入“设置”填写 TMDB API Key；Key 保存在 Apple TV 的钥匙串里。可在 https://www.themoviedb.org/settings/api 免费申请。")
                            .font(.system(size: 19))
                            .foregroundStyle(Color.thSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if TMDBKeyStore.hasKey {
                            Button("清除本机填写的 TMDB Key") {
                                TMDBKeyStore.clear()
                                app.showBanner("已清除本机 TMDB API Key", kind: .info)
                            }
                            .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                        }
                        HStack(spacing: 14) {
                            Button {
                                app.path.append(.posterWall)
                            } label: {
                                Label("打开海报墙", systemImage: "rectangle.grid.3x2.fill")
                            }
                            .buttonStyle(TVGlassButtonStyle(prominent: true)).focusEffectDisabled()
                            Button {
                                app.tvMetadata.clearAllCaches()
                                app.showBanner("已清除全部 TMDB 与海报墙缓存", kind: .info)
                            } label: {
                                Label("清除全部缓存", systemImage: "trash")
                            }
                            .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                        }
                        Text("已缓存 \(app.tvMetadata.cachedCount) 部 TMDB 资料 · 海报墙收录 \(app.tvMetadata.wallCount) 部 · 自定义 \(app.tvMetadata.overriddenCount) 部")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(Color.thSecondary)
                    }
                    .padding(26)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .tvGlassCard(radius: 26)
                }
                .padding(.horizontal, 40)
                .padding(.vertical, 34)
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showPairing) {
            TVPairingSheet()
                .environment(companion)
        }
    }
}

// MARK: - External players

struct TVExternalPlayersView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            TVAmbientBackground(style: .settings)
                .ignoresSafeArea()
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    HStack {
                        Button { dismiss() } label: {
                            Label("返回", systemImage: "chevron.left")
                        }
                        .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                        Spacer()
                    }
                    Text("外部播放器")
                        .font(.system(size: 44, weight: .bold))
                        .foregroundStyle(Color.thText)
                    Text("TurboHub 不内置播放内核。Apple TV 版会把解析出的地址交给外部播放器；如果对应的 Apple TV 应用没有注册 URL Scheme，交接时会给出明确提示。")
                        .font(.system(size: 21))
                        .foregroundStyle(Color.thSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    VStack(spacing: 16) {
                        ForEach(ExternalPlayerID.allCases) { player in
                            let installed = ExternalPlayerAdapter.isInstalled(player)
                            HStack(alignment: .top, spacing: 16) {
                                Image(systemName: player.iconName)
                                    .font(.system(size: 28, weight: .semibold))
                                    .foregroundStyle(installed ? Color.thAccent : Color.thSecondary)
                                    .frame(width: 42)
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 10) {
                                        Text(player.displayName)
                                            .font(.system(size: 25, weight: .bold))
                                            .foregroundStyle(Color.thText)
                                        InfoBadge(text: installed ? "已检测到" : "未检测到", color: installed ? .thGreen : .thSecondary)
                                    }
                                    Text(player.interfaceSummary)
                                        .font(.system(size: 19))
                                        .foregroundStyle(Color.thSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Text(player.docsNote)
                                        .font(.system(size: 16))
                                        .foregroundStyle(Color.thTertiary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(22)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .tvGlassCard(radius: 22)
                        }
                    }
                }
                .padding(.horizontal, 40)
                .padding(.vertical, 34)
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Diagnostics

struct TVDiagnosticsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            TVAmbientBackground(style: .plain)
                .ignoresSafeArea()
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Button { dismiss() } label: {
                            Label("返回", systemImage: "chevron.left")
                        }
                        .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                        Spacer()
                        Button("清空日志") {
                            app.clearDiagnostics()
                        }
                        .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                    }
                    Text("诊断日志")
                        .font(.system(size: 44, weight: .bold))
                        .foregroundStyle(Color.thText)
                    if app.diagnostics.isEmpty {
                        Text("暂无日志")
                            .font(.system(size: 22))
                            .foregroundStyle(Color.thSecondary)
                            .padding(26)
                            .frame(maxWidth: .infinity)
                            .tvGlassCard(radius: 22)
                    } else {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(app.diagnostics.prefix(100)) { event in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("[\(event.level.rawValue.uppercased())] [\(event.stage)] \(event.message)")
                                        .font(.system(size: 18, weight: .semibold))
                                        .foregroundStyle(levelColor(event.level))
                                    if let detail = event.detail, !detail.isEmpty {
                                        Text(detail)
                                            .font(.system(size: 15, design: .monospaced))
                                            .foregroundStyle(Color.thSecondary)
                                            .lineLimit(4)
                                    }
                                    Text(event.timestamp.formatted(date: .abbreviated, time: .standard))
                                        .font(.system(size: 13, design: .monospaced))
                                        .foregroundStyle(Color.thTertiary)
                                }
                                .padding(16)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .tvGlassCard(radius: 16)
                            }
                        }
                    }
                }
                .padding(.horizontal, 40)
                .padding(.vertical, 34)
            }
        }
        .preferredColorScheme(.dark)
    }

    private func levelColor(_ level: DiagnosticLevel) -> Color {
        switch level {
        case .info: return .thBlue
        case .success: return .thGreen
        case .warning: return .thAccent
        case .error: return .thRed
        }
    }
}

// MARK: - History

struct TVHistoryView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var tab: ListTab = .watching
    @State private var collectionTarget: TVCollectionPickerTarget?

    enum ListTab { case watching, favorites }

    private var entries: [PlaybackHistoryEntry] { app.sortedHistoryForActiveLibrary() }
    private var favorites: [MediaFavorite] { app.sortedFavoritesForActiveLibrary() }

    var body: some View {
        ZStack {
            PosterAmbientBackground(posterURL: app.tvMetadata.focusedPosterURL, style: .settings)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Button { dismiss() } label: {
                            Label("返回", systemImage: "chevron.left")
                        }
                        .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                        Spacer()
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        Text("我的追剧")
                            .font(.system(size: 44, weight: .bold))
                            .foregroundStyle(Color.white)
                        Text("按最近观看排序；进度与已看完状态只来自外部播放器回调，未回传时只记录打开")
                            .font(.system(size: 19))
                            .foregroundStyle(Color.thSecondary)
                    }
                    HStack(spacing: 12) {
                        tabButton(title: "正在追剧", count: entries.count, target: .watching)
                        tabButton(title: "我的收藏", count: favorites.count, target: .favorites)
                    }

                    if tab == .watching {
                        watchingContent
                    } else {
                        favoritesContent
                    }
                }
                .padding(.horizontal, 40)
                .padding(.vertical, 34)
                .padding(.bottom, 40)
            }
        }
        .preferredColorScheme(.dark)
        .sheet(item: $collectionTarget) { target in
            TVCollectionPickerView(target: target)
                .environment(app)
        }
    }

    private func tabButton(title: String, count: Int, target: ListTab) -> some View {
        Button {
            tab = target
        } label: {
            HStack(spacing: 8) {
                Text(title)
                Text("\(count)")
                    .font(.system(size: 15, weight: .bold))
                    .opacity(0.75)
            }
            .font(.system(size: 21, weight: .semibold))
        }
        .buttonStyle(TVGlassButtonStyle(prominent: tab == target)).focusEffectDisabled()
    }

    @ViewBuilder
    private var watchingContent: some View {
        if entries.isEmpty {
            emptyCard(icon: "clock.arrow.circlepath", title: "还没有观看记录", message: "从详情页把剧集交给外部播放器后，这里会记录打开过的条目、播放器和线路；收到带 position 的回调后，还会显示续播进度。")
        } else {
            VStack(spacing: 14) {
                ForEach(entries) { entry in
                    historyRow(entry)
                }
            }
            Text("Infuse 的公开接口会回传播放位置；SenPlayer 已附带标准回调参数，返回 position 时记录，否则只记录打开过的条目。TurboHub 不会猜测或补写进度。")
                .font(.system(size: 15))
                .foregroundStyle(Color.thTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var favoritesContent: some View {
        if favorites.isEmpty {
            emptyCard(icon: "bookmark", title: "还没有收藏", message: "在影片详情页点收藏按钮，可以收藏整部影片、指定线路或指定剧集；收藏会显示在这里，并按最近观看排序。")
        } else {
            VStack(spacing: 14) {
                ForEach(favorites) { favorite in
                    favoriteRow(favorite)
                }
            }
            Text("收藏只保存在本机。播放进度和已看完状态只来自外部播放器回调，没有回调时显示“仅记录打开”。")
                .font(.system(size: 15))
                .foregroundStyle(Color.thTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func emptyCard(icon: String, title: String, message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 44, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.75))
            Text(title)
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(Color.white)
            Text(message)
                .font(.system(size: 18))
                .foregroundStyle(Color.thSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 820)
        }
        .padding(30)
        .frame(maxWidth: .infinity)
        .tvGlassCard(radius: 24)
    }

    private func historyRow(_ entry: PlaybackHistoryEntry) -> some View {
        HStack(spacing: 14) {
            Button {
                Task { await app.openHistoryEntry(entry) }
            } label: {
                HStack(spacing: 16) {
                    PosterImage(rawURL: entry.posterURL)
                        .frame(width: 70, height: 100)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    VStack(alignment: .leading, spacing: 5) {
                        Text(entry.itemTitle)
                            .font(.system(size: 23, weight: .semibold))
                            .foregroundStyle(Color.white)
                            .lineLimit(1)
                        Text("\(entry.episodeName) · \(entry.lineName) · \(entry.playerName ?? entry.libraryName)")
                            .font(.system(size: 16))
                            .foregroundStyle(Color.thSecondary)
                            .lineLimit(1)
                        progressLine(entry)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color.thTertiary)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .tvGlassCard(radius: 20, tint: Color(hex: 0x211A2E), tintOpacity: 0.62)
            }
            .buttonStyle(TVCardButtonStyle(radius: 20, scale: 1.02)).focusEffectDisabled()

            Button("清空") {
                app.removeHistoryEntry(id: entry.id)
            }
            .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
        }
    }

    private func favoriteRow(_ favorite: MediaFavorite) -> some View {
        let history = app.latestHistoryEntry(for: favorite)
        return HStack(spacing: 14) {
            Button {
                Task { await app.openFavorite(favorite) }
            } label: {
                HStack(spacing: 16) {
                    PosterImage(rawURL: favorite.posterURL)
                        .frame(width: 70, height: 100)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 10) {
                            Text(favorite.itemTitle)
                                .font(.system(size: 23, weight: .semibold))
                                .foregroundStyle(Color.white)
                                .lineLimit(1)
                            InfoBadge(text: favorite.scope == .title ? "整部" : (favorite.scope == .line ? "线路" : "剧集"), color: .thAccent)
                        }
                        Text(favorite.scopeLabel)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.86))
                            .lineLimit(2)
                        if let history {
                            progressLine(history)
                        } else {
                            Text("尚未播放")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(Color.thTertiary)
                        }
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color.thTertiary)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .tvGlassCard(radius: 20, tint: Color(hex: 0x211A2E), tintOpacity: 0.62)
            }
            .buttonStyle(TVCardButtonStyle(radius: 20, scale: 1.02)).focusEffectDisabled()

            Button("取消收藏") {
                app.removeFavorite(id: favorite.id)
            }
            .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
            Button("加入片单") {
                collectionTarget = collectionTarget(for: favorite)
            }
            .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
        }
    }

    private func collectionTarget(for favorite: MediaFavorite) -> TVCollectionPickerTarget {
        TVCollectionPickerTarget(
            libraryID: favorite.libraryID,
            libraryName: favorite.libraryName,
            siteKey: favorite.siteKey,
            siteName: favorite.siteName,
            item: MediaItem(id: favorite.itemID, title: favorite.itemTitle, poster: favorite.posterURL, remarks: favorite.remarks),
            posterURL: favorite.posterURL,
            posterOrigin: favorite.libraryID == app.session?.libraryID ? app.session?.posterOrigin : nil
        )
    }

    @ViewBuilder
    private func progressLine(_ entry: PlaybackHistoryEntry) -> some View {
        if let progress = entry.progressSeconds {
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.completed == true ? "已看完" : "看到 \(clock(progress))" + (entry.durationSeconds.map { " / \(clock($0))" } ?? ""))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(entry.completed == true ? Color.thGreen : Color.thAccent)
                Text("进度来自 \(entry.progressSource ?? entry.playerName ?? "回调")")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.thTertiary)
            }
        } else {
            Text("未回传播放进度 · 仅记录打开")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Color.thSecondary)
        }
    }

    private func clock(_ seconds: Double) -> String {
        let total = Int(max(0, seconds))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }
}

// MARK: - About

struct TVAboutView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            TVAmbientBackground(style: .settings)
                .ignoresSafeArea()
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    HStack {
                        Button { dismiss() } label: {
                            Label("返回", systemImage: "chevron.left")
                        }
                        .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                        Spacer()
                    }
                    Text("关于 TurboHub")
                        .font(.system(size: 44, weight: .bold))
                        .foregroundStyle(Color.thText)
                    VStack(alignment: .leading, spacing: 14) {
                        Text("TurboHub · Apple TV")
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(Color.thText)
                        Text("版本 \(TVAppInfo.versionText)")
                            .font(.system(size: 21, weight: .semibold))
                            .foregroundStyle(Color.thAccent)
                        Text("原生 SwiftUI 猫源与 Open 服务媒体中枢。校验并运行你信任的猫源脚本，浏览站点分类、搜索、查看详情与选集，再交给外部播放器。不内置播放内核，不提供任何片源。")
                            .font(.system(size: 21))
                            .foregroundStyle(Color.thSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("手机扫码配置：Apple TV 上的本机配对服务只监听局域网，并需要电视屏幕二维码里的配对令牌。手机可添加来源、确认脚本指纹、登录网盘、填写 TMDB Key 与查看诊断。")
                            .font(.system(size: 20))
                            .foregroundStyle(Color.thSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("猫源脚本是第三方程序，在 Apple TV 内嵌的 Node 运行时中执行，并非强隔离沙箱；请只添加你信任并有权访问的来源。")
                            .font(.system(size: 18))
                            .foregroundStyle(Color.thTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(26)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .tvGlassCard(radius: 26)
                }
                .padding(.horizontal, 40)
                .padding(.vertical, 34)
            }
        }
        .preferredColorScheme(.dark)
    }
}
