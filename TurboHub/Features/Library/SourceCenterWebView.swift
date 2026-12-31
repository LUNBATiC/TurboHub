import SwiftUI
import WebKit

/// Shows the CatPaw source's own /website configuration center while the embedded Node runtime is running.
struct SourceCenterWebView: View {
    let url: URL

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var reloadToken = 0

    var body: some View {
        ZStack {
            AmbientBackground(style: .plain)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    GlassCircleButton(systemName: "chevron.left", size: 42) { dismiss() }
                        .accessibilityLabel("返回")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("源设置中心")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(Color.thText)
                        Text(url.host ?? "source")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color.thSecondary)
                    }
                    Spacer()
                    GlassCircleButton(systemName: "arrow.clockwise", size: 42) {
                        loadError = nil
                        isLoading = true
                        reloadToken += 1
                    }
                    .accessibilityLabel("刷新源设置中心")
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 12)

                ZStack {
                    SourceWebView(url: url, reloadToken: reloadToken, isLoading: $isLoading, errorMessage: $loadError)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.8)
                        )
                        .padding(.horizontal, 12)
                        .padding(.bottom, 10)

                    if isLoading {
                        VStack(spacing: 11) {
                            ProgressView().tint(Color.thAccent).scaleEffect(1.05)
                            Text("正在打开源设置中心…")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(Color.thText.opacity(0.9))
                        }
                        .padding(20)
                        .glassCard(radius: 20)
                    }
                    if let loadError {
                        VStack(spacing: 12) {
                            Image(systemName: "wifi.exclamationmark")
                                .font(.system(size: 28, weight: .medium))
                                .foregroundStyle(Color.thAccent)
                            Text("页面没有加载完成")
                                .font(.thHeadline(17))
                                .foregroundStyle(Color.thText)
                            Text(loadError)
                                .font(.system(size: 13))
                                .foregroundStyle(Color.thSecondary)
                                .multilineTextAlignment(.center)
                            Button {
                                self.loadError = nil
                                isLoading = true
                                reloadToken += 1
                            } label: {
                                Text("重新加载")
                                    .font(.system(size: 14.5, weight: .semibold))
                                    .foregroundStyle(Color(hex: 0x1D1408))
                                    .padding(.horizontal, 18)
                                    .frame(height: 40)
                                    .background(Color.thAccent, in: Capsule(style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(22)
                        .frame(maxWidth: 300)
                        .glassCard(radius: 22)
                    }
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.dark)
        .onDisappear {
            app.syncSharedCredentialsFromActiveProfile()
        }
    }
}

private struct SourceWebView: UIViewRepresentable {
    let url: URL
    let reloadToken: Int
    @Binding var isLoading: Bool
    @Binding var errorMessage: String?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.allowsBackForwardNavigationGestures = true
        context.coordinator.lastReloadToken = reloadToken
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.lastReloadToken != reloadToken {
            context.coordinator.lastReloadToken = reloadToken
            webView.load(URLRequest(url: url))
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var parent: SourceWebView
        var lastReloadToken: Int = -1

        init(_ parent: SourceWebView) {
            self.parent = parent
        }

        /// Keep popup/target=_blank links inside the same configuration web view.
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = navigationAction.request.url {
                webView.load(URLRequest(url: url))
            }
            return nil
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            parent.isLoading = true
            parent.errorMessage = nil
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            parent.isLoading = false
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            fail(error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            fail(error)
        }

        private func fail(_ error: Error) {
            let urlError = error as? URLError
            if urlError?.code == .cancelled || (error as NSError).code == NSURLErrorCancelled { return }
            parent.isLoading = false
            parent.errorMessage = error.localizedDescription
        }
    }
}
