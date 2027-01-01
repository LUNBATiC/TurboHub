import SwiftUI

/// Cloud backup page for TurboHub. Uses the same sync.shayin.cc.cd account service as Turbo/Muse, keeping
/// TurboHub's data in its own namespace so the existing account backup is preserved.
struct CloudSyncView: View {
    @Environment(AppModel.self) private var app
    @State private var email = ""
    @State private var password = ""
    @State private var showScope = false
    @FocusState private var focusedField: Field?

    private enum Field { case email, password }

    private var model: CloudSyncModel { app.cloudSync }

    var body: some View {
        ZStack {
            AmbientBackground(style: .settings).ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        BackCircleButton()
                        Spacer()
                    }
                    .padding(.top, 4)

                    ScreenTitle(title: "云同步", subtitle: "邮箱登录后把来源、观看记录、自定义海报、网盘凭据与设置备份到云端，换设备登录同一邮箱即可找回。")

                    if model.isLoggedIn {
                        loggedInCard
                        actionsCard
                        optionsCard
                        if !model.statusMessage.isEmpty {
                            statusCard
                        }
                        logoutCard
                    } else {
                        loginCard
                        if !model.statusMessage.isEmpty {
                            statusCard
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 40)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.dark)
        .task { await model.refreshCloudSummary() }
        .sheet(isPresented: $showScope) {
            CloudSyncScopeSheet(libraries: app.libraries, model: model)
        }
    }

    private var loginCard: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("登录云同步")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Color.thText)
            TextField("邮箱", text: $email)
                .focused($focusedField, equals: .email)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, 13)
                .frame(height: 46)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8))
            SecureField("密码（至少 8 位）", text: $password)
                .focused($focusedField, equals: .password)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, 13)
                .frame(height: 46)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8))
            HStack(spacing: 10) {
                PrimaryAmberButton(title: "登录", systemImage: "arrow.right.circle", isLoading: model.isWorking) {
                    focusedField = nil
                    Task { await model.login(email: email, password: password) }
                }
                Button {
                    focusedField = nil
                    Task { await model.register(email: email, password: password) }
                } label: {
                    Text("注册并登录")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Color.thText)
                        .padding(.horizontal, 16)
                        .frame(height: 54)
                        .glassPill(selected: false)
                }
                .buttonStyle(.plain)
                .disabled(model.isWorking)
            }
            Text("账号列表、自定义海报、观看记录和设置会备份到云端，重装 App 后登录同一个邮箱即可找回。上传网盘登录凭据可以关闭。")
                .font(.system(size: 12))
                .foregroundStyle(Color.thSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .glassCard(radius: 22)
    }

    private var loggedInCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(Color.thAccent)
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.email ?? "")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color.thText)
                        .lineLimit(1)
                    if let expiry = model.expiryText {
                        Text(expiry)
                            .font(.system(size: 12))
                            .foregroundStyle(Color.thSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer()
            }
            RowDivider().padding(.leading, 0)
            if model.isLoadingSummary {
                Text("正在查看云端备份…")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.thSecondary)
            } else if !model.cloudSummaryText.isEmpty {
                Text(model.cloudSummaryText)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.thText.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .glassCard(radius: 22)
    }

    private var actionsCard: some View {
        VStack(spacing: 0) {
            cloudRow(icon: "icloud.and.arrow.up", title: "立即上传到云端") {
                Task { await model.upload() }
            }
            RowDivider()
            cloudRow(icon: "icloud.and.arrow.down", title: "从云端拉取") {
                Task {
                    if await model.download() {
                        await app.reloadAfterCloudSync()
                    }
                }
            }
            RowDivider()
            cloudRow(icon: "arrow.clockwise.icloud", title: "查看云端备份") {
                Task { await model.refreshCloudSummary() }
            }
        }
        .glassCard(radius: 22)
        .opacity(model.isWorking ? 0.6 : 1)
        .disabled(model.isWorking)
    }

    private var optionsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Toggle(isOn: Binding(get: { model.includeCredentials }, set: { model.setIncludeCredentials($0) })) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("上传网盘登录凭据")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.thText)
                    Text("开启时夸克、百度、UC 等 Cookie/Token 会随备份一起上传；关闭后只备份来源、观看记录、自定义海报与设置。")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.thSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(Color.thAccent)
            .padding(16)

            RowDivider()
            Button {
                showScope = true
            } label: {
                HStack(spacing: 13) {
                    Image(systemName: "checklist")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color.thAccent)
                        .frame(width: 26)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("同步范围")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color.thText)
                        Text("默认同步全部来源；只勾选几个来源时，其他来源只留在这台设备上。")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.thSecondary)
                    }
                    Spacer()
                    Text(model.scopeSummary)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.thSecondary)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.thTertiary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            RowDivider()
            Toggle(isOn: Binding(get: { model.autoSyncEnabled }, set: { model.setAutoSync($0) })) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("实时同步")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.thText)
                    Text("开启后本机来源、观看记录、海报或设置一有变化就自动上传到云端；启动时仍可手动从云端拉取。")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.thSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(Color.thAccent)
            .padding(16)
        }
        .glassCard(radius: 22)
    }

    private var statusCard: some View {
        Text(model.statusMessage)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Color.thText.opacity(0.9))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .glassCard(radius: 18)
    }

    private var logoutCard: some View {
        Button {
            model.logout()
        } label: {
            Text("退出登录")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.thRed)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .glassCard(radius: 16)
        }
        .buttonStyle(.plain)
    }

    private func cloudRow(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 13) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color.thAccent)
                    .frame(width: 26)
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.thText)
                Spacer()
                if model.isWorking {
                    ProgressView().tint(Color.thAccent).scaleEffect(0.8)
                } else {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.thTertiary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 15)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct CloudSyncScopeSheet: View {
    let libraries: [MediaLibrary]
    let model: CloudSyncModel
    @Environment(\.dismiss) private var dismiss

    private var limited: Bool { CloudSyncScope.isLimited }
    private var selected: Set<UUID> { CloudSyncScope.selectedIDs }

    var body: some View {
        ZStack {
            AmbientBackground(style: .settings).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("同步范围")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(Color.thText)
                    Spacer()
                    Button("完成") { dismiss() }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.thAccent)
                }
                Text("选好后云端只保存这些来源。没勾选的来源留在这台设备上，从云端恢复时也不会被删掉。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.thSecondary)
                choiceRow(title: "全部来源", isOn: !limited) {
                    model.setScopeRaw("")
                }
                choiceRow(title: "只同步勾选的来源", isOn: limited) {
                    model.setScopeRaw(CloudSyncScope.raw(from: Set(libraries.map(\.id))))
                }
                if limited {
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 8) {
                            ForEach(libraries) { library in
                                Button {
                                    toggle(library.id)
                                } label: {
                                    HStack {
                                        Text("\(library.emoji) \(library.displayName)")
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundStyle(Color.thText)
                                        Spacer()
                                        if selected.contains(library.id) {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundStyle(Color.thGreen)
                                        }
                                    }
                                    .padding(14)
                                    .glassCard(radius: 16)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(18)
        }
        .preferredColorScheme(.dark)
    }

    private func choiceRow(title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.thText)
                Spacer()
                if isOn {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Color.thAccent)
                }
            }
            .padding(14)
            .glassCard(radius: 16)
        }
        .buttonStyle(.plain)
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
