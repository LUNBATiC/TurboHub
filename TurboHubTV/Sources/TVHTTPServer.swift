import Foundation
import Network

struct TVHTTPRequest: Sendable {
    let method: String
    let target: String
    let path: String
    let query: [String: String]
    let headers: [String: String]
    let body: Data
}

struct TVHTTPResponse: Sendable {
    let status: Int
    let contentType: String
    let body: Data
    var headers: [String: String] = [:]

    static func html(_ text: String, status: Int = 200, headers: [String: String] = [:]) -> TVHTTPResponse {
        TVHTTPResponse(status: status, contentType: "text/html; charset=utf-8", body: Data(text.utf8), headers: headers)
    }

    static func jsonObject(_ object: [String: Any], status: Int = 200, headers: [String: String] = [:]) -> TVHTTPResponse {
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [])) ?? Data(#"{"ok":false,"error":"响应编码失败"}"#.utf8)
        return TVHTTPResponse(status: status, contentType: "application/json; charset=utf-8", body: data, headers: headers)
    }

    static func jsonError(_ message: String, status: Int = 400, headers: [String: String] = [:]) -> TVHTTPResponse {
        let payload: [String: Any] = ["ok": false, "error": message]
        return jsonObject(payload, status: status, headers: headers)
    }

    static func empty(status: Int = 204) -> TVHTTPResponse {
        TVHTTPResponse(status: status, contentType: "text/plain; charset=utf-8", body: Data(), headers: [:])
    }
}

private final class TVResumeGate: @unchecked Sendable {
    private let lock = NSLock()
    private var used = false

    func take() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if used { return false }
        used = true
        return true
    }
}

/// Loopback-free LAN HTTP listener used by the phone pairing page. It only parses simple HTTP/1.1 requests
/// (Content-Length bodies, Connection: close responses), which is all the companion page and its fetch calls need.
final class TVHTTPServer: @unchecked Sendable {
    typealias Handler = @Sendable (TVHTTPRequest) async -> TVHTTPResponse

    private let queue = DispatchQueue(label: "TurboHubTV.PairingServer")
    private let handler: Handler
    private var listener: NWListener?
    private let lock = NSLock()

    init(handler: @escaping Handler) {
        self.handler = handler
    }

    func start() async throws -> UInt16 {
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        let listener = try NWListener(using: parameters, on: .any)
        self.listener = listener
        listener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }
        return try await withCheckedThrowingContinuation { continuation in
            let gate = TVResumeGate()
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    let port = listener.port?.rawValue ?? 0
                    if gate.take() {
                        if port > 0 {
                            continuation.resume(returning: port)
                        } else {
                            continuation.resume(throwing: NSError(domain: "TurboHubTV.Pairing", code: 1, userInfo: [NSLocalizedDescriptionKey: "配对服务没有分配到端口"]))
                        }
                    }
                case .failed(let error):
                    if gate.take() { continuation.resume(throwing: error) }
                case .cancelled:
                    if gate.take() {
                        continuation.resume(throwing: NSError(domain: "TurboHubTV.Pairing", code: 2, userInfo: [NSLocalizedDescriptionKey: "配对服务已停止"]))
                    }
                default:
                    break
                }
            }
            listener.start(queue: queue)
        }
    }

    func stop() {
        lock.lock()
        let current = listener
        listener = nil
        lock.unlock()
        current?.cancel()
    }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(connection, buffer: Data())
    }

    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }
            var accumulated = buffer
            if let data { accumulated.append(data) }
            if accumulated.count > 8 * 1024 * 1024 {
                self.send(.jsonError("请求内容过大", status: 413), on: connection)
                return
            }
            if let request = Self.parseRequest(accumulated) {
                Task { [weak self] in
                    guard let self else { return }
                    let response = await self.handler(request)
                    self.send(response, on: connection)
                }
                return
            }
            if isComplete || error != nil {
                connection.cancel()
                return
            }
            self.receive(connection, buffer: accumulated)
        }
    }

    private func send(_ response: TVHTTPResponse, on connection: NWConnection) {
        let reason = Self.reasonPhrase(for: response.status)
        var head = "HTTP/1.1 \(response.status) \(reason)\r\n"
        head += "Content-Type: \(response.contentType)\r\n"
        head += "Content-Length: \(response.body.count)\r\n"
        head += "Connection: close\r\n"
        head += "Cache-Control: no-store\r\n"
        for (name, value) in response.headers {
            head += "\(name): \(value)\r\n"
        }
        head += "\r\n"
        var payload = Data(head.utf8)
        payload.append(response.body)
        connection.send(content: payload, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private static func parseRequest(_ data: Data) -> TVHTTPRequest? {
        guard let headerEnd = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let headerData = data[data.startIndex..<headerEnd.lowerBound]
        guard let headerText = String(data: headerData, encoding: .utf8) else { return nil }
        let lines = headerText.components(separatedBy: "\r\n")
        guard let first = lines.first else { return nil }
        let parts = first.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 2 else { return nil }
        let method = String(parts[0]).uppercased()
        let target = String(parts[1])
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if !name.isEmpty { headers[name] = value }
        }
        let contentLength = Int(headers["content-length"] ?? "") ?? 0
        if contentLength < 0 || contentLength > 6 * 1024 * 1024 { return nil }
        let bodyStart = headerEnd.upperBound
        let available = data.distance(from: bodyStart, to: data.endIndex)
        if available < contentLength { return nil }
        let bodyEnd = data.index(bodyStart, offsetBy: contentLength)
        let body = Data(data[bodyStart..<bodyEnd])
        let components = URLComponents(string: target.hasPrefix("/") ? "http://localhost" + target : target)
        let path = components?.path ?? "/"
        var query: [String: String] = [:]
        for item in components?.queryItems ?? [] {
            if query[item.name] == nil { query[item.name] = item.value ?? "" }
        }
        return TVHTTPRequest(method: method, target: target, path: path, query: query, headers: headers, body: body)
    }

    private static func reasonPhrase(for status: Int) -> String {
        switch status {
        case 200: return "OK"
        case 204: return "No Content"
        case 302: return "Found"
        case 400: return "Bad Request"
        case 401: return "Unauthorized"
        case 404: return "Not Found"
        case 405: return "Method Not Allowed"
        case 413: return "Payload Too Large"
        case 500: return "Internal Server Error"
        case 502: return "Bad Gateway"
        case 504: return "Gateway Timeout"
        default: return "Response"
        }
    }
}
