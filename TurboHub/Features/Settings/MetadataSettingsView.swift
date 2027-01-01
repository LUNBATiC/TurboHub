import SwiftUI
import UIKit

struct MetadataSettingsView: View {
    @Environment(AppModel.self) private var app

    @State private var keyInput = ""
    @State private var revealed = false
    @State private var isTesting = false
    @State private var testMessage: String?
    @State private var testSucceeded = false
    @FocusState private var inputFocused: Bool

    private var savedKey: String? { TMDBKeyStore.apiKey }
    private var bundledKeyAvailable: Bool {
        guard let bundled = ApiKeyManager.shared.get(key: "TMDB_API_KEY")?
            .trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        return !bundled.isEmpty
    }
    private var isConfigured: Bool { TMDBService.hasAPIKey }

    private var keySourceText: String {
        if savedKey != nil { return "本机填写" }
        if bundledKeyAvailable { return "内置密钥" }
        return "未配置"
    }

    var body: some View {
        ZStack {
            AmbientBackground(style: .settings)
                .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        BackCircleButton()
                        Spacer()
                    }
                    .padding(.top, 4)

                    ScreenTitle(title: "影片元数据", subtitle: "TMDB 中文片名、标题 Logo、背景图、评分与演职员")

                    introCard
                    statusCard
                    inputCard
                    acquireCard
                    footnote
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.dark)
        .task {
            keyInput = savedKey ?? ""
        }
        .alert("提示", isPresented: Binding(get: { testFailureAlert != nil }, set: { if !$0 { testFailureAlert = nil } })) {
            Button("好", role: .cancel) { }
        } message: {
            Text(testFailureAlert ?? "")
        }
    }

    @State private var testFailureAlert: String?

    private var introCard: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle().fill(Color.thAccent.opacity(0.16))
                Image(systemName: "text.below.photo.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.thAccent)
            }
            .frame(width: 42, height: 42)
            VStack(alignment: .leading, spacing: 5) {
                Text("让详情页更像一台正式的影视 App")
                    .font(.system(size: 15.5, weight: .bold))
                    .foregroundStyle(Color.thText)
                Text("配置后，详情页会优先使用 TMDB 的中文片名、标题 Logo、大背景图、评分、类型、简介、演职员与每集信息；匹配不到时自动回退到站点海报，不影响播放。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.thSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(15)
        .glassCard(radius: 21, tint: Color(hex: 0x261C14), tintOpacity: 0.66)
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: isConfigured ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(isConfigured ? Color.thGreen : Color.thAccent)
                Text(isConfigured ? "TMDB 已配置" : "TMDB 未配置")
                    .font(.system(size: 15.5, weight: .bold))
                    .foregroundStyle(Color.thText)
                InfoBadge(text: keySourceText, color: isConfigured ? .thGreen : .thSecondary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)

            RowDivider()
            SettingsRow(
                icon: "lock.shield",
                title: "保存位置",
                subtitle: "只保存在这台设备的钥匙串里，不会上传到任何服务器",
                showChevron: false
            ) { }
            RowDivider()
            Button {
                Task { await runTest() }
            } label: {
                HStack(spacing: 13) {
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.thAccent)
                        .frame(width: 26)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("测试 TMDB 连接")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color.thText)
                        Text(testMessage ?? "用一部示例影片调用接口，确认密钥可用")
                            .font(.system(size: 12))
                            .foregroundStyle(testSucceeded ? Color.thGreen : Color.thSecondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 4)
                    if isTesting {
                        ProgressView().tint(Color.thAccent).scaleEffect(0.8)
                    } else {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.thTertiary)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 13)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isTesting || !isConfigured)
            .opacity(isConfigured ? 1 : 0.55)
            RowDivider()
            SettingsRow(
                icon: "trash",
                title: "清除全部缓存",
                subtitle: "删除 TMDB 元数据缓存、评分、海报图片缓存与海报墙收录记录；自定义海报与手动匹配会保留",
                iconColor: .thRed,
                trailingText: "\(app.tvMetadata.cachedCount) 匹配 · \(app.tvMetadata.wallCount) 收录",
                showChevron: false
            ) {
                app.tvMetadata.clearAllCaches()
                app.showBanner("已清除全部 TMDB 与海报墙缓存", kind: .info)
            }
        }
        .glassCard(radius: 22)
    }

    private var inputCard: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text(savedKey == nil ? "填写 TMDB API Key" : "更新 TMDB API Key")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Color.thText)

            HStack(spacing: 8) {
                Group {
                    if revealed {
                        TextField("粘贴 API Key（v3 auth）", text: $keyInput)
                    } else {
                        SecureField("粘贴 API Key（v3 auth）", text: $keyInput)
                    }
                }
                .focused($inputFocused)
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(Color.thText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, 13)
                .frame(height: 46)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8))

                Button {
                    revealed.toggle()
                } label: {
                    Image(systemName: revealed ? "eye.slash" : "eye")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.thSecondary)
                        .frame(width: 42, height: 46)
                        .glassPill(selected: false)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(revealed ? "隐藏密钥" : "显示密钥")
            }

            HStack(spacing: 9) {
                Button {
                    if let paste = UIPasteboard.general.string {
                        keyInput = paste.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                } label: {
                    Text("粘贴剪贴板")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.thText)
                        .padding(.horizontal, 13)
                        .frame(height: 38)
                        .glassPill(selected: false)
                }
                .buttonStyle(.plain)

                Spacer(minLength: 0)

                if savedKey != nil {
                    Button {
                        TMDBKeyStore.clear()
                        keyInput = ""
                        testMessage = nil
                        testSucceeded = false
                        app.showBanner(bundledKeyAvailable ? "已清除填写的密钥，改用内置密钥" : "已清除 TMDB 密钥", kind: .info)
                    } label: {
                        Text("清除")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(Color.thSecondary)
                            .padding(.horizontal, 12)
                            .frame(height: 38)
                    }
                    .buttonStyle(.plain)
                }
            }

            PrimaryAmberButton(title: "保存密钥", systemImage: "checkmark", isEnabled: !keyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                inputFocused = false
                guard TMDBKeyStore.save(keyInput) else {
                    testFailureAlert = "密钥无法写入钥匙串，请稍后再试"
                    return
                }
                testMessage = nil
                testSucceeded = false
                app.showBanner("TMDB 密钥已保存，回到详情页即可匹配", kind: .success)
                app.log(.info, stage: "元数据", message: "已保存 TMDB API Key", detail: "长度 \(keyInput.count) 字符 · 保存在本机钥匙串")
            }
        }
        .padding(16)
        .glassCard(radius: 22)
    }

    private var acquireCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("怎么拿到密钥")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Color.thText)
            Text("注册免费的 TMDB 账号，在账号设置的 API 页面申请开发者密钥，复制“API Key (v3 auth)”那一串，粘贴到这里即可。全程免费。")
                .font(.system(size: 12.5))
                .foregroundStyle(Color.thSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Link(destination: URL(string: "https://www.themoviedb.org/settings/api")!) {
                HStack(spacing: 6) {
                    Image(systemName: "safari")
                        .font(.system(size: 13, weight: .semibold))
                    Text("打开 TMDB 申请页面")
                        .font(.system(size: 13.5, weight: .semibold))
                }
                .foregroundStyle(Color.thAccent)
                .padding(.horizontal, 14)
                .frame(height: 38)
                .glassPill(selected: true)
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 22)
    }

    private var footnote: some View {
        Text("详情页右上角的“匹配 TMDB / 更换匹配”可以手动搜索并选定正确影片，手动匹配会覆盖自动结果并保存在本机；“恢复自动匹配”只清除这条覆盖记录，不会删除密钥。TMDB 只提供影片资料，片源与播放地址仍来自你添加的媒体库。")
            .font(.system(size: 11.5))
            .foregroundStyle(Color.thTertiary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
    }

    @MainActor
    private func runTest() async {
        guard !isTesting else { return }
        isTesting = true
        testMessage = nil
        testSucceeded = false
        defer { isTesting = false }
        let results = await TMDBService.search(query: "繁花")
        if results.isEmpty {
            testMessage = "没有返回结果：密钥可能无效、未通过审核，或网络暂时不可用"
            app.log(.warning, stage: "元数据", message: "TMDB 测试未返回结果", detail: "检查密钥与网络")
            return
        }
        testSucceeded = true
        testMessage = "连接正常，返回 \(results.count) 个结果（示例：\(results[0].title)）"
        app.log(.success, stage: "元数据", message: "TMDB 连接正常", detail: "\(results.count) 个结果")
    }
}
