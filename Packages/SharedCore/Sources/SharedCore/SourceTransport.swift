import Foundation

public struct SourceCall: Sendable {
    public var method: String
    public var path: String
    public var body: JSONValue?
    public var timeout: TimeInterval
    public var retries: Int

    public init(method: String, path: String, body: JSONValue? = nil, timeout: TimeInterval = 25, retries: Int = 1) {
        self.method = method
        self.path = path
        self.body = body
        self.timeout = timeout
        self.retries = max(0, retries)
    }
}

public struct TransportResponse: Sendable {
    public var status: Int
    public var data: Data
    public var elapsedMs: Int
    public var url: URL?

    public init(status: Int, data: Data, elapsedMs: Int, url: URL? = nil) {
        self.status = status
        self.data = data
        self.elapsedMs = elapsedMs
        self.url = url
    }
}

public protocol SourceTransport: Sendable {
    /// Performs one logical call. Non-2xx HTTP responses are returned, not thrown; transport failures are thrown.
    func send(_ call: SourceCall) async throws -> TransportResponse
}

/// HTTP transport for an Open service (`/config` + `/spider/...`).
public final class URLSessionTransport: SourceTransport, @unchecked Sendable {
    private let baseURL: URL
    private let configURL: URL?
    private let session: URLSession

    public init(baseURL: URL, configURL: URL? = nil, session: URLSession? = nil) {
        self.baseURL = baseURL
        self.configURL = configURL
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 30
            configuration.timeoutIntervalForResource = 120
            configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            configuration.urlCache = nil
            configuration.httpMaximumConnectionsPerHost = 8
            configuration.waitsForConnectivity = false
            self.session = URLSession(configuration: configuration)
        }
    }

    public func send(_ call: SourceCall) async throws -> TransportResponse {
        let url = resolveURL(for: call.path)
        var lastFailure: SourceFailure?

        for attempt in 0...call.retries {
            if Task.isCancelled {
                throw SourceFailure(kind: .cancelled, title: "已取消", message: "请求已取消")
            }
            if attempt > 0 {
                try? await Task.sleep(nanoseconds: UInt64(350_000_000 * attempt))
            }

            var request = URLRequest(url: url)
            request.httpMethod = call.method
            request.timeoutInterval = call.timeout
            request.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
            request.setValue("TurboHub/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
            if let body = call.body {
                request.httpBody = body.encodedData()
                request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
            }

            let started = Date()
            do {
                let (data, response) = try await session.data(for: request)
                let elapsed = Int(Date().timeIntervalSince(started) * 1000)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status == 0 {
                    throw SourceFailure(kind: .transport, title: "网络响应无效", message: "服务器没有返回 HTTP 状态", retryable: true)
                }
                if status >= 500 && attempt < call.retries {
                    lastFailure = SourceFailure(kind: .http, title: "服务器暂时不可用", message: "HTTP \(status)", detail: OpenConfigParser.bodyPreview(data), status: status, retryable: true)
                    continue
                }
                return TransportResponse(status: status, data: data, elapsedMs: elapsed, url: response.url ?? url)
            } catch let failure as SourceFailure {
                lastFailure = failure
                if attempt < call.retries, failure.kind == .transport || failure.kind == .timeout { continue }
                throw failure
            } catch is CancellationError {
                throw SourceFailure(kind: .cancelled, title: "已取消", message: "请求已取消")
            } catch let error as URLError {
                let elapsed = Int(Date().timeIntervalSince(started) * 1000)
                let failure: SourceFailure
                switch error.code {
                case .cancelled:
                    throw SourceFailure(kind: .cancelled, title: "已取消", message: "请求已取消")
                case .timedOut:
                    failure = SourceFailure(kind: .timeout, title: "请求超时", message: "服务器在 \(Int(call.timeout)) 秒内没有响应", detail: "\(url.host ?? "") · \(elapsed) ms", retryable: true)
                case .notConnectedToInternet, .networkConnectionLost:
                    failure = SourceFailure(kind: .transport, title: "网络连接中断", message: "请检查网络后重试", detail: error.localizedDescription, retryable: true)
                case .cannotFindHost, .dnsLookupFailed:
                    failure = SourceFailure(kind: .transport, title: "无法解析域名", message: url.host ?? "未知主机", detail: error.localizedDescription, retryable: false)
                case .cannotConnectToHost:
                    failure = SourceFailure(kind: .transport, title: "无法连接服务器", message: "\(url.host ?? "服务器") 拒绝了连接", detail: error.localizedDescription, retryable: true)
                case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateNotYetValid:
                    failure = SourceFailure(kind: .transport, title: "HTTPS 证书校验失败", message: "为保护你的连接，TurboHub 不会跳过证书校验", detail: error.localizedDescription, retryable: false)
                case .appTransportSecurityRequiresSecureConnection:
                    failure = SourceFailure(kind: .transport, title: "系统阻止了明文 HTTP 请求", message: "请检查应用的网络设置", detail: error.localizedDescription, retryable: false)
                default:
                    failure = SourceFailure(kind: .transport, title: "网络请求失败", message: error.localizedDescription, retryable: true)
                }
                lastFailure = failure
                if attempt < call.retries { continue }
                throw failure
            } catch {
                throw SourceFailure(kind: .transport, title: "网络请求失败", message: error.localizedDescription, retryable: true)
            }
        }

        throw lastFailure ?? SourceFailure(kind: .transport, title: "网络请求失败", message: "未知错误", retryable: true)
    }

    private func resolveURL(for path: String) -> URL {
        let lower = path.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
            return URL(string: path) ?? baseURL
        }
        if path == "/config", let configURL {
            return configURL
        }
        var baseString = baseURL.absoluteString
        while baseString.hasSuffix("/") { baseString.removeLast() }
        var pathString = path
        if !pathString.hasPrefix("/") { pathString = "/" + pathString }
        return URL(string: baseString + pathString) ?? baseURL
    }
}
