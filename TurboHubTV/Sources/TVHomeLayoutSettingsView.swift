import SwiftUI

struct TVHomeLayoutSettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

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
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("首页布局")
                            .font(.system(size: 44, weight: .bold))
                            .foregroundStyle(Color.thText)
                        Text("调整 Apple TV 与 iPhone 首页横向分区的显示顺序，或用开关隐藏不需要的分区；修改会立即同步到首页。")
                            .font(.system(size: 20))
                            .foregroundStyle(Color.thSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    HStack(spacing: 14) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 26, weight: .semibold))
                            .foregroundStyle(Color.thAccent)
                        Text("当前显示 \(app.visibleHomeSectionCount) / \(app.homeLayout.count) 个分区")
                            .font(.system(size: 24, weight: .bold))
                            .foregroundStyle(Color.thText)
                        Spacer()
                    }
                    .padding(22)
                    .tvGlassCard(radius: 24, tint: Color(hex: 0x261C14), tintOpacity: 0.62)

                    VStack(spacing: 16) {
                        ForEach(Array(app.homeLayout.enumerated()), id: \.element.id) { index, preference in
                            layoutRow(preference, index: index)
                        }
                    }

                    HStack(spacing: 16) {
                        Button {
                            app.resetHomeLayout()
                            app.showBanner("已恢复默认首页布局", kind: .info)
                        } label: {
                            Label("恢复默认", systemImage: "arrow.counterclockwise")
                        }
                        .buttonStyle(TVGlassButtonStyle(prominent: true)).focusEffectDisabled()
                        Spacer()
                    }

                    Text("使用左右方向键选择上移、下移、显示开关或恢复默认。隐藏的分区不再显示在首页，但仍可通过分类、搜索与海报墙浏览；布局设置保存在本机并随云同步备份。")
                        .font(.system(size: 17))
                        .foregroundStyle(Color.thTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 40)
                .padding(.vertical, 34)
            }
        }
        .preferredColorScheme(.dark)
    }

    private func layoutRow(_ preference: HomeSectionPreference, index: Int) -> some View {
        HStack(spacing: 18) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.45))
                .frame(width: 36)

            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.white.opacity(0.07))
                Image(systemName: preference.section.iconName)
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(preference.visible ? Color.thAccent : Color.thTertiary)
            }
            .frame(width: 62, height: 62)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 10) {
                    Text(preference.section.title)
                        .font(.system(size: 25, weight: .bold))
                        .foregroundStyle(preference.visible ? Color.thText : Color.thSecondary)
                    InfoBadge(text: "第 \(index + 1) 位", color: preference.visible ? .thAccent : .thSecondary)
                }
                Text(preference.section.subtitle)
                    .font(.system(size: 17))
                    .foregroundStyle(Color.thSecondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 12)

            HStack(spacing: 10) {
                moveButton(systemName: "arrow.up", enabled: index > 0) {
                    app.moveHomeSection(from: index, to: index - 1)
                }
                moveButton(systemName: "arrow.down", enabled: index < app.homeLayout.count - 1) {
                    app.moveHomeSection(from: index, to: index + 1)
                }
            }

            Toggle("", isOn: Binding(
                get: { preference.visible },
                set: { app.setHomeSectionVisible(preference.section, visible: $0) }
            ))
            .labelsHidden()
            .tint(Color.thAccent)
            .accessibilityLabel("\(preference.section.title)显示开关")
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
        .tvGlassCard(radius: 24, tint: Color(hex: 0x1A1722), tintOpacity: 0.66)
        .opacity(preference.visible ? 1 : 0.78)
    }

    private func moveButton(systemName: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(enabled ? Color.white : Color.white.opacity(0.25))
                .frame(width: 62, height: 56)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8)
                )
        }
        .buttonStyle(TVCardButtonStyle(radius: 16, scale: 1.05)).focusEffectDisabled()
        .disabled(!enabled)
    }
}
