import SwiftUI

/// Apple TV cloud sync screen, styled with the same dark frosted-glass panels as the rest of tvOS TurboHub.
struct TVCloudSyncView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    @State private var password = ""
    @State private var showScope = false

    private var model: CloudSyncModel { app.cloudSync }

    var body: some View {
        ZStack {
            PosterAmbientBackground(posterURL: app.tvMetadata.focusedPosterURL, style: .settings)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    HStack {
                        Button { dismiss() } label: {
                            Label("返回", systemImage: "chevron.left")
                        }
                        .buttonStyle(TVGlassButtonStyle())
                        Spacer()
                        Button {
                            Task { await model.refreshCloudSummary() }
                        } label: {
                            Label("刷新状态", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(TVGlassButtonStyle())
                        .disabled(!model.isLoggedIn)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("云同步")
                            .font(.system(size: 46, weight: .bold))
                            .foregroundStyle(Color.white)
                        Text("邮箱登录后备份来源、观看记录、自定义海报、网盘凭据与设置；换设备登录同一邮箱即可找回。")
                            .font(.system(size: 21))
                            .foregroundStyle(Color.thSecondary)
                    }

                    if model.isLoggedIn {
                        loggedInPanel
                        actionsPanel
                        optionsPanel
                        if !model.statusMessage.isEmpty { messagePanel }
                        logoutPanel
                    } else {
                        loginPanel
                        if !model.statusMessage.isEmpty { messagePanel }
                    }
                }
                .padding(.horizontal, 40)
                .padding(.vertical, 34)
                .padding(.bottom, 40)
            }
        }
        .preferredColorScheme(.dark)
        .task { await model.refreshCloudSummary() }
        .sheet(isPresented: $showScope) {
            TVCloudSyncScopeView(libraries: app.libraries, model: model)
                .environment(app)
        }
    }

    private var loginPanel: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("登录云同步")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(Color.white)
            Text("使用 Turbo 云同步邮箱和密码登录；同一个邮箱的原有备份不会被覆盖。")
                .font(.system(size: 18))
                .foregroundStyle(Color.thSecondary)
            VStack(alignment: .leading, spacing: 12) {
                Text("邮箱")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color.thSecondary)
                TextField("name@example.com", text: $email)
                    .textFieldStyle(.plain)
                    .font(.system(size: 24))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 20)
                    .frame(height: 64)
                    .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            VStack(alignment: .leading, spacing: 12) {
                Text("密码（至少 8 位）")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color.thSecondary)
                SecureField("密码", text: $password)
                    .textFieldStyle(.plain)
                    .font(.system(size: 24))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 20)
                    .frame(height: 64)
                    .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            HStack(spacing: 14) {
                Button {
                    Task { await model.login(email: email, password: password) }
                } label: {
                    Label(model.isWorking ? "正在登录…" : "登录", systemImage: "arrow.right.circle")
                }
                .buttonStyle(TVGlassButtonStyle(prominent: true))
                .disabled(model.isWorking)
                Button {
                    Task { await model.register(email: email, password: password) }
                } label: {
                    Label("注册并登录", systemImage: "person.badge.plus")
                }
                .buttonStyle(TVGlassButtonStyle())
                .disabled(model.isWorking)
            }
            Text("重装 App 后登录同一个邮箱即可找回备份。上传网盘登录凭据可以在登录后关闭。")
                .font(.system(size: 16))
                .foregroundStyle(Color.thTertiary)
        }
        .padding(26)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 28, tint: Color(hex: 0x241C33), tintOpacity: 0.68)
    }

    private var loggedInPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 42, weight: .semibold))
                    .foregroundStyle(Color.white)
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.email ?? "")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                    if let expiry = model.expiryText {
                        Text(expiry)
                            .font(.system(size: 18))
                            .foregroundStyle(Color.thSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer()
                InfoBadge(text: "已登录", color: .thGreen)
            }
            if model.isLoadingSummary {
                Text("正在查看云端备份…")
                    .font(.system(size: 18))
                    .foregroundStyle(Color.thSecondary)
            } else if !model.cloudSummaryText.isEmpty {
                Text(model.cloudSummaryText)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 26, tint: Color(hex: 0x2A2038), tintOpacity: 0.66)
    }

    private var actionsPanel: some View {
        HStack(spacing: 14) {
            Button {
                Task { await model.upload() }
            } label: {
                Label(model.isWorking ? "正在同步…" : "立即上传到云端", systemImage: "icloud.and.arrow.up")
            }
            .buttonStyle(TVGlassButtonStyle(prominent: true))
            .disabled(model.isWorking)
            Button {
                Task {
                    if await model.download() {
                        await app.reloadAfterCloudSync()
                    }
                }
            } label: {
                Label("从云端拉取", systemImage: "icloud.and.arrow.down")
            }
            .buttonStyle(TVGlassButtonStyle())
            .disabled(model.isWorking)
            Button {
                Task { await model.refreshCloudSummary() }
            } label: {
                Label("查看云端备份", systemImage: "arrow.clockwise.icloud")
            }
            .buttonStyle(TVGlassButtonStyle())
            .disabled(model.isWorking || model.isLoadingSummary)
        }
    }

    private var optionsPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 18) {
                Image(systemName: "key.horizontal.fill")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 36)
                VStack(alignment: .leading, spacing: 5) {
                    Text("上传网盘登录凭据")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(Color.white)
                    Text("开启时夸克、百度、UC 等 Cookie/Token 会随备份一起上传；关闭后只备份来源、观看记录、自定义海报与设置。")
                        .font(.system(size: 17))
                        .foregroundStyle(Color.thSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Toggle("", isOn: Binding(get: { model.includeCredentials }, set: { model.setIncludeCredentials($0) }))
                    .labelsHidden()
                    .tint(Color.thAccent)
            }
            .padding(22)

            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

            Button {
                showScope = true
            } label: {
                HStack(spacing: 18) {
                    Image(systemName: "checklist")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(width: 36)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("同步范围")
                            .font(.system(size: 24, weight: .bold))
                            .foregroundStyle(Color.white)
                        Text("默认同步全部来源；只勾选几个来源时，其他来源留在这台设备上。")
                            .font(.system(size: 17))
                            .foregroundStyle(Color.thSecondary)
                    }
                    Spacer()
                    Text(model.scopeSummary)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.85))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color.thTertiary)
                }
                .padding(22)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .tvFocusLift(radius: 18, scale: 1.015)

            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

            HStack(alignment: .top, spacing: 18) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 36)
                VStack(alignment: .leading, spacing: 5) {
                    Text("实时同步")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(Color.white)
                    Text("开启后本机来源、观看记录、自定义海报或设置一有变化就自动上传到云端；启动时仍可手动从云端拉取。")
                        .font(.system(size: 17))
                        .foregroundStyle(Color.thSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Toggle("", isOn: Binding(get: { model.autoSyncEnabled }, set: { model.setAutoSync($0) }))
                    .labelsHidden()
                    .tint(Color.thAccent)
            }
            .padding(22)
        }
        .glassCard(radius: 26, tint: Color(hex: 0x211A2E), tintOpacity: 0.64)
    }

    private var messagePanel: some View {
        Text(model.statusMessage)
            .font(.system(size: 21, weight: .medium))
            .foregroundStyle(Color.white.opacity(0.92))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(22)
            .glassCard(radius: 22, tint: Color(hex: 0x2A2038), tintOpacity: 0.62)
    }

    private var logoutPanel: some View {
        Button {
            model.logout()
        } label: {
            Label("退出登录", systemImage: "rectangle.portrait.and.arrow.right")
        }
        .buttonStyle(TVGlassButtonStyle())
    }
}

struct TVCloudSyncScopeView: View {
    let libraries: [MediaLibrary]
    let model: CloudSyncModel
    @Environment(\.dismiss) private var dismiss

    private var limited: Bool { CloudSyncScope.isLimited }
    private var selected: Set<UUID> { CloudSyncScope.selectedIDs }

    var body: some View {
        ZStack {
            PosterAmbientBackground(posterURL: nil, style: .settings)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("同步范围")
                                .font(.system(size: 40, weight: .bold))
                                .foregroundStyle(Color.white)
                            Text("没勾选的来源留在这台设备上，从云端恢复时也不会被删掉。")
                                .font(.system(size: 18))
                                .foregroundStyle(Color.thSecondary)
                        }
                        Spacer()
                        Button("完成") { dismiss() }
                            .buttonStyle(TVGlassButtonStyle())
                    }
                    choiceRow(title: "全部来源", isOn: !limited) {
                        model.setScopeRaw("")
                        dismiss()
                    }
                    choiceRow(title: "只同步勾选的来源", isOn: limited) {
                        model.setScopeRaw(CloudSyncScope.raw(from: Set(libraries.map(\.id))))
                    }
                    if limited {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)], spacing: 14) {
                            ForEach(libraries) { library in
                                Button {
                                    toggle(library.id)
                                } label: {
                                    HStack(spacing: 12) {
                                        Text("\(library.emoji) \(library.displayName)")
                                            .font(.system(size: 22, weight: .semibold))
                                            .foregroundStyle(Color.white)
                                            .lineLimit(1)
                                        Spacer(minLength: 6)
                                        Image(systemName: selected.contains(library.id) ? "checkmark.circle.fill" : "circle")
                                            .font(.system(size: 24, weight: .semibold))
                                            .foregroundStyle(selected.contains(library.id) ? Color.white : Color.thTertiary)
                                    }
                                    .padding(18)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                    .background(Color(hex: 0x2A2038).opacity(0.55), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .tvFocusLift(radius: 18, scale: 1.03)
                            }
                        }
                    }
                    if libraries.isEmpty {
                        Text("还没有来源")
                            .font(.system(size: 20))
                            .foregroundStyle(Color.thSecondary)
                    }
                }
                .padding(.horizontal, 40)
                .padding(.vertical, 34)
            }
        }
        .preferredColorScheme(.dark)
    }

    private func choiceRow(title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Color.white)
                Spacer()
                if isOn {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(Color.white)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .background(Color(hex: 0x2A2038).opacity(0.55), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .tvFocusLift(radius: 18, scale: 1.02)
    }

    private func toggle(_ id: UUID) {
        var ids = selected
        if ids.contains(id) {
            guard ids.count > 1 else { return }
            ids.remove(id)
        } else {
            ids.insert(id)
        }
        model.setScopeRaw(CloudSyncScope.raw(from: ids))
    }
}
