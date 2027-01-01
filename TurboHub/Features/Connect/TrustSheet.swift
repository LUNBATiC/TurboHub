import SwiftUI

struct TrustPayload: Identifiable {
    let id = UUID()
    let inspection: CatPawInspection
    var isReplacement: Bool = false
    var libraryID: UUID? = nil
}

struct TrustSheet: View {
    let payload: TrustPayload
    let onTrust: () -> Void
    let onCancel: () -> Void

    @Environment(\.dismiss) private var dismiss

    private var package: CatPawPackage? { payload.inspection.package }

    var body: some View {
        ZStack {
            AmbientBackground(style: .plain)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Capsule()
                        .fill(Color.white.opacity(0.22))
                        .frame(width: 38, height: 5)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)

                    HStack(spacing: 14) {
                        ZStack {
                            Circle().fill(Color.thAccent.opacity(0.16))
                            Image(systemName: "checkmark.shield.fill")
                                .font(.system(size: 25, weight: .semibold))
                                .foregroundStyle(Color.thAccent)
                        }
                        .frame(width: 52, height: 52)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(payload.isReplacement ? "信任并更新此脚本？" : "信任并运行此脚本？")
                                .font(.system(size: 25, weight: .bold))
                                .foregroundStyle(Color.thText)
                            Text("这是你确认前的最后一步；只有点击“信任并运行”后才会执行。")
                                .font(.thCaption(13))
                                .foregroundStyle(Color.thSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    if let package {
                        VStack(spacing: 0) {
                            trustRow(icon: "link", title: "来源", value: sourceText(package.approval), mono: true)
                            RowDivider()
                            trustRow(icon: "doc.text", title: "主脚本", value: "index.js · \(bytes(package.approval.scriptBytes))" + (package.approval.scriptEntryName.map { " · \($0)" } ?? ""))
                            RowDivider()
                            HStack(spacing: 14) {
                                Image(systemName: package.approval.checksumVerified ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(package.approval.checksumVerified ? Color.thGreen : Color.thAccent)
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("MD5 校验")
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(Color.thSecondary)
                                    Text(md5Text(package.approval))
                                        .font(.system(size: 13.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(Color.thText)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)
                            RowDivider()
                            trustRow(icon: "number", title: "SHA-256 指纹", value: package.approval.scriptSHA256, mono: true)
                            RowDivider()
                            trustRow(icon: "gearshape.2", title: "可选配置", value: configText(package))
                        }
                        .glassCard(radius: 22)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 9) {
                            Image(systemName: "exclamationmark.shield.fill")
                                .foregroundStyle(Color.thAccent)
                            Text("运行前请了解")
                                .font(.thHeadline(15))
                                .foregroundStyle(Color.thText)
                        }
                        Text("猫源脚本是第三方程序，会在 TurboHub 内嵌的 Node 运行时中执行，可以发起网络请求，并在自己的配置目录里保存数据；运行后脚本可读取本源保存的网盘登录信息。TurboHub 不会自动运行未知脚本；脚本内容变化时会重新请求你的确认。")
                            .font(.system(size: 13.5))
                            .foregroundStyle(Color.thSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("取消不会保存或执行这个脚本。")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color.thAccent.opacity(0.92))
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassCard(radius: 20, tint: Color(hex: 0x2A1E16), tintOpacity: 0.62)

                    VStack(spacing: 10) {
                        PrimaryAmberButton(title: payload.isReplacement ? "信任并更新" : "信任并运行", systemImage: "checkmark.shield.fill") {
                            let action = onTrust
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { action() }
                        }
                        GlassActionButton(title: "取消") {
                            let action = onCancel
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { action() }
                        }
                    }
                    .padding(.top, 2)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 28)
            }
        }
        .preferredColorScheme(.dark)
    }

    private func trustRow(icon: String, title: String, value: String, mono: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Color.thAccent)
                .frame(width: 24)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.thSecondary)
                Text(value)
                    .font(.system(size: mono ? 12 : 14, weight: mono ? .regular : .medium, design: mono ? .monospaced : .default))
                    .foregroundStyle(Color.thText)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }

    private func sourceText(_ approval: ScriptApproval) -> String {
        if let checksum = approval.checksumURL, !checksum.isEmpty { return checksum }
        if let source = approval.sourceURL, !source.isEmpty { return source }
        return approval.scriptEntryName ?? "本地导入"
    }

    private func md5Text(_ approval: ScriptApproval) -> String {
        if approval.checksumVerified, let expected = approval.expectedMD5 {
            return "一致 · \(expected)"
        }
        if approval.checksumProvided, let expected = approval.expectedMD5 {
            return "已读取 \(expected)"
        }
        return "未提供 MD5 · 已记录实际值 \(approval.actualMD5)"
    }

    private func configText(_ package: CatPawPackage) -> String {
        guard let config = package.configData else { return "无 index.config.js（可选）" }
        return "index.config.js · \(bytes(config.count))"
    }

    private func bytes(_ count: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(count), countStyle: .file)
    }
}
