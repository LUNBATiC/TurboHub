import SwiftUI
import UIKit

// MARK: - Provider definitions

enum CloudProviderKind: String, CaseIterable, Identifiable {
    case quark
    case uc
    case baidu
    case pan115
    case pan189
    case guangya
    case pan123

    var id: String { rawValue }

    var title: String {
        switch self {
        case .quark: return "夸克网盘"
        case .uc: return "UC 网盘"
        case .baidu: return "百度网盘"
        case .pan115: return "115 网盘"
        case .pan189: return "天翼云盘"
        case .guangya: return "光鸭云盘"
        case .pan123: return "123 云盘"
        }
    }

    var symbol: String {
        switch self {
        case .quark: return "cloud.fill"
        case .uc: return "cloud"
        case .baidu: return "externaldrive.fill"
        case .pan115: return "archivebox.fill"
        case .pan189: return "cloud.sun.fill"
        case .guangya: return "bird.fill"
        case .pan123: return "square.stack.3d.up.fill"
        }
    }

    var hint: String {
        switch self {
        case .quark: return "支持 App 扫码登录，或手动粘贴网页 Cookie"
        case .uc: return "支持扫码登录，也可手动填写 Cookie / Token"
        case .baidu: return "支持百度 App 扫码登录，或手动粘贴 Cookie"
        case .pan115: return "支持 115 App 扫码登录，或手动粘贴 Cookie"
        case .pan189: return "支持天翼云盘 App 扫码登录，或手动粘贴 Cookie"
        case .guangya: return "支持扫码登录，或粘贴光鸭 Token"
        case .pan123: return "使用 123 网盘账号与密码登录"
        }
    }

    var qrProvider: String? {
        switch self {
        case .quark: return "quark"
        case .uc: return "ucCookie"
        case .baidu: return "baidu"
        case .pan115: return "pan115"
        case .pan189: return "pan189"
        case .guangya: return "guangya"
        case .pan123: return nil
        }
    }

    var manualButtonTitle: String {
        self == .pan123 ? "账号密码" : (self == .guangya ? "填写 Token" : "Cookie 登录")
    }

    var clearPaths: [String] {
        switch self {
        case .quark: return ["/website/api/credential/quark/cookie"]
        case .uc: return ["/website/api/uc"]
        case .baidu: return ["/website/api/credential/baidu/cookie"]
        case .pan115: return ["/website/api/pan115/cookie"]
        case .pan189: return ["/website/api/pan189/cookie", "/website/api/pan189/account"]
        case .guangya: return ["/website/api/guangya/token"]
        case .pan123: return ["/website/api/pan123/account"]
        }
    }

    func isConfigured(in data: JSONValue) -> Bool {
        func nonEmpty(_ value: JSONValue?) -> Bool {
            guard let text = value?.text ?? value?.string else { return false }
            return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        switch self {
        case .quark: return nonEmpty(data["quark"]?["cookie"])
        case .uc: return nonEmpty(data["uc"]?["cookie"]) || nonEmpty(data["uc"]?["token"])
        case .baidu: return nonEmpty(data["baidu"]?["cookie"])
        case .pan115: return nonEmpty(data["pan115"]?["cookie"])
        case .pan189: return nonEmpty(data["pan189"]?["cookie"]) || nonEmpty(data["pan189"]?["account"])
        case .guangya: return nonEmpty(data["guangya"]?["token"])
        case .pan123: return nonEmpty(data["pan123"]?["account"]) && nonEmpty(data["pan123"]?["password"])
        }
    }
}

// MARK: - Cloud accounts view

/// A source that does not implement an account endpoint answers 404, which is a missing feature rather than a fault.
func cloudFriendlyMessage(_ error: Error) -> String {
    if let failure = error as? SourceFailure, failure.kind == .unsupported || failure.status == 404 {
        return "这个猫源没有提供该网盘的账号接口，请在源设置中心登录，或换一个支持账号接口的猫源。"
    }
    return error.readableMessage
}

struct CloudAccountsView: View {
    @Environment(AppModel.self) private var app

    @State private var credentials: JSONValue?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var unsupportedMessage: String?
    @State private var busyProvider: CloudProviderKind?
    @State private var clearingProvider: CloudProviderKind?
    @State private var loginTask: CloudLoginTask?
    @State private var loginTitle = ""
    @State private var manualProvider: CloudProviderKind?
    @State private var websiteURL: URL?
    @State private var alertMessage: String?

    private var runtimeLibrary: MediaLibrary? { app.cloudRuntimeLibrary() }
    private var credentialLibrary: MediaLibrary? { app.cloudCredentialLibrary() }
    private var configuredCount: Int {
        guard let credentials else { return 0 }
        return CloudProviderKind.allCases.filter { $0.isConfigured(in: credentials) }.count
    }

    var body: some View {
        ZStack {
            AmbientBackground(style: .settings)
                .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 15) {
                    HStack(spacing: 10) {
                        BackCircleButton()
                        Spacer()
                        GlassCircleButton(systemName: "arrow.clockwise", size: 42) {
                            Task { await reload() }
                        }
                        .disabled(isLoading)
                        .accessibilityLabel("刷新网盘登录状态")
                    }
                    .padding(.top, 4)

                    ScreenTitle(title: "网盘账号", subtitle: "扫码或 Cookie 登录一次，自动同步到所有猫源以后新增的猫源")

                    introCard

                    if runtimeLibrary == nil {
                        emptyRuntimeCard
                    } else if isLoading, credentials == nil {
                        loadingCard
                    } else if let errorMessage, credentials == nil {
                        ErrorNoticeCard(
                            title: "读取网盘登录状态失败",
                            message: errorMessage,
                            primaryTitle: "重试",
                            primaryAction: { Task { await reload() } },
                            secondaryTitle: "返回",
                            secondaryAction: { app.path.removeLast() }
                        )
                    } else if let unsupportedMessage, credentials == nil {
                        unsupportedCard(message: unsupportedMessage)
                    } else if let credentials {
                        ForEach(CloudProviderKind.allCases) { provider in
                            providerCard(provider, data: credentials)
                        }
                        advancedCard
                    }

                    Text("登录凭据只保存在这台设备的 TurboHub 应用数据目录中，并同步到每个猫源的本机配置；TurboHub 不会上传到自己的服务器。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.thTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 40)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.dark)
        .task { await reload() }
        .onChange(of: app.path.count) { _, _ in
            Task { await reload() }
        }
        .sheet(item: $loginTask, onDismiss: { Task { await reload() } }) { task in
            CloudQRLoginSheet(task: task, title: loginTitle)
                .environment(app)
        }
        .sheet(item: $manualProvider, onDismiss: { Task { await reload() } }) { provider in
            CloudManualLoginSheet(provider: provider)
                .environment(app)
        }
        .alert("提示", isPresented: Binding(get: { alertMessage != nil }, set: { if !$0 { alertMessage = nil } })) {
            Button("好", role: .cancel) { }
        } message: {
            Text(alertMessage ?? "")
        }
    }

    private var introCard: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle().fill(Color.thAccent.opacity(0.16))
                Image(systemName: "key.horizontal.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.thAccent)
            }
            .frame(width: 42, height: 42)
            VStack(alignment: .leading, spacing: 4) {
                Text("一次登录，所有猫源共用")
                    .font(.system(size: 15.5, weight: .bold))
                    .foregroundStyle(Color.thText)
                Text("TurboHub 用当前猫源的内置配置中心完成登录，并把凭据同步给每个猫源；以后新添加的猫源在首次运行时也会自动带入，不用再逐个进源设置中心登录。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.thSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let credentialLibrary {
                    Text("登录环境：\(credentialLibrary.displayName)")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.thAccent)
                } else if let runtimeLibrary {
                    Text("登录环境：\(runtimeLibrary.displayName)（未提供账号接口）")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.thTertiary)
                }
                if credentials != nil {
                    Text("主要网盘已登录 \(configuredCount) / \(CloudProviderKind.allCases.count)")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.thSecondary)
                }
            }
        }
        .padding(15)
        .glassCard(radius: 21, tint: Color(hex: 0x261C14), tintOpacity: 0.66)
    }

    private var emptyRuntimeCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "cat.fill")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(Color.thAccent)
            Text("先添加一个猫源订阅")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Color.thText)
            Text("网盘扫码与 Cookie 登录需要借用猫源脚本里的登录接口。先在“媒体库”里添加一个猫源订阅，再回到这里登录；登录完成后，之后添加的每个猫源都会自动共享这些账号。")
                .font(.system(size: 13))
                .foregroundStyle(Color.thSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                app.path.append(.libraries)
            } label: {
                Text("打开媒体库")
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(Color(hex: 0x1D1408))
                    .padding(.horizontal, 16)
                    .frame(height: 36)
                    .background(Color.thAccent, in: Capsule(style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 22)
    }

    private var loadingCard: some View {
        VStack(spacing: 12) {
            ProgressView().tint(Color.thAccent)
            Text("正在读取网盘登录状态…")
                .font(.system(size: 14.5, weight: .medium))
                .foregroundStyle(Color.thText)
            Text("首次打开需要启动本机猫源运行环境，可能需要几秒。")
                .font(.system(size: 12))
                .foregroundStyle(Color.thSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 16)
        .glassCard(radius: 22)
    }

    private func providerCard(_ provider: CloudProviderKind, data: JSONValue) -> some View {
        let configured = provider.isConfigured(in: data)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(Color.white.opacity(0.07))
                    Image(systemName: provider.symbol)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(configured ? Color.thAccent : Color.thSecondary)
                }
                .frame(width: 46, height: 46)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 7) {
                        Text(provider.title)
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(Color.thText)
                        InfoBadge(text: configured ? "已登录" : "未登录", color: configured ? .thGreen : .thSecondary)
                    }
                    Text(provider.hint)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.thSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                if provider.qrProvider != nil {
                    Button {
                        Task { await startLogin(provider) }
                    } label: {
                        HStack(spacing: 5) {
                            if busyProvider == provider {
                                ProgressView().tint(Color(hex: 0x1D1408)).scaleEffect(0.72)
                            } else {
                                Image(systemName: "qrcode")
                                    .font(.system(size: 12.5, weight: .bold))
                            }
                            Text(configured ? "重新扫码" : "扫码登录")
                                .font(.system(size: 13, weight: .bold))
                        }
                        .foregroundStyle(Color(hex: 0x1D1408))
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                        .background(Color.thAccent, in: Capsule(style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(busyProvider != nil || clearingProvider != nil)
                }

                Button {
                    manualProvider = provider
                } label: {
                    Text(provider.manualButtonTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.thText)
                        .padding(.horizontal, 13)
                        .frame(height: 36)
                        .glassPill(selected: false)
                }
                .buttonStyle(.plain)
                .disabled(busyProvider != nil || clearingProvider != nil)

                Spacer(minLength: 0)

                if configured {
                    Button {
                        Task { await clear(provider) }
                    } label: {
                        if clearingProvider == provider {
                            ProgressView().tint(Color.thSecondary).scaleEffect(0.75)
                                .frame(width: 58, height: 36)
                        } else {
                            Text("退出")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(Color.thSecondary)
                                .padding(.horizontal, 10)
                                .frame(height: 34)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(busyProvider != nil || clearingProvider != nil)
                }
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 21)
    }

    private var advancedCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("更多网盘")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Color.thText)
            Text("移动云盘、迅雷、B 站等需要短信验证码或更多选项的账号，可以在源设置中心登录；返回 TurboHub 后会自动同步到所有猫源。")
                .font(.system(size: 12.5))
                .foregroundStyle(Color.thSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let websiteURL {
                Button {
                    app.path.append(.webCenter(websiteURL))
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "safari")
                            .font(.system(size: 13, weight: .semibold))
                        Text("打开源设置中心登录更多网盘")
                            .font(.system(size: 13.5, weight: .semibold))
                    }
                    .foregroundStyle(Color.thAccent)
                    .padding(.horizontal, 14)
                    .frame(height: 38)
                    .glassPill(selected: true)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 21)
    }

    /// A source that only ships a web config centre has no `/website/api/credentials`, so the account API legitimately
    /// answers 404. Say so plainly and point at the source's own web centre instead of showing a raw route error.
    private func unsupportedCard(message: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 9) {
                Image(systemName: "info.circle.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.thAccent)
                Text("这个猫源没有提供账号接口")
                    .font(.system(size: 16.5, weight: .bold))
                    .foregroundStyle(Color.thText)
            }
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(Color.thSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("可以在源设置中心用它自己的网页登录；登录后 TurboHub 会在下次连接时同步这份凭据。也可以切换到支持账号接口的猫源，让这里统一管理所有网盘。")
                .font(.system(size: 12.5))
                .foregroundStyle(Color.thSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 9) {
                if let websiteURL {
                    Button {
                        app.path.append(.webCenter(websiteURL))
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "safari")
                                .font(.system(size: 12.5, weight: .semibold))
                            Text("打开源设置中心")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundStyle(Color.thAccent)
                        .padding(.horizontal, 13)
                        .frame(height: 38)
                        .glassPill(selected: true)
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    app.path.append(.libraries)
                } label: {
                    Text("切换猫源")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.thText)
                        .padding(.horizontal, 13)
                        .frame(height: 38)
                        .glassPill(selected: false)
                }
                .buttonStyle(.plain)
                Spacer(minLength: 0)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 22)
    }

    @MainActor
    private func reload() async {
        guard runtimeLibrary != nil else {
            isLoading = false
            credentials = nil
            unsupportedMessage = nil
            websiteURL = nil
            return
        }
        if credentials == nil { isLoading = true }
        errorMessage = nil
        unsupportedMessage = nil
        do {
            credentials = try await app.fetchCloudCredentials()
            websiteURL = await app.cloudRuntimeWebsiteURL()
        } catch {
            // The failed call already booted the source runtime, so its config centre can be offered as the fallback.
            websiteURL = await app.cloudRuntimeWebsiteURL()
            if let failure = error as? SourceFailure, failure.kind == .unsupported || failure.status == 404 {
                unsupportedMessage = failure.message
            } else {
                errorMessage = error.readableMessage
            }
        }
        isLoading = false
    }

    /// Endpoints a source does not implement answer 404; that is a missing feature, not a broken login.
    private func friendly(_ error: Error) -> String { cloudFriendlyMessage(error) }

    @MainActor
    private func startLogin(_ provider: CloudProviderKind) async {
        guard let qrProvider = provider.qrProvider, busyProvider == nil else { return }
        busyProvider = provider
        defer { busyProvider = nil }
        do {
            let task = try await app.startCloudLogin(provider: qrProvider)
            loginTitle = provider.title
            loginTask = task
        } catch {
            alertMessage = friendly(error)
        }
    }

    @MainActor
    private func clear(_ provider: CloudProviderKind) async {
        guard clearingProvider == nil else { return }
        clearingProvider = provider
        defer { clearingProvider = nil }
        var firstError: Error?
        for path in provider.clearPaths {
            do {
                try await app.deleteCloudCredential(path: path)
            } catch {
                if firstError == nil { firstError = error }
            }
        }
        if let firstError {
            alertMessage = friendly(firstError)
        } else {
            app.showBanner("已退出\(provider.title)，并同步到所有猫源", kind: .info)
        }
        await reload()
    }
}

// MARK: - QR login sheet

private struct CloudQRLoginSheet: View {
    let task: CloudLoginTask
    let title: String

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var statusMessage = ""
    @State private var errorMessage: String?
    @State private var succeeded = false

    private var qrImage: UIImage? {
        guard let raw = task.qrImageDataURL else { return nil }
        let base64: String
        if let comma = raw.firstIndex(of: ",") {
            base64 = String(raw[raw.index(after: comma)...])
        } else {
            base64 = raw
        }
        guard let data = Data(base64Encoded: base64) else { return nil }
        return UIImage(data: data)
    }

    var body: some View {
        ZStack {
            AmbientBackground(style: .plain).ignoresSafeArea()
            VStack(spacing: 16) {
                Capsule()
                    .fill(Color.white.opacity(0.22))
                    .frame(width: 38, height: 5)
                    .padding(.top, 8)
                Text("\(title)扫码登录")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Color.thText)
                Text("打开对应的手机 App，扫一扫下面的二维码")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.thSecondary)

                ZStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color.white)
                    if let qrImage {
                        Image(uiImage: qrImage)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .padding(14)
                    } else {
                        Image(systemName: "qrcode")
                            .font(.system(size: 84, weight: .regular))
                            .foregroundStyle(Color.black.opacity(0.78))
                    }
                }
                .frame(width: 252, height: 252)
                .overlay(alignment: .center) {
                    if succeeded {
                        ZStack {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(Color.white.opacity(0.93))
                            VStack(spacing: 8) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 44, weight: .semibold))
                                    .foregroundStyle(Color.thGreen)
                                Text("登录成功")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(Color(hex: 0x1D1408))
                            }
                        }
                    }
                }

                if let errorMessage {
                    VStack(spacing: 10) {
                        Text(errorMessage)
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(Color.thRed)
                            .multilineTextAlignment(.center)
                        Button {
                            dismiss()
                        } label: {
                            Text("关闭")
                                .font(.system(size: 14.5, weight: .semibold))
                                .foregroundStyle(Color.thText)
                                .padding(.horizontal, 22)
                                .frame(height: 40)
                                .glassPill(selected: false)
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    HStack(spacing: 8) {
                        if !succeeded {
                            ProgressView().tint(Color.thAccent).scaleEffect(0.85)
                        }
                        Text(succeeded ? "已同步到所有猫源" : (statusMessage.isEmpty ? task.message : statusMessage))
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(Color.thText.opacity(0.9))
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 36)

                    if task.qrURL != nil, qrImage == nil {
                        Text(task.qrURL ?? "")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(Color.thTertiary)
                            .lineLimit(2)
                            .truncationMode(.middle)
                    }

                    Button {
                        dismiss()
                    } label: {
                        Text("取消")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(Color.thSecondary)
                            .padding(.horizontal, 22)
                            .frame(height: 40)
                            .glassPill(selected: false)
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 6)
            }
            .padding(.horizontal, 24)
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
        .task(id: task.id) { await pollLoop() }
        .onDisappear {
            if !succeeded {
                let taskId = task.taskId
                Task { await app.cancelCloudLogin(taskId: taskId) }
            }
        }
    }

    @MainActor
    private func pollLoop() async {
        statusMessage = task.message
        for _ in 0..<150 {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if Task.isCancelled || succeeded { return }
            do {
                let result = try await app.pollCloudLogin(provider: task.provider, taskId: task.taskId)
                if !result.message.isEmpty { statusMessage = result.message }
                if result.terminal {
                    if result.succeeded {
                        succeeded = true
                        app.showBanner("\(title)登录成功，已同步到所有猫源", kind: .success)
                        try? await Task.sleep(nanoseconds: 900_000_000)
                        dismiss()
                    } else {
                        errorMessage = result.message.isEmpty ? "二维码已过期，请重新获取" : result.message
                    }
                    return
                }
            } catch {
                errorMessage = error.readableMessage
                return
            }
        }
        errorMessage = "二维码已过期，请重新获取"
    }
}

// MARK: - Manual credential sheet

private struct CloudManualLoginSheet: View {
    let provider: CloudProviderKind

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var primary = ""
    @State private var secondary = ""
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        ZStack {
            AmbientBackground(style: .plain).ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    Capsule()
                        .fill(Color.white.opacity(0.22))
                        .frame(width: 38, height: 5)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                    Text("手动登录 · \(provider.title)")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(Color.thText)
                    Text(manualDescription)
                        .font(.system(size: 13))
                        .foregroundStyle(Color.thSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    fieldView(title: primaryFieldTitle, text: $primary, isSecure: false, multiline: !isAccountForm)
                    if usesSecondaryField {
                        fieldView(title: secondaryFieldTitle, text: $secondary, isSecure: provider == .pan123, multiline: !isAccountForm)
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color.thRed)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    HStack(spacing: 10) {
                        Button {
                            dismiss()
                        } label: {
                            Text("取消")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Color.thText)
                                .frame(maxWidth: .infinity)
                                .frame(height: 48)
                                .glassPill(selected: false)
                        }
                        .buttonStyle(.plain)
                        Button {
                            Task { await save() }
                        } label: {
                            HStack(spacing: 7) {
                                if isSaving {
                                    ProgressView().tint(Color(hex: 0x1D1408)).scaleEffect(0.8)
                                }
                                Text(isSaving ? "正在保存…" : "保存并登录")
                                    .font(.system(size: 15, weight: .bold))
                            }
                            .foregroundStyle(Color(hex: 0x1D1408))
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(Color.thAccent, in: Capsule(style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(isSaving)
                    }
                    .padding(.top, 4)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
    }

    private var isAccountForm: Bool { provider == .pan123 }
    private var usesSecondaryField: Bool { provider == .pan123 || provider == .uc }

    private var primaryFieldTitle: String {
        switch provider {
        case .pan123: return "账号"
        case .uc: return "Cookie"
        case .guangya: return "Token JSON"
        default: return "Cookie"
        }
    }

    private var secondaryFieldTitle: String { provider == .pan123 ? "密码" : "Token" }

    private var manualDescription: String {
        switch provider {
        case .quark: return "在浏览器登录夸克网页版后，从开发者工具或 Cookie 导出工具复制完整 Cookie（包含 __pus 等字段）。"
        case .uc: return "填写 UC 网页版 Cookie；如需 Token 可一并填写，至少填写其中一项。推荐直接使用扫码登录。"
        case .baidu: return "在浏览器登录百度网盘后复制完整 Cookie（包含 BDUSS、STOKEN 等字段）。"
        case .pan115: return "从浏览器或抓包工具复制 115 Cookie（通常包含 UID、CID、SEID、KID 字段）。"
        case .pan189: return "在浏览器登录天翼云盘后复制完整 Cookie。"
        case .guangya: return "粘贴光鸭云盘的 Token JSON（以 { 开头、以 } 结尾）。"
        case .pan123: return "输入 123 云盘账号和密码，TurboHub 会调用源脚本登录并保存令牌。"
        }
    }

    @ViewBuilder
    private func fieldView(title: String, text: Binding<String>, isSecure: Bool, multiline: Bool) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.thSecondary)
            Group {
                if multiline {
                    TextEditor(text: text)
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(Color.thText)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 120)
                        .padding(10)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                } else if isSecure {
                    SecureField(title, text: text)
                        .textFieldStyle(.plain)
                        .foregroundStyle(Color.thText)
                        .padding(.horizontal, 13)
                        .frame(height: 46)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8))
                } else {
                    TextField(title, text: text)
                        .textFieldStyle(.plain)
                        .foregroundStyle(Color.thText)
                        .padding(.horizontal, 13)
                        .frame(height: 46)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }
            }
        }
    }

    @MainActor
    private func save() async {
        let first = primary.trimmingCharacters(in: .whitespacesAndNewlines)
        let second = secondary.trimmingCharacters(in: .whitespacesAndNewlines)
        if first.isEmpty && second.isEmpty {
            errorMessage = "请先填写登录信息"
            return
        }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            switch provider {
            case .quark:
                try await app.saveCloudCredential(path: "/website/api/quark/cookie", values: ["value": first])
            case .baidu:
                try await app.saveCloudCredential(path: "/website/api/credential/baidu/cookie", values: ["value": first])
            case .pan115:
                try await app.saveCloudCredential(path: "/website/api/pan115/cookie", values: ["value": first])
            case .pan189:
                try await app.saveCloudCredential(path: "/website/api/pan189/cookie", values: ["value": first])
            case .guangya:
                guard let data = first.data(using: .utf8),
                      (try? JSONSerialization.jsonObject(with: data)) != nil else {
                    errorMessage = "光鸭 Token 需要是有效的 JSON"
                    return
                }
                try await app.saveCloudCredential(path: "/website/api/guangya/token", values: ["value": first])
            case .pan123:
                guard !first.isEmpty, !second.isEmpty else {
                    errorMessage = "请输入 123 账号和密码"
                    return
                }
                try await app.saveCloudCredential(path: "/website/api/pan123/account", values: ["account": first, "password": second])
            case .uc:
                var saved = false
                if !first.isEmpty {
                    try await app.saveCloudCredential(path: "/website/api/credential/uc/cookie", values: ["value": first])
                    saved = true
                }
                if !second.isEmpty {
                    try await app.saveCloudCredential(path: "/website/api/credential/uc/token", values: ["value": second])
                    saved = true
                }
                if !saved { errorMessage = "请填写 Cookie 或 Token"; return }
            }
            app.showBanner("\(provider.title)登录信息已保存，并同步到所有猫源", kind: .success)
            dismiss()
        } catch {
            errorMessage = cloudFriendlyMessage(error)
        }
    }
}
