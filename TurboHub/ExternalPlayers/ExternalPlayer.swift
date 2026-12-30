import Foundation
import UIKit
import SwiftUI

enum ExternalPlayerID: String, CaseIterable, Identifiable, Codable {
    case infuse
    case vidhub
    case senplayer
    case vlc

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .infuse: return "Infuse"
        case .vidhub: return "VidHub"
        case .senplayer: return "SenPlayer"
        case .vlc: return "VLC"
        }
    }

    var iconName: String {
        switch self {
        case .infuse: return "play.tv.fill"
        case .vidhub: return "play.rectangle.fill"
        case .senplayer: return "play.square.stack.fill"
        case .vlc: return "cone.fill"
        }
    }

    /// Scheme used only for canOpenURL installation checks.
    var probeScheme: String {
        switch self {
        case .infuse: return "infuse"
        case .vidhub: return "open-vidhub"
        case .senplayer: return "senplayer"
        case .vlc: return "vlc-x-callback"
        }
    }

    /// Whether the public interface returns a playback position that can honestly be saved.
    var supportsProgressCallback: Bool {
        switch self {
        case .infuse, .vidhub: return true
        case .senplayer, .vlc: return false
        }
    }

    var supportsAnyCallback: Bool {
        switch self {
        case .infuse, .vidhub, .vlc: return true
        case .senplayer: return false
        }
    }

    var badgeText: String {
        supportsProgressCallback ? "回调进度" : (supportsAnyCallback ? "仅返回" : "仅启动")
    }

    var interfaceSummary: String {
        switch self {
        case .infuse:
            return "infuse://x-callback-url/play · 退出时 x-success 返回 lastPlayedUrl 与 position"
        case .vidhub:
            return "open-vidhub://x-callback-url/play · x-success 返回 position、duration、status"
        case .senplayer:
            return "senplayer://x-callback-url/play?url= · 公开可用参数只有 url，不记录进度"
        case .vlc:
            return "vlc-x-callback://x-callback-url/stream · x-success 可返回，但不包含播放位置"
        }
    }

    var docsNote: String {
        switch self {
        case .infuse:
            return "依据 Firecore 官方《API for Third-Party Apps & Services》（Infuse 8.4.7+）。"
        case .vidhub:
            return "依据 VidHub 官方《第三方应用和服务如何调用 VidHub API 播放影片》新版 /play。"
        case .senplayer:
            return "依据公开的 senplayer://x-callback-url/play?url= 调用格式；未验证到官方进度回调文档，因此不伪造进度。"
        case .vlc:
            return "依据 VLC for iOS 公开的 vlc-x-callback://x-callback-url/stream 接口；只接收返回事件，不写进度。"
        }
    }
}

struct PlayerCallbackURLs {
    var success: URL
    var error: URL
    var cancel: URL
}

struct PlayerLaunchRequest {
    var mediaURL: String
    var filename: String?
    var startPosition: Double?
    var requestID: UUID
    var callbackBase: PlayerCallbackURLs
}

@MainActor
enum ExternalPlayerAdapter {

    static func isInstalled(_ player: ExternalPlayerID) -> Bool {
        guard let url = URL(string: "\(player.probeScheme)://") else { return false }
        return UIApplication.shared.canOpenURL(url)
    }

    static func callbackURLs(requestID: UUID, player: ExternalPlayerID) -> PlayerCallbackURLs {
        func make(_ action: String) -> URL {
            var components = URLComponents()
            components.scheme = "turbohub"
            components.host = "playback"
            components.path = "/\(action)"
            components.queryItems = [
                URLQueryItem(name: "rid", value: requestID.uuidString),
                URLQueryItem(name: "player", value: player.rawValue)
            ]
            return components.url ?? URL(string: "turbohub://playback/\(action)")!
        }
        return PlayerCallbackURLs(success: make("success"), error: make("error"), cancel: make("cancel"))
    }

    static func buildURL(for player: ExternalPlayerID, request: PlayerLaunchRequest) -> URL? {
        var components = URLComponents()
        var items: [URLQueryItem] = [URLQueryItem(name: "url", value: request.mediaURL)]

        switch player {
        case .infuse:
            components.scheme = "infuse"
            components.host = "x-callback-url"
            components.path = "/play"
            if let filename = request.filename, !filename.isEmpty {
                items.append(URLQueryItem(name: "filename", value: filename))
            }
            if let position = request.startPosition, position >= 1 {
                items.append(URLQueryItem(name: "position", value: String(Int(position))))
            }
            items.append(URLQueryItem(name: "x-success", value: request.callbackBase.success.absoluteString))
            items.append(URLQueryItem(name: "x-error", value: request.callbackBase.error.absoluteString))

        case .vidhub:
            components.scheme = "open-vidhub"
            components.host = "x-callback-url"
            components.path = "/play"
            if let filename = request.filename, !filename.isEmpty {
                items.append(URLQueryItem(name: "filename", value: filename))
            }
            if let position = request.startPosition, position > 0 {
                items.append(URLQueryItem(name: "position", value: String(Int(position))))
            }
            items.append(URLQueryItem(name: "request-id", value: request.requestID.uuidString))
            items.append(URLQueryItem(name: "x-source", value: "TurboHub"))
            items.append(URLQueryItem(name: "x-success", value: request.callbackBase.success.absoluteString))
            items.append(URLQueryItem(name: "x-error", value: request.callbackBase.error.absoluteString))
            items.append(URLQueryItem(name: "x-cancel", value: request.callbackBase.cancel.absoluteString))

        case .senplayer:
            // Only url is verified for SenPlayer; do not attach callbacks it may ignore.
            components.scheme = "senplayer"
            components.host = "x-callback-url"
            components.path = "/play"

        case .vlc:
            components.scheme = "vlc-x-callback"
            components.host = "x-callback-url"
            components.path = "/stream"
            items.append(URLQueryItem(name: "x-success", value: request.callbackBase.success.absoluteString))
            items.append(URLQueryItem(name: "x-error", value: request.callbackBase.error.absoluteString))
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
}

enum PlayerCallbackParser {
    static func parse(_ url: URL) -> PlayerCallbackEvent? {
        guard url.scheme?.lowercased() == "turbohub",
              url.host?.lowercased() == "playback",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }
        let path = components.path.lowercased()
        let kind: PlayerCallbackEvent.Kind
        switch path {
        case "/success", "success": kind = .success
        case "/error", "error": kind = .error
        case "/cancel", "cancel": kind = .cancel
        default: return nil
        }
        let items = Dictionary(components.queryItems?.compactMap { item -> (String, String)? in
            guard let value = item.value else { return nil }
            return (item.name.lowercased(), value)
        } ?? [], uniquingKeysWith: { _, last in last })

        let requestID = items["rid"].flatMap(UUID.init(uuidString:))
        let player = items["player"].flatMap(ExternalPlayerID.init(rawValue:))
        let position = items["position"].flatMap(Double.init)
        let duration = items["duration"].flatMap(Double.init)
        let finished: Bool?
        switch items["status"]?.lowercased() {
        case "finished": finished = true
        case "stopped": finished = false
        default: finished = nil
        }
        let message = items["errormessage"] ?? items["message"] ?? items["error"]
        return PlayerCallbackEvent(
            kind: kind,
            requestID: requestID,
            player: player,
            position: position,
            duration: duration,
            finished: finished,
            errorMessage: message
        )
    }
}

// MARK: - Share sheet

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) { }
}
