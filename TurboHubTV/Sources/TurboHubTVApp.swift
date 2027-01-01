import SwiftUI
import UIKit

enum TVAppInfo {
    static var shortVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.0.0"
    }

    static var buildNumber: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "1"
    }

    static var versionText: String {
        "v\(shortVersion)（构建 \(buildNumber)）"
    }
}

@main
struct TurboHubTVApp: App {
    @State private var app = AppModel()
    @State private var companion = TVCompanionServer()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            TVRootView()
                .environment(app)
                .environment(companion)
                .preferredColorScheme(.dark)
                .tint(Color.thAccent)
                .onOpenURL { url in
                    _ = app.handleCallback(url: url)
                }
                .onAppear {
                    UIApplication.shared.isIdleTimerDisabled = true
                }
                .onChange(of: scenePhase) { _, phase in
                    UIApplication.shared.isIdleTimerDisabled = (phase == .active)
                    if phase != .active {
                        app.syncSharedCredentialsFromActiveProfile()
                    }
                }
        }
    }
}

struct TVRootView: View {
    @Environment(AppModel.self) private var app
    @Environment(TVCompanionServer.self) private var companion

    var body: some View {
        @Bindable var app = app
        ZStack(alignment: .top) {
            Group {
                if app.hasLibraries {
                    NavigationStack(path: $app.path) {
                        TVHomeView()
                            .navigationDestination(for: AppRoute.self) { route in
                                TVRouteDestination(route: route)
                            }
                    }
                    .tint(Color.thAccent)
                } else {
                    TVWelcomeView()
                }
            }

            if let banner = app.banner {
                TVBannerOverlay(banner: banner)
                    .padding(.horizontal, 48)
                    .padding(.top, 26)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(50)
            }

            if let session = companion.qrLogin {
                TVCloudQRLoginOverlay(session: session)
                    .zIndex(80)
            }
        }
        .animation(.spring(response: 0.36, dampingFraction: 0.86), value: app.banner)
        .task {
            await companion.start(app: app)
            await app.bootstrap()
        }
    }
}

struct TVRouteDestination: View {
    let route: AppRoute

    var body: some View {
        switch route {
        case .detail(let mediaRoute):
            TVDetailView(route: mediaRoute)
        case .settings:
            TVSettingsView()
        case .libraries:
            TVSourcesView()
        case .search:
            TVSearchView()
        case .posterWall:
            TVPosterWallView()
        case .cloudAccounts:
            TVCloudAccountsView()
        case .cloudSync:
            TVCloudSyncView()
        case .metadata:
            TVMetadataSettingsView()
        case .homeLayout:
            TVHomeLayoutSettingsView()
        case .collections:
            TVCollectionsView()
        case .collectionDetail(let id):
            TVCollectionDetailView(collectionID: id)
        case .externalPlayers:
            TVExternalPlayersView()
        case .diagnostics:
            TVDiagnosticsView()
        case .about:
            TVAboutView()
        case .history:
            TVHistoryView()
        case .webCenter:
            TVPhoneCenterView()
        }
    }
}

struct TVBannerOverlay: View {
    let banner: BannerMessage

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: iconName)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(color)
            Text(banner.text)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Color.thText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .background(Color(hex: 0x1E1822).opacity(0.86), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(color.opacity(0.45), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.45), radius: 24, x: 0, y: 12)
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

struct TVSpinnerRow: View {
    let text: String

    var body: some View {
        HStack(spacing: 14) {
            ProgressView()
                .tint(Color.thAccent)
                .scaleEffect(1.3)
            Text(text)
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(Color.thText)
        }
        .padding(.horizontal, 30)
        .padding(.vertical, 24)
        .glassCard(radius: 24)
    }
}

struct TVFailureCard: View {
    let failure: SourceFailure
    var retry: (() -> Void)? = nil
    var secondaryTitle: String? = nil
    var secondaryAction: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(Color.thAccent)
                Text(failure.title)
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(Color.thText)
            }
            Text(failure.message)
                .font(.system(size: 21))
                .foregroundStyle(Color.thSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let detail = failure.detail, !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 16, design: .monospaced))
                    .foregroundStyle(Color.thTertiary)
                    .lineLimit(6)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 14) {
                if let retry {
                    Button("重试", action: retry)
                        .buttonStyle(TVGlassButtonStyle(prominent: true))
                }
                if let secondaryTitle, let secondaryAction {
                    Button(secondaryTitle, action: secondaryAction)
                        .buttonStyle(TVGlassButtonStyle())
                }
            }
        }
        .padding(26)
        .frame(maxWidth: 980, alignment: .leading)
        .glassCard(radius: 26)
    }
}
