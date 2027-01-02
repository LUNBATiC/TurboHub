import Foundation

/// The CatPawOpen-compatible HTTP contract shared by a remote Open service and the local bundle runtime.
/// `/config` lists sites; each site's `api` prefix answers POST `init`, `home`, `category`, `search`, `detail`, `play`.
public actor OpenAPIClient {
    private let transport: SourceTransport
    private var initializedSites: Set<String> = []

    public init(transport: SourceTransport) {
        self.transport = transport
    }

    public func fetchConfig() async throws -> OpenConfig {
        let response = try await transport.send(SourceCall(method: "GET", path: "/config", timeout: 32, retries: 2))
        try ensureSuccess(response, route: "config")
        let config = try OpenConfigParser.parseConfig(response.data)
        guard !config.videoSites.isEmpty else {
            throw SourceFailure.protocolViolation(
                "配置已读取，但没有可用的视频站点",
                detail: OpenConfigParser.bodyPreview(response.data)
            )
        }
        return config
    }

    /// Forgets which sites were initialized, so the next request re-runs `/init` after a bundle reload.
    public func resetInitializedSites() {
        initializedSites.removeAll()
    }

    public func initialize(site: OpenSite) async throws {
        let key = site.id
        if initializedSites.contains(key) { return }
        let response = try await transport.send(SourceCall(
            method: "POST",
            path: endpoint(site, "init"),
            body: .object([:]),
            timeout: 18,
            retries: 0
        ))
        if response.status == 404 {
            initializedSites.insert(key)
            return
        }
        try ensureSuccess(response, route: "init")
        initializedSites.insert(key)
    }

    public func home(site: OpenSite) async throws -> HomeFeed {
        try await initialize(site: site)
        let response = try await call(site, "home", body: .object(["filter": .bool(true)]), timeout: 32, retries: 1)
        try ensureSuccess(response, route: "home")
        guard !response.data.isEmpty else { return HomeFeed() }
        return try OpenConfigParser.parseHome(response.data)
    }

    public func category(site: OpenSite, categoryID: String, page: Int = 1, filters: [String: String] = [:]) async throws -> MediaPage {
        try await initialize(site: site)
        let filterObject = Dictionary(uniqueKeysWithValues: filters.map { ($0.key, JSONValue.string($0.value)) })
        let body: JSONValue = .object([
            "id": .string(categoryID),
            "page": .number(Double(page)),
            "filter": .bool(true),
            "filters": .object(filterObject)
        ])
        let response = try await call(site, "category", body: body, timeout: 38, retries: 1)
        try ensureSuccess(response, route: "category")
        if response.data.isEmpty { return MediaPage(page: page, pageCount: page, items: []) }
        var result = try OpenConfigParser.parsePage(response.data)
        if result.page <= 0 { result.page = page }
        return result
    }

    public func search(site: OpenSite, query: String, page: Int = 1, quick: Bool = false) async throws -> MediaPage {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return MediaPage(page: 1, pageCount: 1, items: []) }
        try await initialize(site: site)
        let body: JSONValue = .object([
            "wd": .string(keyword),
            "page": .number(Double(page)),
            "quick": .bool(quick)
        ])
        let response = try await call(site, "search", body: body, timeout: 38, retries: 1)
        if response.status == 404 { return MediaPage(page: page, pageCount: page, items: []) }
        try ensureSuccess(response, route: "search")
        if response.data.isEmpty { return MediaPage(page: page, pageCount: page, items: []) }
        var result = try OpenConfigParser.parsePage(response.data)
        if result.page <= 0 { result.page = page }
        return result
    }

    public func detail(site: OpenSite, id: String, fallback: MediaItem? = nil) async throws -> MediaDetail {
        try await initialize(site: site)
        let response = try await call(site, "detail", body: .object(["id": .string(id)]), timeout: 58, retries: 1)
        try ensureSuccess(response, route: "detail")
        do {
            return try OpenConfigParser.parseDetail(response.data, fallback: fallback)
        } catch let failure as SourceFailure {
            throw SourceFailure(
                kind: failure.kind,
                title: failure.title,
                message: failure.message,
                detail: failure.detail,
                status: response.status,
                retryable: true
            )
        }
    }

    public func play(site: OpenSite, flag: String, episodeID: String) async throws -> PlayResolution {
        try await initialize(site: site)
        let body: JSONValue = .object([
            "flag": .string(flag),
            "id": .string(episodeID)
        ])
        let response = try await call(site, "play", body: body, timeout: 58, retries: 0)
        try ensureSuccess(response, route: "play")
        return try OpenConfigParser.parsePlay(response.data)
    }

    // MARK: - Internals

    private func call(_ site: OpenSite, _ route: String, body: JSONValue, timeout: TimeInterval, retries: Int) async throws -> TransportResponse {
        let started = Date()
        do {
            return try await transport.send(SourceCall(method: "POST", path: endpoint(site, route), body: body, timeout: timeout, retries: retries))
        } catch let failure as SourceFailure {
            let elapsed = Int(Date().timeIntervalSince(started) * 1000)
            let suffix = "\(site.name) · /\(route) · \(elapsed) ms"
            let detail = [failure.detail, suffix].compactMap { $0 }.joined(separator: "\n")
            throw SourceFailure(
                kind: failure.kind,
                title: failure.title,
                message: failure.message,
                detail: detail,
                status: failure.status,
                retryable: failure.retryable
            )
        }
    }

    private func endpoint(_ site: OpenSite, _ route: String) -> String {
        var base = site.api.trimmingCharacters(in: .whitespacesAndNewlines)
        if base.isEmpty { base = "/spider/\(site.key)/\(site.type)" }
        while base.hasSuffix("/") { base.removeLast() }
        return base + "/" + route
    }

    private func ensureSuccess(_ response: TransportResponse, route: String) throws {
        guard (200...299).contains(response.status) else {
            let message = Self.errorMessage(from: response.data)
            let fallback: String
            switch response.status {
            case 404: fallback = "站点没有提供 /\(route) 接口，或该资源不存在"
            case 401, 403: fallback = "站点拒绝了请求，可能需要登录或配置 Cookie"
            case 429: fallback = "请求过于频繁，请稍后再试"
            case 500...599: fallback = "站点内部错误，通常是来源暂时不可用或尚未完成登录配置"
            default: fallback = "站点返回了 HTTP \(response.status)"
            }
            throw SourceFailure(
                kind: .http,
                title: "站点调用失败",
                message: message ?? fallback,
                detail: "HTTP \(response.status) · /\(route) · \(response.elapsedMs) ms\n\(OpenConfigParser.bodyPreview(response.data))",
                status: response.status,
                retryable: response.status == 408 || response.status == 429 || response.status >= 500
            )
        }
    }

    private static func errorMessage(from data: Data) -> String? {
        guard let json = try? JSONValue.parse(data), let object = json.object else { return nil }
        let candidates = ["message", "msg", "error", "errorMessage", "error_message"]
        for key in candidates {
            if let text = object[key]?.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                return text
            }
        }
        if let nested = object["error"]?.object, let text = nested["message"]?.text, !text.isEmpty {
            return text
        }
        return nil
    }
}
