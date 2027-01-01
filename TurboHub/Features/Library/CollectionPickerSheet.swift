import SwiftUI

struct CollectionPickerTarget: Identifiable {
    let id = UUID()
    let libraryID: UUID
    let libraryName: String
    let siteKey: String
    let siteName: String
    let item: MediaItem
    let posterURL: String?
    let posterOrigin: String?

    init(
        libraryID: UUID,
        libraryName: String,
        siteKey: String,
        siteName: String,
        item: MediaItem,
        posterURL: String? = nil,
        posterOrigin: String? = nil
    ) {
        self.libraryID = libraryID
        self.libraryName = libraryName
        self.siteKey = siteKey
        self.siteName = siteName
        self.item = item
        self.posterURL = posterURL
        self.posterOrigin = posterOrigin
    }
}

struct CollectionPickerSheet: View {
    let target: CollectionPickerTarget

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            AmbientBackground(style: .plain)
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 14) {
                Capsule()
                    .fill(Color.white.opacity(0.22))
                    .frame(width: 38, height: 5)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)

                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("加入片单")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(Color.thText)
                        Text(target.item.title)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color.thSecondary)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 6)
                    Button {
                        dismiss()
                    } label: {
                        Text("完成")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Color.thAccent)
                            .padding(.horizontal, 13)
                            .frame(height: 34)
                            .glassPill(selected: true)
                    }
                    .buttonStyle(.plain)
                }

                if app.collections.isEmpty {
                    emptyState
                } else {
                    ScrollView(showsIndicators: false) {
                        LazyVStack(spacing: 9) {
                            ForEach(app.collections) { collection in
                                collectionRow(collection)
                            }
                        }
                        .padding(.bottom, 24)
                    }
                    Text("点选片单即可加入；再次点选会把这部影片从该片单移出。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.thTertiary)
                        .padding(.horizontal, 2)
                }
            }
            .padding(.horizontal, 18)
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle().fill(Color.thAccent.opacity(0.14))
                Image(systemName: "rectangle.stack.badge.plus")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Color.thAccent)
            }
            .frame(width: 60, height: 60)
            Text("还没有片单")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Color.thText)
            Text("先新建一个片单，再把这部影片和以后喜欢的影片整理到一起。")
                .font(.system(size: 13))
                .foregroundStyle(Color.thSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14)
            Button {
                dismiss()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    app.path.append(.collections)
                }
            } label: {
                Text("去新建片单")
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(Color(hex: 0x1D1408))
                    .padding(.horizontal, 18)
                    .frame(height: 42)
                    .background(Color.thAccent, in: Capsule(style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .glassCard(radius: 22)
    }

    private func collectionRow(_ collection: MediaCollection) -> some View {
        let contains = app.isInCollection(
            collectionID: collection.id,
            libraryID: target.libraryID,
            siteKey: target.siteKey,
            itemID: target.item.id
        )
        return Button {
            let entry = app.makeCollectionItem(
                item: target.item,
                libraryID: target.libraryID,
                libraryName: target.libraryName,
                siteKey: target.siteKey,
                siteName: target.siteName,
                posterURL: target.posterURL,
                posterOrigin: target.posterOrigin
            )
            let added = app.toggleCollectionItem(collectionID: collection.id, entry: entry)
            app.showBanner(added ? "已加入「\(collection.name)」" : "已从「\(collection.name)」移出", kind: .info)
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(Color.white.opacity(0.07))
                    Text(collection.icon)
                        .font(.system(size: 23))
                }
                .frame(width: 46, height: 46)
                VStack(alignment: .leading, spacing: 3) {
                    Text(collection.name)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.thText)
                        .lineLimit(1)
                    Text("\(collection.items.count) 部影片" + (collection.summary.map { " · \($0)" } ?? ""))
                        .font(.system(size: 12))
                        .foregroundStyle(Color.thSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: contains ? "checkmark.circle.fill" : "plus.circle")
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(contains ? Color.thAccent : Color.thSecondary)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
            .glassCard(radius: 18, tint: Color(hex: 0x1A1824), tintOpacity: 0.68)
        }
        .buttonStyle(.plain)
    }
}
