import Foundation
import UIKit
import SwiftUI

enum ExternalPlayerID: String, CaseIterable, Identifiable, Codable {
    case infuse
    case senplayer
    case rex

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .infuse: return "Infuse"
        case .senplayer: return "SenPlayer"
        case .rex: return "Rex"
        }
    }

    var iconName: String {
        switch self {
        case .infuse: return "play.tv.fill"
        case .senplayer: return "play.square.stack.fill"
        case .rex: return "sparkles.tv.fill"
        }
    }

    /// Scheme used only for canOpenURL installation checks.
    var probeScheme: String {
        switch self {
        case .infuse: return "infuse"
        case .senplayer: return "senplayer"
        case .rex: return "rex"
        }
    }

    /// Whether the public interface returns a playback position that can honestly be saved.
    var supportsProgressCallback: Bool {
        switch self {
        case .infuse: return true
        case .senplayer, .rex: return false
        }
    }

    var supportsAnyCallback: Bool {
        switch self {
        case .infuse: return true
        case .senplayer, .rex: return false
        }
    }

    var badgeText: String {
        switch self {
        case .infuse, .senplayer: return "可交接"
        case .rex: return "桥接模块"
        }
    }

    var badgeTint: Color {
        switch self {
        case .infuse, .senplayer: return .thGreen
        case .rex: return .thAccent
        }
    }

    var interfaceSummary: String {
        switch self {
        case .infuse:
            return "支持 MKV / MP4 / ISO；退出播放时回传进度，可自动续播"
        case .senplayer:
            return "支持 MKV / MP4 / ISO；附带回调参数，返回进度时自动记录"
        case .rex:
            return "经 TurboHub 桥接模块接收任务；在 Rex 内打开「最近发送」播放"
        }
    }

    var engineSummary: String {
        switch self {
        case .infuse:
            return "Firecore 自研播放引擎：原生支持 MKV、MP4、MOV、ISO 蓝光原盘、HDR / Dolby Vision 与常见音轨；通过 URL Scheme 读取 HTTP 地址时不会附带第三方 App 的自定义请求头。"
        case .senplayer:
            return "以苹果原生播放与渲染链路为核心，并扩展 MKV、ISO 蓝光原盘等容器支持，支持 4K / 8K、HDR / Dolby Vision 与全景声；公开的 URL Scheme 只接收一个媒体地址。"
        case .rex:
            return "Rex 自带播放内核，并对外开放 JavaScript 模块系统（0.1.0 起支持 rex:// 与 rexnow:// 回调）。TurboHub 不注入任何代码到播放链路，只把影片、剧集编号与已解析的播放地址交给桥接模块，由 Rex 自己的播放器读取。"
        }
    }

    var docsNote: String {
        switch self {
        case .infuse:
            return "依据 Firecore 官方《API for Third-Party Apps & Services》（Infuse 8.4.7+）。"
        case .senplayer:
            return "未查到 SenPlayer 官方进度回调文档；TurboHub 已附带标准 x-callback-url 参数，若播放器返回 position 就自动记录，否则只记录打开过的条目。"
        case .rex:
            return "依据 Rex 官方模块开发指南的 0.1.0 章节（module-callback 与模块存储），以及社区模块目录使用的 rex://widget?url= 导入方式。Rex 没有公开的播放 URL Scheme，也没有进度回调文档，因此 TurboHub 只记录“已发送”，不写任何进度。"
        }
    }
}

struct PlayerCallbackURLs {
    var success: URL
    var error: URL
    var cancel: URL
}

struct PlayerLaunchItem {
    var mediaURL: String
    var filename: String?
    var startPosition: Double?
    var subtitleURL: String?
}

struct PlayerLaunchRequest {
    var items: [PlayerLaunchItem]
    var requestID: UUID
    var callbackBase: PlayerCallbackURLs
}

@MainActor
enum ExternalPlayerAdapter {

    static func isInstalled(_ player: ExternalPlayerID) -> Bool {
        // Rex registers `rex://` as its main scheme and `rexnow://` as the collision-safe alias; either one means
        // the app is on this device.
        let schemes = player == .rex ? ["rex", "rexnow"] : [player.probeScheme]
        for scheme in schemes {
            if let url = URL(string: "\(scheme)://"), UIApplication.shared.canOpenURL(url) {
                return true
            }
        }
        return false
    }

    static func callbackURLs(requestID: UUID, player: ExternalPlayerID) -> PlayerCallbackURLs {
        // Keep identifying data in the path (not a query string): Infuse percent-encodes a callback URL's own query
        // when it is passed as x-error/x-success and then appends its parameters, which makes query-based ids
        // unreadable in the returned URL. Path segments survive that round trip.
        func make(_ action: String) -> URL {
            var components = URLComponents()
            components.scheme = "turbohub"
            components.host = "playback"
            components.path = "/\(action)/\(requestID.uuidString)/\(player.rawValue)"
            return components.url ?? URL(string: "turbohub://playback/\(action)/\(requestID.uuidString)/\(player.rawValue)")!
        }
        return PlayerCallbackURLs(success: make("success"), error: make("error"), cancel: make("cancel"))
    }

    static func buildURL(for player: ExternalPlayerID, request: PlayerLaunchRequest) -> URL? {
        guard let first = request.items.first else { return nil }
        var components = URLComponents()
        var items: [URLQueryItem] = []

        switch player {
        case .infuse:
            components.scheme = "infuse"
            components.host = "x-callback-url"
            components.path = "/play"
            // Infuse plays repeated url/filename pairs sequentially as a temporary playlist; this is what lets the
            // next episode start without returning to TurboHub.
            for (index, item) in request.items.enumerated() {
                items.append(URLQueryItem(name: "url", value: item.mediaURL))
                if index == 0, let position = item.startPosition, position >= 1 {
                    items.append(URLQueryItem(name: "position", value: String(Int(position))))
                }
                if let filename = item.filename, !filename.isEmpty {
                    items.append(URLQueryItem(name: "filename", value: filename))
                }
                if let subtitleURL = item.subtitleURL, !subtitleURL.isEmpty {
                    items.append(URLQueryItem(name: "sub", value: subtitleURL))
                }
            }
            items.append(URLQueryItem(name: "x-success", value: request.callbackBase.success.absoluteString))
            items.append(URLQueryItem(name: "x-error", value: request.callbackBase.error.absoluteString))

        case .senplayer:
            components.scheme = "senplayer"
            components.host = "x-callback-url"
            components.path = "/play"
            items.append(URLQueryItem(name: "url", value: first.mediaURL))
            // SenPlayer's public docs only document url, but the scheme is x-callback-url based. Attach the standard
            // callback parameters; if a SenPlayer version honours them we record its position, otherwise they are ignored.
            items.append(URLQueryItem(name: "x-success", value: request.callbackBase.success.absoluteString))
            items.append(URLQueryItem(name: "x-error", value: request.callbackBase.error.absoluteString))
            items.append(URLQueryItem(name: "x-cancel", value: request.callbackBase.cancel.absoluteString))

        case .rex:
            // Rex has no public playback route; AppModel.launchRex builds the module callback URL instead.
            return nil

        }

        components.queryItems = items
        return components.url
    }

    static func open(_ url: URL) async -> Bool {
        await withCheckedContinuation { continuation in
            UIApplication.shared.open(url, options: [:]) { success in
                continuation.resume(returning: success)
            }
        }
    }
}

// MARK: - Callback parsing

struct PlayerCallbackEvent: Equatable {
    enum Kind: Equatable {
        case success
        case error
        case cancel
    }

    let kind: Kind
    let requestID: UUID?
    let player: ExternalPlayerID?
    let position: Double?
    let duration: Double?
    let finished: Bool?
    let errorMessage: String?
    let lastPlayedURL: String?
}

enum PlayerCallbackParser {
    static func parse(_ url: URL) -> PlayerCallbackEvent? {
        guard url.scheme?.lowercased() == "turbohub",
              url.host?.lowercased() == "playback",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }
        let segments = components.path.split(separator: "/").map(String.init)
        guard let action = segments.first?.lowercased() else { return nil }
        let kind: PlayerCallbackEvent.Kind
        switch action {
        case "success": kind = .success
        case "error": kind = .error
        case "cancel": kind = .cancel
        default: return nil
        }

        var params: [String: String] = [:]
        let rawQuery = components.percentEncodedQuery ?? ""
        parsePairs(rawQuery, into: &params)

        // Legacy callbacks keep rid/player in a query string; Infuse wraps a callback URL's own query as a single
        // percent-encoded component and then appends its parameters (`rid%3D…%26player%3Dinfuse&errorCode=1…`).
        // Decoding the entire query once as a fallback recovers those identifiers.
        if let decoded = rawQuery.removingPercentEncoding, decoded != rawQuery {
            var legacy: [String: String] = [:]
            parsePairs(decoded, into: &legacy)
            for (key, value) in legacy where params[key] == nil {
                params[key] = value
            }
        }

        var requestID: UUID?
        var player: ExternalPlayerID?
        // New callbacks: turbohub://playback/<action>/<request-id>/<player-id>
        if segments.count >= 2 { requestID = UUID(uuidString: segments[1]) }
        if segments.count >= 3 { player = ExternalPlayerID(rawValue: segments[2]) }
        if requestID == nil, let raw = params["rid"] {
            requestID = UUID(uuidString: raw.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        if player == nil, let rawPlayer = params["player"] {
            player = ExternalPlayerID(rawValue: rawPlayer.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        let position = params["position"].flatMap { Double($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        let duration = params["duration"].flatMap { Double($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        let finished: Bool?
        switch params["status"]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "finished": finished = true
        case "stopped": finished = false
        default: finished = nil
        }
        let message = params["errormessage"] ?? params["message"] ?? params["error"]
        let lastPlayed = params["lastplayedurl"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        return PlayerCallbackEvent(
            kind: kind,
            requestID: requestID,
            player: player,
            position: position,
            duration: duration,
            finished: finished,
            errorMessage: message?.trimmingCharacters(in: .whitespacesAndNewlines),
            lastPlayedURL: (lastPlayed?.isEmpty == false) ? lastPlayed : nil
        )
    }

    private static func parsePairs(_ query: String, into params: inout [String: String]) {
        for part in query.split(separator: "&", omittingEmptySubsequences: true) {
            guard let separator = part.firstIndex(of: "=") else { continue }
            let rawKey = String(part[..<separator])
            let rawValue = String(part[part.index(after: separator)...])
            let key = (rawKey.removingPercentEncoding ?? rawKey)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            let value = rawValue.removingPercentEncoding ?? rawValue
            guard !key.isEmpty else { continue }
            if params[key] == nil {
                params[key] = value
            }
        }
    }
}

// MARK: - Share sheet

#if !os(tvOS)
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) { }
}
#endif
