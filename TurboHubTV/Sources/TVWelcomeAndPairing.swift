import SwiftUI
import UIKit

struct TVWelcomeView: View {
    @Environment(TVCompanionServer.self) private var companion

    var body: some View {
        ZStack {
            TVAmbientBackground(style: .connect)
                .ignoresSafeArea()

            HStack(alignment: .center, spacing: 70) {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("TurboHub")
                            .font(.system(size: 72, weight: .heavy))
                            .foregroundStyle(Color.thText)
                        Text("Apple TV · 手机扫码完成配置")
                            .font(.system(size: 30, weight: .bold))
                            .foregroundStyle(Color.thAccent)
                    }

                    Text("电视遥控器不适合输入链接与 Cookie。用手机扫描右侧二维码，在手机上完成全部设置，Apple TV 会自动同步并进入首页。")
                        .font(.system(size: 23))
                        .foregroundStyle(Color.thSecondary)
                        .lineSpacing(6)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 780, alignment: .leading)

                    VStack(alignment: .leading, spacing: 14) {
                        instructionRow(number: "1", text: "让手机与 Apple TV 连接同一个 Wi-Fi")
                        instructionRow(number: "2", text: "用手机相机扫描右侧二维码，打开 TurboHub 配对页")
                        instructionRow(number: "3", text: "在手机上添加猫源 / Open 服务，或登录网盘账号与 TMDB")
                    }
                    .padding(.top, 4)

                    Text("来源、脚本与登录凭据只保存在这台 Apple TV 上。")
                        .font(.system(size: 16))
                        .foregroundStyle(Color.thTertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(spacing: 16) {
                    TVPairingPanel(side: 360)
                }
                .padding(28)
                .tvGlassCard(radius: 30, tint: Color(hex: 0x19141F), tintOpacity: 0.86)
            }
            .padding(.horizontal, 86)
            .padding(.vertical, 56)
        }
        .preferredColorScheme(.dark)
    }

    private func instructionRow(number: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(number)
                .font(.system(size: 16, weight: .heavy))
                .foregroundStyle(Color(hex: 0x1D1408))
                .frame(width: 28, height: 28)
                .background(Color.thAccent, in: Circle())
            Text(text)
                .font(.system(size: 21, weight: .medium))
                .foregroundStyle(Color.thText.opacity(0.92))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct TVPairingPanel: View {
    @Environment(TVCompanionServer.self) private var companion
    var side: CGFloat = 340

    var body: some View {
        VStack(spacing: 14) {
            if let pairURL = companion.pairURL {
                TVQRCodeStringView(string: pairURL.absoluteString, side: side)
                Text("手机扫码打开配置页")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Color.thText)
                Text(pairURL.absoluteString)
                    .font(.system(size: 12.5, design: .monospaced))
                    .foregroundStyle(Color.thTertiary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .multilineTextAlignment(.center)
            } else if let message = companion.errorMessage {
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 58, weight: .medium))
                    .foregroundStyle(Color.thAccent)
                Text(message)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.thSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button("重新获取配对地址") {
                    companion.refreshPairingAddress()
                }
                .buttonStyle(TVGlassButtonStyle(prominent: true)).focusEffectDisabled()
            } else {
                ProgressView()
                    .tint(Color.thAccent)
                    .scaleEffect(1.5)
                    .frame(width: side, height: side)
                Text("正在准备手机配对服务…")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.thSecondary)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct TVPairingSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            TVAmbientBackground(style: .settings)
                .ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 22) {
                    Text("手机扫码配置")
                        .font(.system(size: 38, weight: .bold))
                        .foregroundStyle(Color.thText)
                    Text("用手机扫描二维码，在手机上完成来源、网盘账号、TMDB 与诊断管理；所有修改会立即同步到电视。")
                        .font(.system(size: 21))
                        .foregroundStyle(Color.thSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 900)
                        .fixedSize(horizontal: false, vertical: true)
                    TVPairingPanel(side: 340)
                    Button("关闭") {
                        dismiss()
                    }
                    .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                }
                .padding(.horizontal, 48)
                .padding(.vertical, 40)
            }
        }
        .preferredColorScheme(.dark)
    }
}

struct TVCloudQRLoginOverlay: View {
    let session: TVQRSession

    @Environment(AppModel.self) private var app
    @Environment(TVCompanionServer.self) private var companion
    @State private var statusMessage = ""
    @State private var errorMessage: String?
    @State private var succeeded = false
    @FocusState private var actionFocused: Bool

    private var qrImage: UIImage? {
        if let image = TVQRCodeRenderer.image(fromDataURL: session.task.qrImageDataURL) {
            return image
        }
        if let qrURL = session.task.qrURL, !qrURL.isEmpty {
            return TVQRCodeRenderer.image(from: qrURL, side: 900)
        }
        return nil
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.82)
                .ignoresSafeArea()

            VStack(spacing: 20) {
                Text("\(session.title)扫码登录")
                    .font(.system(size: 38, weight: .bold))
                    .foregroundStyle(Color.thText)
                Text("请用对应的手机 App 扫描电视屏幕上的二维码")
                    .font(.system(size: 22))
                    .foregroundStyle(Color.thSecondary)

                ZStack {
                    TVQRCodeView(image: qrImage, side: 430)
                    if succeeded {
                        ZStack {
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .fill(.ultraThinMaterial)
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .fill(Color.white.opacity(0.16))
                            VStack(spacing: 14) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 84, weight: .semibold))
                                    .foregroundStyle(Color.thGreen)
                                Text("登录成功")
                                    .font(.system(size: 28, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                        }
                        .frame(width: 430, height: 430)
                        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white.opacity(0.35), lineWidth: 1))
                    }
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.system(size: 21, weight: .medium))
                        .foregroundStyle(Color.thRed)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 760)
                    Button("关闭") {
                        companion.clearQRLogin()
                    }
                    .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                    .focused($actionFocused)
                } else {
                    HStack(spacing: 12) {
                        if !succeeded {
                            ProgressView()
                                .tint(Color.thAccent)
                                .scaleEffect(1.1)
                        }
                        Text(succeeded ? "已同步到所有猫源" : (statusMessage.isEmpty ? session.task.message : statusMessage))
                            .font(.system(size: 21, weight: .medium))
                            .foregroundStyle(Color.thText.opacity(0.92))
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: 780)

                    if !succeeded {
                        Button("取消登录") {
                            let taskID = session.task.taskId
                            let wasSucceeded = succeeded
                            companion.clearQRLogin()
                            if !wasSucceeded {
                                Task { await app.cancelCloudLogin(taskId: taskID) }
                            }
                        }
                        .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                        .focused($actionFocused)
                    }
                }
            }
            .padding(.horizontal, 44)
            .padding(.vertical, 34)
            .tvGlassCard(radius: 34, tint: Color(hex: 0x15111B), tintOpacity: 0.95)
            .padding(40)
        }
        .preferredColorScheme(.dark)
        .onAppear {
            DispatchQueue.main.async { actionFocused = true }
        }
        .onChange(of: errorMessage) { _, _ in
            DispatchQueue.main.async { actionFocused = true }
        }
        .task(id: session.id) { await pollLoop() }
        .onDisappear {
            if !succeeded {
                let taskID = session.task.taskId
                Task { await app.cancelCloudLogin(taskId: taskID) }
            }
        }
    }

    @MainActor
    private func pollLoop() async {
        statusMessage = session.task.message
        for _ in 0..<150 {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if Task.isCancelled || succeeded { return }
            if companion.qrLogin?.id != session.id { return }
            do {
                let result = try await app.pollCloudLogin(provider: session.task.provider, taskId: session.task.taskId)
                if !result.message.isEmpty { statusMessage = result.message }
                if result.terminal {
                    if result.succeeded {
                        succeeded = true
                        statusMessage = "登录成功，已同步到所有猫源"
                        companion.completeQRLogin(success: true, message: "\(session.title)登录成功，已同步到所有猫源")
                        app.showBanner("\(session.title)登录成功，已同步到所有猫源", kind: .success)
                        try? await Task.sleep(nanoseconds: 1_200_000_000)
                        companion.clearQRLogin()
                    } else {
                        let message = result.message.isEmpty ? "二维码已过期，请重新获取" : result.message
                        errorMessage = message
                        companion.completeQRLogin(success: false, message: message)
                    }
                    return
                }
            } catch {
                let message = error.readableMessage
                errorMessage = message
                companion.completeQRLogin(success: false, message: message)
                return
            }
        }
        let message = "二维码已过期，请重新获取"
        errorMessage = message
        companion.completeQRLogin(success: false, message: message)
    }
}

struct TVPhoneCenterView: View {
    @Environment(TVCompanionServer.self) private var companion
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            TVAmbientBackground(style: .plain)
                .ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    HStack {
                        Button("返回") { dismiss() }
                            .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                        Spacer()
                    }
                    Text("源设置中心")
                        .font(.system(size: 44, weight: .bold))
                        .foregroundStyle(Color.thText)
                    Text("Apple TV 没有内置浏览器，源脚本自带的设置中心已适配到手机：扫描二维码即可在手机浏览器操作网盘登录、显示转码与更多配置。")
                        .font(.system(size: 23))
                        .foregroundStyle(Color.thSecondary)
                        .frame(maxWidth: 1200, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(alignment: .top, spacing: 46) {
                        if let url = companion.websiteProxyEntryURL {
                            VStack(spacing: 14) {
                                TVQRCodeStringView(string: url.absoluteString, side: 380)
                                Text("手机扫码打开源设置中心")
                                    .font(.system(size: 22, weight: .bold))
                                    .foregroundStyle(Color.thText)
                                Text(url.absoluteString)
                                    .font(.system(size: 13, design: .monospaced))
                                    .foregroundStyle(Color.thTertiary)
                                    .lineLimit(2)
                                    .truncationMode(.middle)
                            }
                            .padding(26)
                            .tvGlassCard(radius: 28)
                        } else {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("还没有可用的猫源运行环境")
                                    .font(.system(size: 24, weight: .bold))
                                    .foregroundStyle(Color.thText)
                                Text("先在手机上添加一个猫源订阅并让电视连接成功，再打开源设置中心。")
                                    .font(.system(size: 19))
                                    .foregroundStyle(Color.thSecondary)
                                Button("重新获取配对地址") {
                                    companion.refreshPairingAddress()
                                }
                                .buttonStyle(TVGlassButtonStyle()).focusEffectDisabled()
                            }
                            .padding(26)
                            .tvGlassCard(radius: 26)
                        }

                        VStack(alignment: .leading, spacing: 12) {
                            tipRow("1", "手机与 Apple TV 连接同一个 Wi-Fi")
                            tipRow("2", "扫描左侧二维码，在手机浏览器里操作源配置中心")
                            tipRow("3", "登录完成后回到电视，重新打开详情或播放即可")
                            Text("源配置中心的所有页面与请求都由 Apple TV 本机代理转发，凭据只保存在电视本机。")
                                .font(.system(size: 17))
                                .foregroundStyle(Color.thTertiary)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 6)
                        }
                        .frame(maxWidth: 760, alignment: .leading)
                    }
                }
                .padding(.horizontal, 48)
                .padding(.vertical, 44)
            }
        }
        .preferredColorScheme(.dark)
    }

    private func tipRow(_ number: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(number)
                .font(.system(size: 15, weight: .heavy))
                .foregroundStyle(Color(hex: 0x1D1408))
                .frame(width: 26, height: 26)
                .background(Color.thAccent, in: Circle())
            Text(text)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(Color.thText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
