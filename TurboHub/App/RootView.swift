import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        ZStack(alignment: .top) {
            Group {
                if app.hasLibraries {
                    NavigationStack(path: $app.path) {
                        HomeBrowseView()
                            .navigationDestination(for: AppRoute.self) { route in
                                RouteDestination(route: route)
                            }
                    }
                    .tint(Color.thAccent)
                } else {
                    ConnectLibraryView(context: .onboarding)
                }
            }

            if let banner = app.banner {
                BannerOverlay(banner: banner)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(50)
            }
        }
        .animation(.spring(response: 0.36, dampingFraction: 0.86), value: app.banner)
        .task { await app.bootstrap() }
    }
}

struct RouteDestination: View {
    let route: AppRoute
    @Environment(AppModel.self) private var app

    var body: some View {
        switch route {
        case .search:
            SearchView()
        case .settings:
            SettingsView()
        case .libraries:
            LibrariesView()
        case .externalPlayers:
            ExternalPlayersView()
        case .diagnostics:
            DiagnosticsView()
        case .about:
            AboutView()
        case .history:
            HistoryView()
        case .cloudAccounts:
            CloudAccountsView()
        case .cloudSync:
            CloudSyncView()
        case .metadata:
            MetadataSettingsView()
        case .homeLayout:
            HomeLayoutSettingsView()
        case .collections:
            CollectionsView()
        case .collectionDetail(let id):
            CollectionDetailView(collectionID: id)
        case .posterWall:
            PosterWallView()
        case .detail(let mediaRoute):
            DetailView(route: mediaRoute)
        case .webCenter(let url):
            SourceCenterWebView(url: url)
        }
    }
}

private struct MissingSessionView: View {
    let message: String
    @Environment(AppModel.self) private var app

    var body: some View {
        ZStack {
            AmbientBackground(style: .plain).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    BackCircleButton()
                    Spacer()
                }
                ErrorNoticeCard(
                    title: "媒体库尚未连接",
                    message: message,
                    primaryTitle: "打开媒体库",
                    primaryAction: { app.path.append(.libraries) },
                    secondaryTitle: "返回",
                    secondaryAction: { app.path.removeAll() }
                )
                Spacer()
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
        }
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.dark)
    }
}

private struct BannerOverlay: View {
    let banner: BannerMessage

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: iconName)
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundStyle(color)
                .padding(.top, 1)
            Text(banner.text)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(Color.thText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .background(Color(hex: 0x1E1822).opacity(0.84), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(color.opacity(0.45), lineWidth: 0.9)
        )
        .shadow(color: .black.opacity(0.38), radius: 18, x: 0, y: 8)
    }

    private var iconName: String {
        switch banner.kind {
        case .info: return "info.circle.fill"
        case .success: return "checkmark.circle.fill"
        case .error: return "exclamationmark.triangle.fill"
        }
    }

    private var color: Color {
        switch banner.kind {
        case .info: return .thBlue
        case .success: return .thGreen
        case .error: return .thRed
        }
    }
}
