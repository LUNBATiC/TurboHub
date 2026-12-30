import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum ConnectContext {
    case onboarding
    case sheet
}

private enum ConnectRetry {
    case connect
    case catPawRun(CatPawInspection, [InspectionStep])
}

struct ConnectLibraryView: View {
    let context: ConnectContext

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var urlText = ""
    @State private var mode: SourceInputMode = .automatic
    @State private var shortName = ""
    @State private var emoji = ""
    @State private var preferMetadata = true

    @State private var isWorking = false
    @State private var workingLabel = ""
    @State private var steps: [InspectionStep] = []
    @State private var failure: SourceFailure?
    @State private var pendingTrust: TrustPayload?
    @State private var retryState: ConnectRetry = .connect
    @State private var showFileImporter = false
    @State private var fileImportMessage: String?

    @FocusState private var focusedField: Field?

    private enum Field: Hashable {
        case url
        case name
        case emoji
    }

    private let quickEmojis = ["🎬", "📺", "🍿", "🐱", "🎞️", "🌙", "🔥", "🧭"]

    var body: some View {
        ZStack {
            AmbientBackground(style: .connect)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    topBar
                    header
                    heroCard
                    formCard
                    localImportCard
                    if !steps.isEmpty || failure != nil {
                        diagnosticsArea
                    }
                    ctaArea
                }
                .padding(.horizontal, 18)
                .padding(.top, context == .sheet ? 10 : 26)
                .padding(.bottom, 34)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .preferredColorScheme(.dark)
        .sheet(item: $pendingTrust) { payload in
            TrustSheet(
                payload: payload,
                onTrust: {
                    pendingTrust = nil
                    if let libraryID = payload.libraryID, payload.isReplacement {
                        Task { await applyReplacement(payload.inspection, libraryID: libraryID) }
                    } else {
                        Task { await trustAndConnect(payload.inspection) }
                    }
                },
                onCancel: { pendingTrust = nil }
            )
        }
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.zip, .data], allowsMultipleSelection: false) { result in
            handleFileImport(result)
        }
        .onChange(of: urlText) { _, _ in
            if !isWorking {
                failure = nil
                if case .connect = retryState { steps = [] }
            }
        }
        .onChange(of: mode) { _, _ in
            if !isWorking {
                failure = nil
                if case .connect = retryState { steps = [] }
            }
        }
        .onAppear {
            if context == .onboarding {
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 350_000_000)
                    if urlText.isEmpty { focusedField = .url }
                }
            }
        }
    }

    // MARK: - Sections

    @ViewBuilder
    private var topBar: some View {
        if context == .sheet {
            HStack {
                GlassCircleButton(systemName: "chevron.left", size: 42) {
                    if !isWorking { dismiss() }
                }
                Spacer()
            }
        } else {
            HStack(spacing: 9) {
                Image(systemName: "bolt.horizontal.circle.fill")
                    .foregroundStyle(Color.thAccent)
                    .font(.system(size: 18, weight: .semibold))
                Text("TURBOHUB")
                    .font(.system(size: 12.5, weight: .bold))
                    .tracking(2.4)
                    .foregroundStyle(Color.thAccent.opacity(0.95))
                Spacer()
            }
            .padding(.horizontal, 4)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(context == .sheet ? "添加媒体库" : "连接媒体库")
                .font(.thDisplay(35))
                .foregroundStyle(Color.thText)
            Text("接入你自己的猫源订阅或 Open 服务，浏览分类、搜索、选集，再交给外部播放器。")
                .font(.thBody(15))
                .foregroundStyle(Color.thSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 4)
    }

    private var heroCard: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().fill(Color.thAccent.opacity(0.16))
                Image(systemName: "play.tv.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Color.thAccent)
            }
            .frame(width: 50, height: 50)
            VStack(alignment: .leading, spacing: 4) {
                Text("你的片源，自己的播放器")
                    .font(.system(size: 16.5, weight: .bold))
                    .foregroundStyle(Color.thText)
                Text("TurboHub 不内置片源，也不做播放内核；先校验来源，再由你决定是否信任并运行脚本。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.thSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .glassCard(radius: 23, tint: Color(hex: 0x281B13), tintOpacity: 0.68)
    }

    private var formCard: some View {
        VStack(alignment: .leading, spacing: 17) {
            // Address
            VStack(alignment: .leading, spacing: 9) {
                Text("订阅或服务地址")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.thSecondary)
                HStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "link")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color.thAccent)
                        TextField("粘贴 index.js.md5、dist.zip 或 /config 地址", text: $urlText)
                            .font(.system(size: 15))
                            .foregroundStyle(Color.thText)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($focusedField, equals: .url)
                            .submitLabel(.go)
                            .onSubmit { connectTapped() }
                        if !urlText.isEmpty {
                            Button {
                                urlText = ""
                                focusedField = .url
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(Color.thTertiary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 48)
                    .background(Color.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 0.8))

                    Button {
                        pasteFromClipboard()
                    } label: {
                        Text("粘贴")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Color.thAccent)
                            .padding(.horizontal, 13)
                            .frame(height: 48)
                            .background(Color.thAccent.opacity(0.13), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.thAccent.opacity(0.35), lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                }

                detectionRow

                if urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button {
                        urlText = "https://cat.shayin.cc.cd/vip/index.js.md5"
                        focusedField = nil
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text("填入示例：cat.shayin.cc.cd/vip/index.js.md5")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .foregroundStyle(Color.thAccent.opacity(0.92))
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 2)
                }
            }

            // Mode
            VStack(alignment: .leading, spacing: 9) {
                Text("接入方式")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.thSecondary)
                HStack(spacing: 8) {
                    ForEach(SourceInputMode.allCases, id: \.self) { item in
                        Button {
                            mode = item
                        } label: {
                            Text(modeTitle(item))
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(mode == item ? Color.thAccent : Color.thSecondary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 38)
                                .glassPill(selected: mode == item)
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text(modeExplanation)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.thTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 2)
            }

            // Optional short name & emoji
            VStack(alignment: .leading, spacing: 10) {
                Text("可选简称与图标")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.thSecondary)
                HStack(spacing: 9) {
                    TextField("🎬", text: $emoji)
                        .font(.system(size: 22))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Color.thText)
                        .frame(width: 54, height: 46)
                        .background(Color.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 0.8))
                        .focused($focusedField, equals: .emoji)
                        .onChange(of: emoji) { _, newValue in
                            if newValue.count > 8 { emoji = String(newValue.prefix(8)) }
                        }
                    TextField("给这个媒体库起个简称（可选）", text: $shortName)
                        .font(.system(size: 15))
                        .foregroundStyle(Color.thText)
                        .padding(.horizontal, 13)
                        .frame(height: 46)
                        .background(Color.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 0.8))
                        .focused($focusedField, equals: .name)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(quickEmojis, id: \.self) { item in
                            Button {
                                emoji = item
                            } label: {
                                Text(item)
                                    .font(.system(size: 17))
                                    .frame(width: 34, height: 32)
                                    .background(emoji == item ? Color.thAccent.opacity(0.22) : Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(emoji == item ? Color.thAccent.opacity(0.8) : Color.white.opacity(0.08), lineWidth: 0.7))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            // Metadata preference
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
                    Text("Open 服务返回名称或图标时优先采用它，其次才用上面的简称；关闭后始终使用你填写的简称与图标。")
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
        }
        .padding(17)
        .glassCard(radius: 26)
    }

    private var localImportCard: some View {
        Button {
            guard !isWorking else { return }
            focusedField = nil
            showFileImporter = true
        } label: {
            HStack(spacing: 13) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.white.opacity(0.07))
                    Image(systemName: "square.and.arrow.down")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color.thAccent)
                }
                .frame(width: 42, height: 42)
                VStack(alignment: .leading, spacing: 3) {
                    Text("从文件本地上传")
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(Color.thText)
                    Text("选择 CatPaw 的 dist.zip 或 index.js · 本地校验后仍需你确认信任")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.thSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.thTertiary)
            }
            .padding(14)
            .glassCard(radius: 20, tint: Color(hex: 0x17141D), tintOpacity: 0.66)
        }
        .buttonStyle(.plain)
        .opacity(isWorking ? 0.55 : 1)
    }

    private var diagnosticsArea: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !steps.isEmpty {
                InspectionStepsCard(steps: steps, title: "连接诊断")
            }
            if isWorking {
                HStack(spacing: 10) {
                    ProgressView().tint(Color.thAccent).scaleEffect(0.9)
                    Text(workingLabel)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(Color.thText.opacity(0.92))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassCard(radius: 16, tint: Color(hex: 0x1F1820), tintOpacity: 0.68)
            }
            if let failure, !isWorking {
                ErrorNoticeCard(
                    title: failure.title,
                    message: failure.message,
                    detail: failure.detail,
                    primaryTitle: failure.retryable || isRetryPossible ? "重试" : "重新检测",
                    primaryAction: { retryTapped() },
                    secondaryTitle: "清空诊断",
                    secondaryAction: {
                        self.failure = nil
                        self.steps = []
                        self.retryState = .connect
                    }
                )
            }
        }
    }

    private var ctaArea: some View {
        VStack(spacing: 11) {
            PrimaryAmberButton(
                title: "保存并连接",
                systemImage: "link",
                isLoading: isWorking,
                isEnabled: canSubmit
            ) {
                connectTapped()
            }
            Text("仅添加你信任并有权访问的来源。猫源脚本是第三方程序，运行时可能发起网络请求；TurboHub 不会在未经你确认的情况下执行它。")
                .font(.system(size: 11.5))
                .foregroundStyle(Color.thTertiary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 6)
        }
    }

    // MARK: - Detection

    private var normalizedDraft: URL? {
        try? SourceDetector.normalizeInput(urlText)
    }

    private var effectiveDetection: SourceDetection? {
        guard let url = normalizedDraft else { return nil }
        return try? SourceDetector.detect(inputURL: url, mode: mode)
    }

    private var canSubmit: Bool {
        guard !isWorking, normalizedDraft != nil else { return false }
        return true
    }

    private var isRetryPossible: Bool {
        switch retryState {
        case .connect: return true
        case .catPawRun: return true
        }
    }

    private var detectionTitle: String {
        guard !urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "" }
        guard let url = normalizedDraft else { return "地址格式无效" }
        if mode == .openService && looksLikeCatPaw(url) {
            return "Open 服务（地址看起来像 CatPaw 脚本入口）"
        }
        guard let detection = effectiveDetection else { return "无法识别这个地址" }
        switch detection {
        case .openService:
            return "识别为 Open 服务"
        case .catPaw(.checksumEntry):
            if mode == .catPaw && !looksLikeCatPaw(url) {
                return "按 CatPaw 订阅处理（目录地址）"
            }
            return "识别为 CatPaw 订阅 · MD5 校验入口"
        case .catPaw(.scriptEntry):
            return "识别为 CatPaw 脚本入口"
        case .catPaw(.archiveEntry):
            return "识别为 CatPaw 分发包（ZIP）"
        }
    }

    private var detectionHint: String {
        guard !urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return "支持 index.js.md5、dist.zip、index.js、目录地址，或 Open 服务的 /config 地址"
        }
        guard let url = normalizedDraft else {
            return "请输入有效的 http 或 https 地址"
        }
        if mode == .openService && looksLikeCatPaw(url) {
            return "Open 服务应填写 http(s)://主机:端口 或 /config 地址；如果这是猫源入口，请切换为“智能识别”或“CatPaw 订阅”"
        }
        guard let detection = effectiveDetection else { return "不支持的地址格式" }
        switch detection {
        case .openService(let configURL, _):
            return configURL.absoluteString
        case .catPaw(.checksumEntry(_, let checksumURL, _)):
            return "先读取 \(checksumURL.lastPathComponent)（仅 32 位 MD5），再下载并校验 index.js；校验值不是媒体列表"
        case .catPaw(.scriptEntry(let scriptURL, _, _)):
            return "\(scriptURL.lastPathComponent) · 可选读取 .md5；脚本确认信任后才会运行"
        case .catPaw(.archiveEntry(let archiveURL)):
            return "\(archiveURL.lastPathComponent) · 解压并定位 index.js，不执行未知代码"
        }
    }

    private var detectionIsProblem: Bool {
        guard !urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        if normalizedDraft == nil { return true }
        if mode == .openService, let url = normalizedDraft, looksLikeCatPaw(url) { return true }
        return effectiveDetection == nil
    }

    private func looksLikeCatPaw(_ url: URL) -> Bool {
        let lower = url.path.lowercased()
        return lower.hasSuffix(".md5") || lower.hasSuffix(".js") || lower.hasSuffix(".zip")
    }

    private var detectionRow: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: detectionIcon)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(detectionColor)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                if !detectionTitle.isEmpty {
                    Text(detectionTitle)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(detectionColor)
                }
                Text(detectionHint)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.thSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 2)
    }

    private var detectionIcon: String {
        if urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "info.circle" }
        return detectionIsProblem ? "exclamationmark.triangle.fill" : (effectiveDetection?.kind == .catPaw ? "cat.fill" : "network")
    }

    private var detectionColor: Color {
        if urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .thTertiary }
        return detectionIsProblem ? .thAccent : .thText.opacity(0.92)
    }

    private var modeExplanation: String {
        switch mode {
        case .automatic:
            return "自动区分：.js.md5 / .js / .zip 走 CatPaw 校验与本机运行时；其余地址按 Open 服务读取 /config。"
        case .openService:
            return "Open 服务：直接请求 /config 获取站点列表，不会在本机运行任何脚本。"
        case .catPaw:
            return "CatPaw 订阅：读取 MD5 并校验 index.js；通过后仍需你确认信任，才会在本机 Node 运行时中执行。"
        }
    }

    private func modeTitle(_ item: SourceInputMode) -> String {
        switch item {
        case .automatic: return "智能识别"
        case .openService: return "Open 服务"
        case .catPaw: return "CatPaw 订阅"
        }
    }

    // MARK: - Actions

    private func pasteFromClipboard() {
        guard !isWorking else { return }
        if let text = UIPasteboard.general.string, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            urlText = text.trimmingCharacters(in: .whitespacesAndNewlines)
            focusedField = nil
        } else {
            app.showBanner("剪贴板里没有可粘贴的文字", kind: .info)
        }
    }

    private func connectTapped() {
        guard !isWorking else { return }
        focusedField = nil
        Task { await runConnect() }
    }

    private func retryTapped() {
        guard !isWorking else { return }
        switch retryState {
        case .connect:
            connectTapped()
        case .catPawRun(let inspection, let baseSteps):
            Task { await trustAndConnect(inspection, baseSteps: baseSteps) }
        }
    }

    @MainActor
    private func runConnect() async {
        guard let url = normalizedDraft else {
            failure = SourceFailure.invalidInput("请输入有效的 http 或 https 地址")
            steps = [.failure("识别入口", detail: "地址格式无效")]
            return
        }
        let detection: SourceDetection
        do {
            detection = try SourceDetector.detect(inputURL: url, mode: mode)
        } catch {
            failure = SourceFailure.invalidInput("不支持的地址格式")
            steps = [.failure("识别入口", detail: "不支持的地址格式")]
            return
        }

        failure = nil
        retryState = .connect
        isWorking = true
        workingLabel = detection.kind == .openService ? "正在请求 /config 并解析站点…" : "正在读取 MD5、下载并校验 index.js…"
        steps = [InspectionStep(title: detection.kind == .openService ? "请求 Open 服务 /config" : "读取校验值并校验脚本", state: .running)]

        switch detection {
        case .openService:
            let inspection = await app.inspectOpen(rawInput: url.absoluteString, forcedOpenMode: mode == .openService)
            steps = inspection.steps
            guard inspection.failure == nil, let config = inspection.config, inspection.endpoint != nil else {
                failure = inspection.failure ?? SourceFailure(kind: .decoding, title: "Open 服务不可用", message: "检测没有返回可用的 /config", retryable: true)
                isWorking = false
                return
            }
            workingLabel = "正在保存并建立连接…"
            steps.append(InspectionStep(title: "保存并建立连接", state: .running))
            do {
                let started = Date()
                let library = try await app.createOpenLibrary(
                    inspection: inspection,
                    manualName: shortName,
                    manualEmoji: emoji,
                    preferMetadata: preferMetadata
                )
                let elapsed = Int(Date().timeIntervalSince(started) * 1000)
                let identity = LibraryNameResolver.resolve(
                    manualName: shortName,
                    manualEmoji: emoji,
                    preferMetadata: preferMetadata,
                    metadata: config.metadata,
                    fallbackName: inspection.endpoint?.host ?? "Open"
                )
                var detail = "\(identity.name) \(identity.emoji) · \(config.videoSites.count) 个站点"
                if identity.usedLibraryMetadata { detail += " · 已采用媒体库元数据" }
                steps[steps.count - 1] = .success("保存并建立连接", detail: detail, durationMs: elapsed)
                isWorking = false
                finishSuccess(library)
            } catch {
                let failure = (error as? SourceFailure) ?? SourceFailure(kind: .runtime, title: "保存连接失败", message: error.readableMessage, retryable: true)
                self.failure = failure
                steps[steps.count - 1] = .failure("保存并建立连接", detail: failure.localizedSummary)
                isWorking = false
            }

        case .catPaw:
            let inspection = await app.inspectCatPaw(rawInput: url.absoluteString)
            steps = inspection.steps
            isWorking = false
            if let failure = inspection.failure {
                self.failure = failure
                return
            }
            guard inspection.package != nil else {
                failure = SourceFailure(kind: .decoding, title: "脚本检测没有通过", message: "没有生成可验证的脚本包", retryable: true)
                return
            }
            // Never execute a script before the user explicitly trusts its fingerprint.
            pendingTrust = TrustPayload(inspection: inspection)
        }
    }

    @MainActor
    private func trustAndConnect(_ inspection: CatPawInspection, baseSteps: [InspectionStep]? = nil) async {
        guard let package = inspection.package else { return }
        let base = baseSteps ?? inspection.steps
        failure = nil
        retryState = .catPawRun(inspection, base)
        isWorking = true
        workingLabel = "正在本机启动猫源运行时并读取 /config（首次启动可能需要几秒）…"
        steps = base + [InspectionStep(title: "启动本机 Node 运行时并读取 /config", state: .running)]

        let started = Date()
        do {
            let library = try await app.createCatPawLibrary(
                inspection: inspection,
                manualName: shortName,
                manualEmoji: emoji,
                preferMetadata: preferMetadata
            )
            let elapsed = Int(Date().timeIntervalSince(started) * 1000)
            let shaPrefix = package.approval.scriptSHA256.prefix(16)
            steps = base + [
                .success("启动本机 Node 运行时并读取 /config", detail: "Node 26（无 JIT）· 脚本 SHA-256 \(shaPrefix)…", durationMs: elapsed),
                .success("读取 /config 与站点", detail: "\(library.config?.videoSites.count ?? 0) 个站点 · 已选中默认站点")
            ]
            isWorking = false
            finishSuccess(library)
        } catch {
            let elapsed = Int(Date().timeIntervalSince(started) * 1000)
            let failure = (error as? SourceFailure) ?? SourceFailure(kind: .script, title: "猫源脚本运行失败", message: error.readableMessage, retryable: true)
            self.failure = failure
            steps = base + [
                .success("保存脚本", detail: "已确认指纹并写入本地，等待重试"),
                .failure("启动本机 Node 运行时并读取 /config", detail: failure.localizedSummary + (failure.detail.map { "\n\($0)" } ?? ""), durationMs: elapsed)
            ]
            isWorking = false
        }
    }

    @MainActor
    private func applyReplacement(_ inspection: CatPawInspection, libraryID: UUID) async {
        do {
            _ = try await app.replaceCatPawBundle(libraryID: libraryID, inspection: inspection)
            app.showBanner("脚本已更新", kind: .success)
        } catch {
            let failure = (error as? SourceFailure) ?? SourceFailure(kind: .script, title: "更新脚本失败", message: error.readableMessage)
            app.showBanner(failure.localizedSummary, kind: .error)
        }
    }

    private func finishSuccess(_ library: MediaLibrary) {
        app.showBanner("\(library.emoji) \(library.displayName) 已连接", kind: .success)
        if context == .sheet {
            dismiss()
        }
    }

    private func handleFileImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let inspection = app.inspectLocalFile(url: url)
            failure = inspection.failure
            steps = inspection.steps
            retryState = .connect
            if inspection.package != nil {
                pendingTrust = TrustPayload(inspection: inspection)
            }
        case .failure(let error):
            failure = SourceFailure(kind: .invalidInput, title: "无法打开文件", message: error.localizedDescription)
        }
    }
}
