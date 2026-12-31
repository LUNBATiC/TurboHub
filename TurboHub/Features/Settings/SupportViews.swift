import SwiftUI
import UIKit

// MARK: - External players

struct ExternalPlayersView: View {
    @Environment(AppModel.self) private var app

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

                    ScreenTitle(title: "外部播放器", subtitle: "Infuse、SenPlayer 与实验性 Rex 桥接")

                    introCard

                    ForEach(ExternalPlayerID.allCases) { player in
                        playerCard(player)
                    }

                    Text("安装状态通过系统 canOpenURL 检测；检测不到不代表绝对不能调用。播放器版本与系统策略可能影响 URL Scheme 的可用性。")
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
    }

    private var introCard: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle().fill(Color.thAccent.opacity(0.16))
                Image(systemName: "play.rectangle.on.rectangle.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.thAccent)
            }
            .frame(width: 42, height: 42)
            VStack(alignment: .leading, spacing: 4) {
                Text("TurboHub 不做播放内核")
                    .font(.system(size: 15.5, weight: .bold))
                    .foregroundStyle(Color.thText)
                Text("解析出的地址交给你点选的播放器接管。网盘原画地址往往需要 Cookie、Referer 或特定 User-Agent，而外部播放器的 URL Scheme 无法携带请求头：TurboHub 因此通过本机代理转发，并在播放期间保持后台运行。Infuse 归还时会回传 position；SenPlayer 已附带标准回调参数，返回 position 时也会记录，否则只记录打开过的条目。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.thSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(15)
        .glassCard(radius: 21, tint: Color(hex: 0x261C14), tintOpacity: 0.66)
    }

    private func playerCard(_ player: ExternalPlayerID) -> some View {
        let installed = ExternalPlayerAdapter.isInstalled(player)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.white.opacity(0.07))
                    Image(systemName: player.iconName)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(installed ? Color.thAccent : Color.thSecondary)
                }
                .frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 7) {
                        Text(player.displayName)
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(Color.thText)
                        InfoBadge(text: player.badgeText, color: player.badgeTint)
                    }
                    Text(installed ? "本机已安装（可被 canOpenURL 检测）" : "本机未检测到；仍可安装后使用")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(installed ? Color.thGreen : Color.thTertiary)
                }
                Spacer(minLength: 0)
            }

            Text(player.interfaceSummary)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Color.thText.opacity(0.86))
                .fixedSize(horizontal: false, vertical: true)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            Text(player.engineSummary)
                .font(.system(size: 12.5))
                .foregroundStyle(Color.thText.opacity(0.86))
                .fixedSize(horizontal: false, vertical: true)

            HStack(alignment: .top, spacing: 8) {
                Image(systemName: player.supportsProgressCallback ? "checkmark.circle.fill" : "info.circle.fill")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(player.supportsProgressCallback ? Color.thGreen : Color.thAccent)
                    .padding(.top, 1)
                Text(capabilityText(player))
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.thSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if player == .rex {
                VStack(alignment: .leading, spacing: 9) {
                    Text("桥接模块")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(Color.thText)
                    Text("Rex 没有公开的播放 Scheme，所以播放任务由 Rex 内的这个模块接收。模块只读取 TurboHub 发来的影片、剧集编号与临时本机地址，不读写你的网盘凭据。")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.thSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Button {
                            Task {
                                if let url = RexBridge.installURL(), await RexBridge.open(url) {
                                    app.showBanner("已请求 Rex 安装桥接模块", kind: .info)
                                } else {
                                    app.showBanner("无法唤起 Rex，可改用下面的导出文件方式", kind: .error)
                                }
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "arrow.down.app.fill")
                                    .font(.system(size: 12, weight: .bold))
                                Text("安装到 Rex")
                                    .font(.system(size: 13, weight: .bold))
                            }
                            .foregroundStyle(Color(hex: 0x1D1408))
                            .padding(.horizontal, 13)
                            .frame(height: 36)
                            .background(Color.thAccent, in: Capsule(style: .continuous))
                        }
                        .buttonStyle(.plain)

                        Button {
                            UIPasteboard.general.string = RexBridge.moduleScriptURL
                            app.showBanner("模块地址已复制，可在 Rex 中从链接导入", kind: .success)
                        } label: {
                            Text("复制模块地址")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(Color.thText)
                                .padding(.horizontal, 12)
                                .frame(height: 36)
                                .glassPill(selected: false)
                        }
                        .buttonStyle(.plain)
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: 8) {
                        if let file = Bundle.main.url(forResource: "TurboHubBridge", withExtension: "js") {
                            ShareLink(item: file) {
                                HStack(spacing: 5) {
                                    Image(systemName: "square.and.arrow.up")
                                        .font(.system(size: 12, weight: .semibold))
                                    Text("导出模块文件")
                                        .font(.system(size: 12.5, weight: .semibold))
                                }
                                .foregroundStyle(Color.thText)
                                .padding(.horizontal, 12)
                                .frame(height: 36)
                                .glassPill(selected: false)
                            }
                        }
                        Button {
                            Task {
                                if let url = RexBridge.pingURL() {
                                    if await RexBridge.open(url) {
                                        app.showBanner("已请求 Rex 测试桥接，请查看 Rex 内的提示", kind: .info)
                                    } else {
                                        app.showBanner("无法唤起 Rex", kind: .error)
                                    }
                                }
                            }
                        } label: {
                            Text("测试连接")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(Color.thText)
                                .padding(.horizontal, 12)
                                .frame(height: 36)
                                .glassPill(selected: false)
                        }
                        .buttonStyle(.plain)
                        Spacer(minLength: 0)
                    }
                    Text("播放时打开 Rex → TurboHub 桥接 → 「最近发送」，点开条目即用 Rex 自己的播放器播放。首次使用若 Rex 没有反应，用“导出模块文件”在 Rex 里手动导入一次。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.thTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            Text(player.docsNote)
                .font(.system(size: 11.5))
                .foregroundStyle(Color.thTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .glassCard(radius: 22)
    }

    private func capabilityText(_ player: ExternalPlayerID) -> String {
        switch player {
        case .infuse:
            return "进度回调：支持。x-success 返回 lastPlayedUrl 与 position（秒），TurboHub 据此写入续播位置；不返回状态或时长。支持传入 filename 与起播 position，但 URL Scheme 不支持自定义请求头，因此由 TurboHub 本机代理补上。"
        case .rex:
            return "实验功能 · 需要 Rex 模块引擎 0.1.0。导入后测试，在 Rex 查看来自 turbohub 的提示；发送后打开「最近发送」。本机代理中断或过期时请重新发送。"
        case .senplayer:
            return "进度回调：未查到官方公开字段；TurboHub 已附带标准 x-callback-url 参数，若播放器返回 position 会自动写入，否则只记录打开过的条目。"
        }
    }
}

// MARK: - Diagnostics

struct DiagnosticsView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ZStack {
            AmbientBackground(style: .settings)
                .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 15) {
                    HStack(spacing: 10) {
                        BackCircleButton()
                        Spacer()
                        GlassCircleButton(systemName: "doc.on.doc", size: 42) {
                            copyAll()
                        }
                        .accessibilityLabel("复制全部诊断日志")
                        GlassCircleButton(systemName: "trash", size: 42) {
                            app.clearDiagnostics()
                            app.showBanner("诊断日志已清空", kind: .info)
                        }
                        .accessibilityLabel("清空诊断日志")
                    }
                    .padding(.top, 4)

                    ScreenTitle(title: "诊断日志", subtitle: "记录连接步骤、超时、校验、脚本运行与播放器回调；不记录完整媒体地址的查询参数")

                    if app.diagnostics.isEmpty {
                        VStack(spacing: 12) {
                            ZStack {
                                Circle().fill(Color.white.opacity(0.06))
                                Image(systemName: "doc.text.magnifyingglass")
                                    .font(.system(size: 25, weight: .medium))
                                    .foregroundStyle(Color.thSecondary)
                            }
                            .frame(width: 62, height: 62)
                            Text("还没有诊断记录")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(Color.thText)
                            Text("连接媒体库、浏览或播放失败时，这里会按时间列出每一步的结果与原因，方便复制反馈。")
                                .font(.system(size: 13))
                                .foregroundStyle(Color.thSecondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 16)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 34)
                        .glassCard(radius: 22)
                    } else {
                        LazyVStack(spacing: 10) {
                            ForEach(app.diagnostics) { event in
                                DiagnosticEventCard(event: event)
                            }
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 40)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.dark)
    }

    private func copyAll() {
        guard !app.diagnostics.isEmpty else {
            app.showBanner("没有可复制的诊断记录", kind: .info)
            return
        }
        UIPasteboard.general.string = app.diagnosticsText()
        app.showBanner("诊断日志已复制", kind: .success)
    }
}

private struct DiagnosticEventCard: View {
    let event: DiagnosticEvent

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: iconName)
                .font(.system(size: 15.5, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 21, height: 21)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 7) {
                    Text(event.stage)
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(color)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    Text(timeText)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(Color.thTertiary)
                    if let duration = event.durationMs {
                        Text(duration < 1000 ? "\(duration) ms" : String(format: "%.1f s", Double(duration) / 1000))
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(Color.thTertiary)
                    }
                    Spacer(minLength: 0)
                }
                Text(event.message)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(Color.thText)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                if let detail = event.detail, !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Color.thSecondary)
                        .lineLimit(9)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 18, tintOpacity: 0.66)
    }

    private var iconName: String {
        switch event.level {
        case .info: return "info.circle.fill"
        case .success: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        }
    }

    private var color: Color {
        switch event.level {
        case .info: return .thBlue
        case .success: return .thGreen
        case .warning: return .thAccent
        case .error: return .thRed
        }
    }

    private var timeText: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM-dd HH:mm:ss"
        return formatter.string(from: event.timestamp)
    }
}

// MARK: - About

struct AboutView: View {
    @Environment(AppModel.self) private var app

    private var versionText: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "版本 \(version)（\(build)）"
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

                    hero

                    aboutCard(
                        title: "从第一天分开的四层",
                        icon: "square.stack.3d.up.fill",
                        rows: [
                            ("SharedCore（纯 Swift 包）", "来源识别、MD5 / SHA-256、ZIP 解包、Open 协议解析、分页筛选、详情线路、播放响应、媒体库与观看记录模型、名称解析；不依赖 SwiftUI 或 UIKit。"),
                            ("平台 UI（SwiftUI）", "深色模糊背景、圆角分组与琥珀强调；iPhone 优先，后续 tvOS 复用同一套 SharedCore 与大屏交互。"),
                            ("脚本运行环境（可替换）", "内嵌 Node 26（无 JIT）运行经你确认信任的 CatPaw index.js；对 UI 只暴露 SourceTransport 接口。"),
                            ("外部跳转适配", "Infuse 与 SenPlayer 的 URL Scheme 构造、安装检测、回调解析与本机媒体代理（请求头注入、Range/HEAD 透传、重定向跟随与 HLS 分片改写），独立于 SharedCore 与界面。")
                        ]
                    )

                    aboutCard(
                        title: "已核实并实现的协议",
                        icon: "checkmark.seal.fill",
                        rows: [
                            ("猫源入口（示例已实测）", "https://cat.shayin.cc.cd/vip/index.js.md5 只返回 32 位十六进制 MD5（1a40d22b…cbe6）。TurboHub 会继续下载 index.js，核对 MD5 一致后才算校验通过，不会把校验值当成媒体列表。"),
                            ("Open 服务 /config", "GET /config 返回站点列表；每个站点通过 POST init、home、category、search、detail、play 调用。不运行任何本地脚本。"),
                            ("CatPaw 分发包", "index.js 是 CommonJS 程序，导出 start(config) 并在本地启动 HTTP 服务，再提供同一套 /config 与 /spider 接口；dist.zip 会解压出 index.js 与可选的 index.config.js。"),
                            ("外部播放器", "Infuse 官方 API 明确回传 position；SenPlayer 只验证了启动地址，不回传进度。两者都支持 MKV、MP4、ISO 等原盘格式；猫源与 115 等网盘线路的请求头、HLS 与 Range 由 TurboHub 本机代理负责。")
                        ]
                    )

                    aboutCard(
                        title: "依赖与边界",
                        icon: "shippingbox.fill",
                        rows: [
                            ("内嵌 Node 运行时", "NodeMobile.xcframework，来自 jo32/nodejs-mobile 的 v26.13.0-tvbox.2 预编译版本（Node.js 26 LTS、无 JIT、支持 iOS / tvOS），通过 SwiftPM 二进制目标按 SHA-256 固定版本解析。"),
                            ("不新增其他第三方包", "ZIP 读取（存储与 Deflate）与 CRC32 校验都在 SharedCore 内实现；网络使用系统的 URLSession。"),
                            ("生命周期", "外部播放期间使用静音后台音频会话保持本机 Node 与播放代理在线，避免 iOS 挂起应用导致网盘代理地址无响应；收到 Infuse 回调或达到 8 小时上限后自动停止。"),
                            ("安全边界", "猫源脚本是第三方程序，在应用内嵌的 Node 进程中运行，并不是强隔离沙箱。TurboHub 在首次运行和脚本指纹变化时都会请求你确认；本地源配置目录与媒体库数据分开保存。"),
                            ("内容声明", "TurboHub 不提供、不托管任何影视内容，也不内置播放内核。请只添加你信任并有权访问的来源，并遵守当地法律法规与第三方服务条款。")
                        ]
                    )

                    Text("TurboHub · 原生 SwiftUI · 中文界面 · 先为 iPhone 设计")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.thTertiary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 40)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.dark)
    }

    private var hero: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.thAccent.opacity(0.45), lineWidth: 1)
                Image(systemName: "bolt.horizontal.circle.fill")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(Color.thAccent)
            }
            .frame(width: 70, height: 70)
            VStack(alignment: .leading, spacing: 5) {
                Text("TurboHub")
                    .font(.system(size: 27, weight: .bold))
                    .foregroundStyle(Color.thText)
                Text("猫源与 Open 服务中枢 · 外部播放器交接")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.thSecondary)
                Text(versionText)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.thAccent)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .glassCard(radius: 24, tint: Color(hex: 0x261C14), tintOpacity: 0.68)
    }

    private func aboutCard(title: String, icon: String, rows: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.thAccent)
                Text(title)
                    .font(.thHeadline(16.5))
                    .foregroundStyle(Color.thText)
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                if index > 0 {
                    Divider().overlay(Color.white.opacity(0.08))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(row.0)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Color.thText.opacity(0.94))
                    Text(row.1)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color.thSecondary)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 22)
    }
}
