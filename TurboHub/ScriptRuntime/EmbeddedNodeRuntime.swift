import Foundation
import NodeMobileRuntime

// MARK: - Wire types

struct NodeCallRequest: Codable {
    var script: String
    var config: String?
    var profile: String
    var kind: String
    var api: String?
    var route: String?
    var body: JSONValue?
    var timeoutMs: Int?
    var method: String?
}

struct NodeCallResponse: Codable {
    var ok: Bool
    var status: Int?
    var text: String?
    var elapsedMs: Int?
    var port: Int?
    var warning: String?
    var error: String?
    var errorKind: String?
    var detail: String?
}

struct NodeControlInfo: Codable, Equatable {
    var port: Int
    var token: String
    var version: Int?
    var bundlePort: Int?
    var mediaPort: Int?
}

struct NodeMediaRegisterRequest: Codable {
    var url: String
    var headers: [String: String]
    var filename: String
}

struct NodeMediaRegisterResponse: Codable {
    var ok: Bool
    var url: String?
    var id: String?
    var error: String?
}

// MARK: - Node host client

/// Owns the single embedded Node.js runtime and talks to node_main.mjs over an authenticated loopback control port.
actor NodeHostClient {
    static let shared = NodeHostClient()

    private var control: NodeControlInfo?
    private var session: URLSession?
    private var launchTask: Task<NodeControlInfo, Error>?
    private(set) var latestBundlePort: Int = 0
    private var lastLaunchFailure: String?

    private let rootURL: URL
    private let controlURL: URL
    private let scriptURL: URL
    private let relistenURL: URL
    private let profileRoot: URL

    init(rootURL: URL? = nil) {
        let base = rootURL ?? LibraryRepository.defaultRootURL().appendingPathComponent("NodeHost", isDirectory: true)
        self.rootURL = base
        self.controlURL = base.appendingPathComponent("control.json")
        self.scriptURL = base.appendingPathComponent("node_main.mjs")
        self.relistenURL = base.appendingPathComponent("control.json.relisten")
        self.profileRoot = base.appendingPathComponent("profiles", isDirectory: true)
    }

    static var isRuntimeBundled: Bool {
        Bundle.main.url(forResource: "node_main", withExtension: "mjs") != nil
    }

    func runningBundlePort() -> Int { latestBundlePort }

    /// Calls the local bundle. `request` must contain absolute paths for the script, config and profile.
    func call(scriptPath: String, configPath: String?, profileDirectory: String, kind: String, api: String?, route: String?, body: JSONValue?, timeout: TimeInterval) async throws -> TransportResponse {
        let info = try await ensureStarted()
        let payload = NodeCallRequest(
            script: scriptPath,
            config: configPath,
            profile: profileDirectory,
            kind: kind,
            api: api,
            route: route,
            body: body,
            timeoutMs: Int(timeout * 1000),
            method: "POST"
        )
        do {
            return try await send(payload, using: info)
        } catch let failure as SourceFailure where Self.isControlConnectionFailure(failure) {
            // iOS may reclaim listening sockets after the app was suspended. Ask the host to bind new ports and retry once.
            do {
                let fresh = try await relisten(from: info)
                return try await send(payload, using: fresh)
            } catch {
                throw SourceFailure(
                    kind: .runtime,
                    title: "本机运行时未响应",
                    message: "本地脚本服务在重新连接后仍不可用，请稍后重试；若持续失败，可退出并重新打开 TurboHub",
                    detail: error.readableMessage,
                    retryable: true
                )
            }
        }
    }

    private func send(_ payload: NodeCallRequest, using info: NodeControlInfo) async throws -> TransportResponse {
        guard let url = URL(string: "http://127.0.0.1:\(info.port)/call") else {
            throw SourceFailure(kind: .runtime, title: "本机运行时地址无效", message: "无法构造本地控制端口地址")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = payload.kind == "config" ? 80 : 75
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue(info.token, forHTTPHeaderField: "x-turbohub-token")
        request.httpBody = try JSONEncoder().encode(payload)
        let started = Date()
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await sessionForControl().data(for: request)
        } catch let error as URLError {
            if error.code == .cancelled {
                throw SourceFailure(kind: .cancelled, title: "已取消", message: "本机脚本调用已取消")
            }
            if error.code == .timedOut {
                throw SourceFailure(kind: .timeout, title: "本机运行时响应超时", message: "脚本长时间没有返回结果", detail: "\(Int(Date().timeIntervalSince(started) * 1000)) ms", retryable: true)
            }
            if [.cannotConnectToHost, .networkConnectionLost, .notConnectedToInternet].contains(error.code) {
                throw SourceFailure(kind: .transport, title: "本机运行时连接中断", message: "无法连接本地脚本服务", detail: "URLError \(error.code.rawValue)", retryable: true)
            }
            throw SourceFailure(kind: .transport, title: "本机运行时通信失败", message: error.localizedDescription, retryable: true)
        }
        let http = response as? HTTPURLResponse
        if http?.statusCode == 403 {
            throw SourceFailure(kind: .runtime, title: "本机运行时鉴权失败", message: "本地脚本服务拒绝了请求", detail: "HTTP 403", retryable: false)
        }
        let decoded: NodeCallResponse
        do {
            decoded = try JSONDecoder().decode(NodeCallResponse.self, from: data)
        } catch {
            throw SourceFailure(kind: .runtime, title: "本机运行时返回异常", message: "无法解析本地脚本服务的响应", detail: OpenConfigParser.bodyPreview(data), retryable: false)
        }
        let elapsed = decoded.elapsedMs ?? Int(Date().timeIntervalSince(started) * 1000)
        if let port = decoded.port, port > 0 {
            latestBundlePort = port
        }
        guard decoded.ok else {
            let kind = decoded.errorKind ?? "runtime"
            switch kind {
            case "timeout":
                throw SourceFailure(kind: .timeout, title: "站点响应超时", message: decoded.error ?? "脚本没有在限定时间内完成请求", detail: decoded.detail, retryable: true)
            case "network":
                throw SourceFailure(kind: .transport, title: "本机脚本请求失败", message: decoded.error ?? "脚本内部请求失败", detail: decoded.detail, retryable: true)
            case "invalid":
                throw SourceFailure(kind: .protocolViolation, title: "请求格式不符合协议", message: decoded.error ?? "无效的站点接口请求", detail: decoded.detail)
            case "missing_script":
                throw SourceFailure(kind: .script, title: "找不到猫源脚本", message: decoded.error ?? "请重新连接并保存媒体库", detail: decoded.detail)
            case "no_start":
                throw SourceFailure(kind: .script, title: "不是 CatPawOpen 兼容脚本", message: decoded.error ?? "脚本没有导出 start(config)", detail: decoded.detail, retryable: false)
            case "script_load", "script_start":
                throw SourceFailure(kind: .script, title: "猫源脚本加载失败", message: decoded.error ?? "脚本启动失败", detail: decoded.detail, retryable: false)
            case "server_timeout":
                throw SourceFailure(kind: .script, title: "猫源脚本启动超时", message: decoded.error ?? "脚本没有启动 HTTP 服务", detail: decoded.detail, retryable: true)
            default:
                throw SourceFailure(kind: .runtime, title: "猫源脚本运行失败", message: decoded.error ?? "本机运行时发生错误", detail: decoded.detail, retryable: false)
            }
        }
        let body = Data((decoded.text ?? "").utf8)
        return TransportResponse(status: decoded.status ?? 200, data: body, elapsedMs: elapsed)
    }

    /// Force-reloads the running CatPaw bundle in place. The Node host reuses the previous loopback port when
    /// possible, restarts the script and clears every in-memory cache (including play-link caches).
    func reloadBundle(scriptPath: String, configPath: String?, profileDirectory: String) async throws -> Int {
        let info = try await ensureStarted()
        let payload = NodeCallRequest(
            script: scriptPath,
            config: configPath,
            profile: profileDirectory,
            kind: "reload",
            api: nil,
            route: nil,
            body: nil,
            timeoutMs: 75_000,
            method: "POST"
        )
        do {
            _ = try await send(payload, using: info)
        } catch let failure as SourceFailure where Self.isControlConnectionFailure(failure) {
            let fresh = try await relisten(from: info)
            _ = try await send(payload, using: fresh)
        }
        return latestBundlePort
    }

    /// Calls a `/website/api/...` endpoint inside the running CatPaw bundle (credentials, QR login, settings).
    func requestWebAPI(scriptPath: String, configPath: String?, profileDirectory: String, method: String, path: String, body: JSONValue?, timeout: TimeInterval) async throws -> TransportResponse {
        let info = try await ensureStarted()
        let payload = NodeCallRequest(
            script: scriptPath,
            config: configPath,
            profile: profileDirectory,
            kind: "web",
            api: nil,
            route: path,
            body: body,
            timeoutMs: Int(timeout * 1000),
            method: method
        )
        do {
            return try await send(payload, using: info)
        } catch let failure as SourceFailure where Self.isControlConnectionFailure(failure) {
            let fresh = try await relisten(from: info)
            return try await send(payload, using: fresh)
        }
    }

    /// Registers a media URL (and its required headers) with the embedded Node host's loopback media proxy.
    /// Returns a TurboHub-owned loopback URL that can be handed to an external player URL scheme; the proxy adds
    /// cloud-drive headers, forwards Range/HEAD, follows redirects and rewrites HLS child URLs.
    func registerMedia(target: String, headers: [String: String], filename: String) async throws -> URL {
        let info = try await ensureStarted()
        let payload = NodeMediaRegisterRequest(url: target, headers: headers, filename: filename)
        do {
            return try await sendMediaRegister(payload, using: info)
        } catch let failure as SourceFailure where Self.isControlConnectionFailure(failure) {
            let fresh = try await relisten(from: info)
            return try await sendMediaRegister(payload, using: fresh)
        }
    }

    private func sendMediaRegister(_ payload: NodeMediaRegisterRequest, using info: NodeControlInfo) async throws -> URL {
        guard let url = URL(string: "http://127.0.0.1:\(info.port)/media/register") else {
            throw SourceFailure(kind: .runtime, title: "本机播放代理地址无效", message: "无法构造媒体代理注册地址")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 18
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue(info.token, forHTTPHeaderField: "x-turbohub-token")
        request.httpBody = try JSONEncoder().encode(payload)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await sessionForControl().data(for: request)
        } catch let error as URLError {
            if [.cannotConnectToHost, .networkConnectionLost, .notConnectedToInternet, .timedOut].contains(error.code) {
                throw SourceFailure(kind: .transport, title: "本机运行时连接中断", message: "无法连接本地媒体代理", detail: "URLError \(error.code.rawValue)", retryable: true)
            }
            throw SourceFailure(kind: .transport, title: "本机媒体代理通信失败", message: error.localizedDescription, retryable: true)
        }
        if let http = response as? HTTPURLResponse, http.statusCode == 403 {
            throw SourceFailure(kind: .runtime, title: "本机媒体代理鉴权失败", message: "本地媒体代理拒绝了请求", detail: "HTTP 403", retryable: false)
        }
        let decoded: NodeMediaRegisterResponse
        do {
            decoded = try JSONDecoder().decode(NodeMediaRegisterResponse.self, from: data)
        } catch {
            throw SourceFailure(kind: .runtime, title: "本机媒体代理返回异常", message: "无法解析本地媒体代理的响应", detail: OpenConfigParser.bodyPreview(data), retryable: false)
        }
        guard decoded.ok, let raw = decoded.url, let proxyURL = URL(string: raw) else {
            throw SourceFailure(kind: .runtime, title: "无法创建本机播放代理", message: decoded.error ?? "本机媒体代理没有返回可用地址", retryable: true)
        }
        return proxyURL
    }

    private func ensureStarted() async throws -> NodeControlInfo {
        if let control, FileManager.default.fileExists(atPath: controlURL.path) {
            return control
        }
        if let launchTask {
            return try await launchTask.value
        }
        let task = Task<NodeControlInfo, Error> { [weak self] in
            guard let self else { throw SourceFailure(kind: .runtime, title: "运行时已释放", message: "本机脚本运行时不可用") }
            return try await self.launchNodeIfNeeded()
        }
        launchTask = task
        do {
            let info = try await task.value
            control = info
            launchTask = nil
            return info
        } catch {
            launchTask = nil
            if let failure = error as? SourceFailure { throw failure }
            throw SourceFailure(kind: .runtime, title: "本机脚本运行时启动失败", message: error.readableMessage, retryable: true)
        }
    }

    private func launchNodeIfNeeded() async throws -> NodeControlInfo {
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        // If another part of the app (or an earlier scene) already started the host, reuse it.
        if let existing = readControlFile(), existing.port > 0, existing.token.count >= 8 {
            let probe = try? await probe(existing)
            if probe == true {
                latestBundlePort = existing.bundlePort ?? 0
                return existing
            }
        }
        guard let bundledScript = Bundle.main.url(forResource: "node_main", withExtension: "mjs") else {
            throw SourceFailure(kind: .runtime, title: "缺少本机脚本运行时资源", message: "应用包内没有找到 node_main.mjs，无法运行 CatPaw 订阅")
        }
        let bundledData = try Data(contentsOf: bundledScript)
        if !FileManager.default.fileExists(atPath: scriptURL.path) || (try? Data(contentsOf: scriptURL)) != bundledData {
            try bundledData.write(to: scriptURL, options: .atomic)
        }
        try? FileManager.default.removeItem(at: controlURL)
        if !FileManager.default.fileExists(atPath: relistenURL.path) {
            FileManager.default.createFile(atPath: relistenURL.path, contents: Data())
        }
        try FileManager.default.createDirectory(at: profileRoot, withIntermediateDirectories: true)

        guard NodeMobileLink.isSupported else {
            throw SourceFailure(kind: .unsupported, title: "此设备不支持本机脚本运行时", message: "当前构建未内嵌 Node 运行时")
        }

        let exitBox = ExitStatusBox()
        let arguments = ["node", scriptURL.path, controlURL.path]
        let thread = Thread {
            let strings = arguments.map { Array($0.utf8CString) }
            let total = strings.reduce(0) { $0 + $1.count }
            // node_start expects its arguments in one contiguous block that lives as long as Node.
            let block = UnsafeMutablePointer<CChar>.allocate(capacity: total)
            var argv: [UnsafeMutablePointer<CChar>?] = []
            var offset = 0
            for string in strings {
                (block + offset).initialize(from: string, count: string.count)
                argv.append(block + offset)
                offset += string.count
            }
            argv.append(nil)
            let status = argv.withUnsafeMutableBufferPointer { buffer in
                NodeMobileLink.start(Int32(arguments.count), buffer.baseAddress)
            }
            exitBox.set(status)
        }
        thread.name = "TurboHub.NodeRuntime"
        thread.stackSize = 2 << 20
        thread.start()

        let deadline = Date().addingTimeInterval(48)
        while Date() < deadline {
            if let info = readControlFile(), info.port > 0 {
                latestBundlePort = info.bundlePort ?? 0
                return info
            }
            if let status = exitBox.value {
                throw SourceFailure(kind: .runtime, title: "本机脚本运行时意外退出", message: "Node 运行时已停止（退出码 \(status)）", retryable: true)
            }
            try? await Task.sleep(nanoseconds: 120_000_000)
        }
        throw SourceFailure(kind: .timeout, title: "本机脚本运行时启动超时", message: "Node 运行时在 48 秒内没有就绪", detail: "这通常发生在首次启动或设备内存紧张时，请重试", retryable: true)
    }

    private func readControlFile() -> NodeControlInfo? {
        guard let data = try? Data(contentsOf: controlURL) else { return nil }
        return try? JSONDecoder().decode(NodeControlInfo.self, from: data)
    }

    private func sessionForControl() -> URLSession {
        if let session { return session }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 85
        configuration.timeoutIntervalForResource = 160
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.urlCache = nil
        configuration.httpMaximumConnectionsPerHost = 4
        configuration.connectionProxyDictionary = [:]
        configuration.waitsForConnectivity = false
        let created = URLSession(configuration: configuration)
        session = created
        return created
    }

    private func probe(_ info: NodeControlInfo) async throws -> Bool {
        guard let url = URL(string: "http://127.0.0.1:\(info.port)/call") else { return false }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 1.2
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(info.token, forHTTPHeaderField: "x-turbohub-token")
        request.httpBody = Data(#"{"script":"","profile":"","kind":"ping"}"#.utf8)
        let (_, response) = try await sessionForControl().data(for: request)
        guard let http = response as? HTTPURLResponse else { return false }
        return http.statusCode == 200 || http.statusCode == 400
    }

    private func relisten(from old: NodeControlInfo) async throws -> NodeControlInfo {
        // Write in place (not atomically) so the inode stays the same and Node's fs.watch keeps receiving changes.
        if !FileManager.default.fileExists(atPath: relistenURL.path) {
            FileManager.default.createFile(atPath: relistenURL.path, contents: Data())
        }
        try Data("\(Date().timeIntervalSince1970)\n".utf8).write(to: relistenURL)
        let deadline = Date().addingTimeInterval(6)
        while Date() < deadline {
            try? await Task.sleep(nanoseconds: 150_000_000)
            if let info = readControlFile(), info.port != old.port || info.token != old.token {
                session?.invalidateAndCancel()
                session = nil
                control = info
                latestBundlePort = info.bundlePort ?? latestBundlePort
                return info
            }
        }
        throw SourceFailure(kind: .runtime, title: "无法重新连接本机运行时", message: "本地脚本服务没有重新监听")
    }

    private static func isControlConnectionFailure(_ failure: SourceFailure) -> Bool {
        guard failure.kind == .transport else { return false }
        guard let detail = failure.detail else { return true }
        return detail.contains("URLError -1004") || detail.contains("URLError -1005") || detail.contains("URLError -1009")
    }
}

private final class ExitStatusBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Int32?
    var value: Int32? {
        lock.lock(); defer { lock.unlock() }
        return stored
    }
    func set(_ status: Int32) {
        lock.lock(); stored = status; lock.unlock()
    }
}

// MARK: - Local transport

/// SourceTransport backed by the embedded Node runtime. Absolute HTTP(S) site APIs bypass Node and use URLSession.
final class LocalNodeTransport: SourceTransport, @unchecked Sendable {
    private let scriptPath: String
    private let configPath: String?
    private let profileDirectory: String
    private let fallbackSession: URLSession

    init(scriptPath: String, configPath: String?, profileDirectory: String) {
        self.scriptPath = scriptPath
        self.configPath = configPath
        self.profileDirectory = profileDirectory
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 120
        configuration.waitsForConnectivity = false
        self.fallbackSession = URLSession(configuration: configuration)
    }

    func send(_ call: SourceCall) async throws -> TransportResponse {
        if call.path.lowercased().hasPrefix("http://") || call.path.lowercased().hasPrefix("https://") {
            return try await sendAbsolute(call)
        }
        let route: String?
        let api: String?
        let kind: String
        if call.path == "/config" || call.path == "/config/" {
            kind = "config"
            api = nil
            route = nil
        } else {
            kind = "site"
            route = call.path.components(separatedBy: "/").last
            api = String(call.path.dropLast((route?.count ?? 0) + 1))
        }
        return try await NodeHostClient.shared.call(
            scriptPath: scriptPath,
            configPath: configPath,
            profileDirectory: profileDirectory,
            kind: kind,
            api: api,
            route: route,
            body: call.body,
            timeout: call.timeout
        )
    }

    private func sendAbsolute(_ call: SourceCall) async throws -> TransportResponse {
        guard let url = URL(string: call.path) else {
            throw SourceFailure(kind: .invalidInput, title: "站点接口地址无效", message: call.path)
        }
        var request = URLRequest(url: url)
        request.httpMethod = call.method
        request.timeoutInterval = call.timeout
        request.setValue("TurboHub/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        if let body = call.body {
            request.httpBody = body.encodedData()
            request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        }
        let started = Date()
        do {
            let (data, response) = try await fallbackSession.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            return TransportResponse(status: status, data: data, elapsedMs: Int(Date().timeIntervalSince(started) * 1000), url: response.url)
        } catch let error as URLError {
            if error.code == .timedOut {
                throw SourceFailure(kind: .timeout, title: "请求超时", message: "站点在限定时间内没有响应", retryable: true)
            }
            throw SourceFailure(kind: .transport, title: "网络请求失败", message: error.localizedDescription, retryable: true)
        }
    }
}
