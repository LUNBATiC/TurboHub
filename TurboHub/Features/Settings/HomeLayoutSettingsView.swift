import SwiftUI
import UniformTypeIdentifiers

struct HomeLayoutSettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var dragging: HomeSectionPreference?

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

                    ScreenTitle(
                        title: "首页布局",
                        subtitle: "调整首页横向分区的显示顺序，或关闭开关隐藏不需要的分区；修改会立即同步到首页。"
                    )

                    summaryCard

                    VStack(spacing: 10) {
                        ForEach(app.homeLayout) { preference in
                            layoutRow(preference)
                                .onDrop(of: [UTType.text], delegate: HomeLayoutDropDelegate(
                                    item: preference,
                                    items: layoutBinding,
                                    dragging: $dragging
                                ))
                        }
                    }

                    GlassActionButton(title: "恢复默认", systemImage: "arrow.counterclockwise") {
                        dragging = nil
                        app.resetHomeLayout()
                        app.showBanner("已恢复默认首页布局", kind: .info)
                    }

                    Text("拖动左侧手柄可调整分区顺序，关闭开关后首页不再显示该分区，但仍可通过分类、搜索与海报墙浏览。设置保存在本机，并随云同步一起备份。")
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
        .onDisappear { dragging = nil }
    }

    private var layoutBinding: Binding<[HomeSectionPreference]> {
        Binding(
            get: { app.homeLayout },
            set: { app.setHomeLayout($0) }
        )
    }

    private var summaryCard: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(Color.thAccent.opacity(0.16))
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color.thAccent)
            }
            .frame(width: 42, height: 42)
            VStack(alignment: .leading, spacing: 3) {
                Text("当前显示 \(app.visibleHomeSectionCount) / \(app.homeLayout.count) 个分区")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color.thText)
                Text("已隐藏的分区不会占用首页空间，随时可以重新打开。")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.thSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .glassCard(radius: 20, tint: Color(hex: 0x261C14), tintOpacity: 0.64)
    }

    private func layoutRow(_ preference: HomeSectionPreference) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.48))
                .frame(width: 30, height: 46)
                .contentShape(Rectangle())
                .onDrag {
                    dragging = preference
                    return NSItemProvider(object: preference.id as NSString)
                }
                .accessibilityLabel("拖动调整顺序")

            ZStack {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(Color.white.opacity(0.07))
                Image(systemName: preference.section.iconName)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(preference.visible ? Color.thAccent : Color.thTertiary)
            }
            .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 3) {
                Text(preference.section.title)
                    .font(.system(size: 16.5, weight: .bold))
                    .foregroundStyle(preference.visible ? Color.thText : Color.thSecondary)
                Text(preference.section.subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.thSecondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)

            Toggle("", isOn: Binding(
                get: { preference.visible },
                set: { app.setHomeSectionVisible(preference.section, visible: $0) }
            ))
            .labelsHidden()
            .tint(Color.thAccent)
            .accessibilityLabel("\(preference.section.title)显示开关")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .glassCard(radius: 20, tint: Color(hex: 0x1A1722), tintOpacity: 0.68)
        .opacity(dragging?.id == preference.id ? 0.55 : 1)
        .animation(.easeInOut(duration: 0.16), value: dragging?.id)
    }
}

private struct HomeLayoutDropDelegate: DropDelegate {
    let item: HomeSectionPreference
    let items: Binding<[HomeSectionPreference]>
    @Binding var dragging: HomeSectionPreference?

    func dropEntered(info: DropInfo) {
        guard let dragging, dragging.id != item.id else { return }
        var current = items.wrappedValue
        guard let from = current.firstIndex(where: { $0.id == dragging.id }),
              let to = current.firstIndex(where: { $0.id == item.id }) else { return }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.84)) {
            current.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
            items.wrappedValue = current
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        return true
    }
}
