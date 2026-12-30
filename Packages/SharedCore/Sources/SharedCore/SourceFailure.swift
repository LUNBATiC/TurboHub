import Foundation

public struct SourceFailure: Error, LocalizedError, Sendable, Equatable {
    public enum Kind: String, Sendable {
        case invalidInput
        case transport
        case timeout
        case cancelled
        case http
        case decoding
        case protocolViolation
        case script
        case runtime
        case notConfigured
        case unsupported
    }

    public let kind: Kind
    public let title: String
    public let message: String
    public let detail: String?
    public let status: Int?
    public let retryable: Bool

    public init(
        kind: Kind,
        title: String,
        message: String,
        detail: String? = nil,
        status: Int? = nil,
        retryable: Bool = false
    ) {
        self.kind = kind
        self.title = title
        self.message = message
        self.detail = detail
        self.status = status
        self.retryable = retryable
    }

    public var errorDescription: String? { message }

    public var localizedSummary: String {
        if let status {
            return "\(title)（HTTP \(status)）：\(message)"
        }
        return "\(title)：\(message)"
    }

    public static func invalidInput(_ message: String) -> SourceFailure {
        SourceFailure(kind: .invalidInput, title: "地址或输入无效", message: message)
    }

    public static func decoding(_ message: String, detail: String? = nil) -> SourceFailure {
        SourceFailure(kind: .decoding, title: "返回格式无法解析", message: message, detail: detail, retryable: true)
    }

    public static func protocolViolation(_ message: String, detail: String? = nil) -> SourceFailure {
        SourceFailure(kind: .protocolViolation, title: "不符合公开协议", message: message, detail: detail)
    }
}

extension Error {
    /// A short, readable description that never exposes a Swift error type name to the user.
    public var readableMessage: String {
        if let failure = self as? SourceFailure {
            return failure.localizedSummary
        }
        if let urlError = self as? URLError {
            switch urlError.code {
            case .timedOut: return "请求超时"
            case .notConnectedToInternet, .networkConnectionLost: return "网络连接中断"
            case .cannotFindHost, .dnsLookupFailed: return "无法解析域名"
            case .cannotConnectToHost: return "无法连接服务器"
            case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate:
                return "HTTPS 证书校验失败"
            case .cancelled: return "请求已取消"
            default: return urlError.localizedDescription
            }
        }
        return localizedDescription
    }
}
