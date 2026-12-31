import Darwin
import Foundation
import Network
import Observation
import SharedCore
import SwiftUI
import UIKit

struct TVQRSession: Identifiable {
    let id = UUID()
    let title: String
    let provider: String
    let task: CloudLoginTask
}

private enum TVPendingInspection {
    case open(OpenInspection)
    case catPaw(CatPawInspection)
}

/// LAN companion server for Apple TV. The TV shows a QR code; the phone opens a small configuration site served
/// from here and can add/switch/delete sources, log in cloud drives (QR on TV or manual Cookie), configure TMDB and
/// open the CatPaw source settings center itself. All credentials stay on the Apple TV.
@MainActor
@Observable
final class TVCompanionServer {
    var isRunning = false
    var port: UInt16 = 0
    var hostAddress: String?
    var pairURL: URL?
    var errorMessage: String?

    var qrLogin: TVQRSession?
    var qrStatus: String = ""
    var cloudRevision: Int = 0

    @ObservationIgnored private var app: AppModel?
    @ObservationIgnored private var server: TVHTTPServer?
    @ObservationIgnored private var token: String = ""
    @ObservationIgnored private var pending: [String: TVPendingInspection] = [:]
    @ObservationIgnored private var proxySession: URLSession?

    // MARK: - Lifecycle

    func start(app: AppModel) async {
        guard server == nil else { return }
        self.app = app
        token = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let handler: TVHTTPServer.Handler = { [weak self] request in
            guard let self else { return .jsonError("配对服务已停止", status: 500) }
            return await self.route(request)
        }
        let created = TVHTTPServer(handler: handler)
        server = created
        do {
            let boundPort = try await created.start()
            port = boundPort
            refreshPairingAddress()
            isRunning = true
            errorMessage = nil
        } catch {
            self.server = nil
            isRunning = false
            errorMessage = "无法启动手机配对服务：\(error.localizedDescription)"
        }
    }

    func stop() {
        server?.stop()
        server = nil
        isRunning = false
        qrLogin = nil
    }

    func refreshPairingAddress() {
        hostAddress = Self.preferredLANAddress()
        if let hostAddress, port > 0 {
            pairURL = URL(string: "http://\(hostAddress):\(port)/pair?t=\(token)")
            errorMessage = nil
        } else {
            pairURL = nil
            if isRunning {
                errorMessage = "没有找到 Apple TV 的局域网地址，请确认已连接 Wi-Fi 或网线"
            }
        }
    }

    var websiteProxyEntryURL: URL? {
        guard let hostAddress, port > 0, !token.isEmpty else { return nil }
        return URL(string: "http://\(hostAddress):\(port)/go-website?t=\(token)")
    }

    // MARK: - QR login state (displayed on TV, polled by overlay)

    func completeQRLogin(success: Bool, message: String) {
        if success {
            cloudRevision += 1
            qrStatus = qrLogin.map { "\($0.title)登录成功，已同步到所有猫源" } ?? message
        } else {
            qrStatus = message
        }
    }

    func clearQRLogin() {
        qrLogin = nil
    }

    // MARK: - Routing

    private func route(_ request: TVHTTPRequest) async -> TVHTTPResponse {
        guard isAuthorized(request) else {
            if request.path.hasPrefix("/api/") {
                return .jsonError("配对令牌无效，请重新扫描电视上的二维码", status: 401)
            }
            return .html(Self.unauthorizedPage, status: 401)
        }

        let pairCookie = ["Set-Cookie": "turbohub_pair=\(token); Path=/; HttpOnly; SameSite=Lax"]

        if request.path == "/" || request.path == "/pair" {
            return .html(companionPage(), headers: pairCookie)
        }
        if request.path == "/go-website" {
            return TVHTTPResponse(
                status: 302,
                contentType: "text/plain; charset=utf-8",
                body: Data(),
                headers: [
                    "Location": "/website",
                    "Set-Cookie": "turbohub_pair=\(token); Path=/; HttpOnly; SameSite=Lax"
                ]
            )
        }
        if request.path == "/website" || request.path.hasPrefix("/website/") {
            return await proxyWebsite(request)
        }
        if request.path.hasPrefix("/api/") {
            return await handleAPI(request)
        }
        if request.path == "/favicon.ico" {
            return .empty()
        }
        return .html(Self.notFoundPage, status: 404)
    }

    private func isAuthorized(_ request: TVHTTPRequest) -> Bool {
        guard !token.isEmpty else { return false }
        if request.query["t"] == token { return true }
        if request.headers["x-pair-token"] == token { return true }
        let cookie = request.headers["cookie"] ?? ""
        for part in cookie.split(separator: ";") {
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            if trimmed == "turbohub_pair=\(token)" { return true }
        }
        return false
    }

    private func companionPage() -> String {
        let fallback = Bundle.main.url(forResource: "CompanionPage", withExtension: "html")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
            ?? "<!doctype html><meta charset='utf-8'><body style='background:#0e0b12;color:#f6f3f8;font-family:-apple-system;padding:24px'><h1>TurboHub</h1><p>配对页面资源缺失，请更新应用后重试。</p></body>"
        return fallback
            .replacingOccurrences(of: "__PAIR_TOKEN__", with: token)
            .replacingOccurrences(of: "__PAIR_PORT__", with: "\(port)")
            .replacingOccurrences(of: "__PAIR_HOST__", with: hostAddress ?? "")
            .replacingOccurrences(of: "__APP_VERSION__", with: TVAppInfo.versionText)
    }

    // MARK: - API

    private func handleAPI(_ request: TVHTTPRequest) async -> TVHTTPResponse {
        let body = jsonBody(request)
        switch request.path {
        case "/api/state":
            if request.method != "GET" { return .jsonError("不支持的请求方法", status: 405) }
            return .jsonObject(buildState())

        case "/api/inspect":
            if request.method != "POST" { return .jsonError("不支持的请求方法", status: 405) }
            return await handleInspect(body)

        case "/api/add":
            if request.method != "POST" { return .jsonError("不支持的请求方法", status: 405) }
            return await handleAdd(body)

        case "/api/update":
            if request.method != "POST" { return .jsonError("不支持的请求方法", status: 405) }
            guard let app else { return .jsonError("应用尚未就绪", status: 500) }
            guard let id = uuid(from: body["id"]) else { return .jsonError("媒体库不存在") }
            app.updateLibrarySettings(
                id: id,
                manualName: string(body["name"]),
                manualEmoji: string(body["emoji"]),
                preferMetadata: bool(body["preferMetadata"], defaultValue: true)
            )
            return .jsonObject(["ok": true, "state": buildState()])

        case "/api/activate":
            if request.method != "POST" { return .jsonError("不支持的请求方法", status: 405) }
            guard let app else { return .jsonError("应用尚未就绪", status: 500) }
            guard let id = uuid(from: body["id"]) else { return .jsonError("媒体库不存在") }
            await app.activateLibrary(id: id)
            return .jsonObject(["ok": true, "state": buildState()])

        case "/api/delete":
            if request.method != "POST" { return .jsonError("不支持的请求方法", status: 405) }
            guard let app else { return .jsonError("应用尚未就绪", status: 500) }
            guard let id = uuid(from: body["id"]) else { return .jsonError("媒体库不存在") }
            await app.deleteLibrary(id: id)
            return .jsonObject(["ok": true, "state": buildState()])

        case "/api/refresh":
            if request.method != "POST" { return .jsonError("不支持的请求方法", status: 405) }
            guard let app else { return .jsonError("应用尚未就绪", status: 500) }
            await app.refreshActiveLibrary()
            return .jsonObject(["ok": true, "state": buildState()])

        case "/api/selectSite":
            if request.method != "POST" { return .jsonError("不支持的请求方法", status: 405) }
            guard let app else { return .jsonError("应用尚未就绪", status: 500) }
            guard let key = string(body["key"]), let session = app.session,
                  let site = session.sites.first(where: { $0.key == key }) else {
                return .jsonError("站点不存在")
            }
            await app.chooseSite(site)
            return .jsonObject(["ok": true, "state": buildState()])

        case "/api/tmdb":
            if request.method != "POST" { return .jsonError("不支持的请求方法", status: 405) }
            if let key = string(body["key"]) {
                let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    TMDBKeyStore.clear()
                } else if !TMDBKeyStore.save(trimmed) {
                    return .jsonError("无法保存 TMDB Key 到钥匙串", status: 500)
                }
            } else {
                TMDBKeyStore.clear()
            }
            app?.showBanner(TMDBKeyStore.hasKey ? "TMDB API Key 已保存" : "已清除 TMDB API Key", kind: .info)
            return .jsonObject(["ok": true, "state": buildState()])

        case "/api/diagnostics/clear":
            if request.method != "POST" { return .jsonError("不支持的请求方法", status: 405) }
            app?.clearDiagnostics()
            return .jsonObject(["ok": true])

        case "/api/diagnostics":
            if request.method != "GET" { return .jsonError("不支持的请求方法", status: 405) }
            return .jsonObject(["ok": true, "text": app?.diagnosticsText() ?? ""])

        case "/api/cloud":
            if request.method != "GET" { return .jsonError("不支持的请求方法", status: 405) }
            return await buildCloudState()

        case "/api/cloud/login/start":
            if request.method != "POST" { return .jsonError("不支持的请求方法", status: 405) }
            return await startCloudLogin(body)

        case "/api/cloud/login/cancel":
            if request.method != "POST" { return .jsonError("不支持的请求方法", status: 405) }
            if let session = qrLogin, let app {
                await app.cancelCloudLogin(taskId: session.task.taskId)
            }
            qrLogin = nil
            return .jsonObject(["ok": true])

        case "/api/cloud/manual":
            if request.method != "POST" { return .jsonError("不支持的请求方法", status: 405) }
            return await saveManualCredential(body)

        case "/api/cloud/clear":
            if request.method != "POST" { return .jsonError("不支持的请求方法", status: 405) }
            return await clearCloudCredential(body)

        default:
            return .jsonError("接口不存在", status: 404)
        }
    }

    // MARK: - State

    private func buildState() -> [String: Any] {
        var state: [String: Any] = [
            "ok": true,
            "timestamp": Int(Date().timeIntervalSince1970),
            "isRunning": isRunning,
            "pairURL": orNull(pairURL?.absoluteString),
            "hostAddress": orNull(hostAddress),
            "port": Int(port),
            "tmdbConfigured": TMDBService.hasAPIKey,
            "tmdbSaved": TMDBKeyStore.hasKey,
            "cloudRevision": cloudRevision,
            "qrStatus": qrStatus,
            "libraries": [],
            "players": [],
            "diagnosticCount": app?.diagnostics.count ?? 0
        ]
        guard let app else { return state }
        state["libraries"] = app.libraries.map { libraryDictionary($0, activeID: app.activeLibraryID) }
        state["activeLibraryID"] = orNull(app.activeLibraryID?.uuidString)
        state["isActivating"] = app.isActivating
        if let session = app.session {
            let selected = session.selectedSite
            let sites = session.sites.map { site -> [String: Any] in
                [
                    "key": site.key,
                    "name": site.name,
                    "selected": site.id == session.selectedSiteID,
                    "searchable": site.searchable
                ]
            }
            var info: [String: Any] = [
                "connected": true,
                "libraryName": session.library.displayName,
                "selectedSiteKey": orNull(selected?.key),
                "selectedSiteName": selected?.name ?? "未选择站点",
                "sites": sites,
                "isLoading": session.isLoading,
                "hasLoadedSite": session.hasLoadedSite,
                "itemCount": session.items.count,
                "categoryCount": session.home?.categories.count ?? 0,
                "selectedCategoryName": orNull(session.selectedCategory?.name),
                "hasMore": session.hasMore
            ]
            if let failure = session.loadError { info["error"] = failureDictionary(failure) }
            state["session"] = info
        } else if app.isActivating {
            let info: [String: Any] = [
                "connecting": true,
                "libraryName": app.activeLibrary?.displayName ?? ""
            ]
            state["session"] = info
        } else if let failure = app.activationError {
            let info: [String: Any] = [
                "connected": false,
                "error": failureDictionary(failure)
            ]
            state["session"] = info
        } else {
            state["session"] = NSNull()
        }
        if let failure = app.activationError {
            state["activationError"] = failureDictionary(failure)
        }
        if let qr = qrLogin {
            let info: [String: Any] = [
                "active": true,
                "title": qr.title,
                "provider": qr.provider,
                "message": qr.task.message
            ]
            state["qrLogin"] = info
        } else {
            state["qrLogin"] = NSNull()
        }
        let players: [[String: Any]] = ExternalPlayerID.allCases.map { player in
            [
                "id": player.rawValue,
                "name": player.displayName,
                "installed": ExternalPlayerAdapter.isInstalled(player)
            ]
        }
        state["players"] = players
        return state
    }

    private func libraryDictionary(_ library: MediaLibrary, activeID: UUID?) -> [String: Any] {
        var item: [String: Any] = [
            "id": library.id.uuidString,
            "name": library.displayName,
            "emoji": library.emoji,
            "kind": library.kindLabel,
            "kindRaw": library.kind.rawValue,
            "host": library.hostLabel,
            "active": library.id == activeID,
            "localImport": library.isLocalImport,
            "preferMetadata": library.preferLibraryMetadata
        ]
        if let name = library.manualName { item["manualName"] = name }
        if let emoji = library.manualEmoji { item["manualEmoji"] = emoji }
        if let input = library.inputURL { item["inputURL"] = input }
        if let script = library.script {
            item["scriptSHA256"] = script.scriptSHA256
            item["checksumVerified"] = script.checksumVerified
        }
        if let connected = library.lastConnectedAt {
            item["lastConnectedAt"] = ISO8601DateFormatter().string(from: connected)
        }
        return item
    }

    private func failureDictionary(_ failure: SourceFailure) -> [String: Any] {
        [
            "kind": failure.kind.rawValue,
            "title": failure.title,
            "message": failure.message,
            "detail": orNull(failure.detail),
            "status": orNull(failure.status),
            "retryable": failure.retryable
        ]
    }

    private func stepsArray(_ steps: [InspectionStep]) -> [[String: Any]] {
        steps.map { step in
            [
                "title": step.title,
                "state": step.state.rawValue,
                "detail": orNull(step.detail),
                "durationMs": orNull(step.durationMs)
            ]
        }
    }

    // MARK: - Inspect & add

    private func handleInspect(_ body: [String: Any]) async -> TVHTTPResponse {
        guard let app else { return .jsonError("应用尚未就绪", status: 500) }
        guard let input = string(body["input"])?.trimmingCharacters(in: .whitespacesAndNewlines), !input.isEmpty else {
            return .jsonError("请先粘贴来源链接")
        }
        let rawMode = (string(body["mode"]) ?? "auto").lowercased()
        let mode: SourceInputMode
        switch rawMode {
        case "open": mode = .openService
        case "catpaw": mode = .catPaw
        default: mode = .automatic
        }
        let url: URL
        let detection: SourceDetection
        do {
            url = try SourceDetector.normalizeInput(input)
            detection = try SourceDetector.detect(inputURL: url, mode: mode)
        } catch {
            return .jsonError("请输入有效的 http 或 https 地址")
        }

        let pendingID = UUID().uuidString
        switch detection {
        case .openService:
            let inspection = await app.inspectOpen(rawInput: url.absoluteString, forcedOpenMode: mode == .openService)
            if inspection.failure == nil, inspection.config != nil, inspection.endpoint != nil {
                pending[pendingID] = .open(inspection)
            }
            var response: [String: Any] = [
                "ok": true,
                "pendingId": orNull(inspection.failure == nil && inspection.config != nil && inspection.endpoint != nil ? pendingID : nil),
                "kind": "openService",
                "planSummary": inspection.endpoint?.configURL ?? "Open 服务",
                "normalizedInput": inspection.normalizedInput,
                "host": orNull(inspection.endpoint?.host),
                "steps": stepsArray(inspection.steps),
                "failure": orNull(inspection.failure.map { failureDictionary($0) }),
                "canConfirm": inspection.failure == nil && inspection.config != nil && inspection.endpoint != nil
            ]
            if let config = inspection.config, let endpoint = inspection.endpoint {
                let info: [String: Any] = [
                    "siteCount": config.videoSites.count,
                    "configURL": endpoint.configURL,
                    "baseURL": endpoint.baseURL,
                    "host": endpoint.host,
                    "metadataName": orNull(config.metadata?.name),
                    "metadataEmoji": orNull(config.metadata?.emoji)
                ]
                response["open"] = info
            }
            return .jsonObject(response)

        case .catPaw:
            let inspection = await app.inspectCatPaw(rawInput: url.absoluteString)
            if inspection.failure == nil, inspection.package != nil {
                pending[pendingID] = .catPaw(inspection)
            }
            var response: [String: Any] = [
                "ok": true,
                "pendingId": orNull(inspection.failure == nil && inspection.package != nil ? pendingID : nil),
                "kind": "catPaw",
                "planSummary": inspection.planSummary,
                "normalizedInput": inspection.normalizedInput,
                "host": orNull(inspection.host),
                "steps": stepsArray(inspection.steps),
                "failure": orNull(inspection.failure.map { failureDictionary($0) }),
                "canConfirm": inspection.failure == nil && inspection.package != nil
            ]
            if let package = inspection.package {
                let approval = package.approval
                let info: [String: Any] = [
                    "origin": approval.origin.rawValue,
                    "expectedMD5": orNull(approval.expectedMD5),
                    "actualMD5": approval.actualMD5,
                    "checksumProvided": approval.checksumProvided,
                    "checksumVerified": approval.checksumVerified,
                    "scriptSHA256": approval.scriptSHA256,
                    "configSHA256": orNull(approval.configSHA256),
                    "scriptBytes": approval.scriptBytes,
                    "configBytes": orNull(approval.configBytes),
                    "sourceURL": orNull(approval.sourceURL),
                    "checksumURL": orNull(approval.checksumURL),
                    "configURL": orNull(approval.configURL),
                    "hasConfig": package.configData != nil
                ]
                response["catpaw"] = info
            }
            return .jsonObject(response)
        }
    }

    private func handleAdd(_ body: [String: Any]) async -> TVHTTPResponse {
        guard let app else { return .jsonError("应用尚未就绪", status: 500) }
        guard let pendingID = string(body["pendingId"]), let inspection = pending[pendingID] else {
            return .jsonError("检测结果已过期，请重新检测来源")
        }
        let name = string(body["name"])
        let emoji = string(body["emoji"])
        let preferMetadata = bool(body["preferMetadata"], defaultValue: true)
        do {
            let library: MediaLibrary
            switch inspection {
            case .open(let value):
                library = try await app.createOpenLibrary(
                    inspection: value,
                    manualName: name,
                    manualEmoji: emoji,
                    preferMetadata: preferMetadata
                )
            case .catPaw(let value):
                library = try await app.createCatPawLibrary(
                    inspection: value,
                    manualName: name,
                    manualEmoji: emoji,
                    preferMetadata: preferMetadata
                )
            }
            pending.removeValue(forKey: pendingID)
            return .jsonObject([
                "ok": true,
                "library": libraryDictionary(library, activeID: app.activeLibraryID),
                "state": buildState()
            ])
        } catch {
            return .jsonError(readableMessage(error), status: 422)
        }
    }

    // MARK: - Cloud accounts

    private func buildCloudState() async -> TVHTTPResponse {
        guard let app else { return .jsonError("应用尚未就绪", status: 500) }
        guard let runtime = app.cloudRuntimeLibrary() else {
            return .jsonObject([
                "ok": true,
                "available": false,
                "runtimeName": NSNull(),
                "credentialName": NSNull(),
                "providers": [],
                "message": "还没有猫源订阅，请先在“来源”里添加一个猫源"
            ])
        }
        let credentialName: Any = orNull(app.cloudCredentialLibrary()?.displayName)
        do {
            let credentials = try await app.fetchCloudCredentials()
            let providers = TVCloudProvider.allCases.map { provider -> [String: Any] in
                [
                    "id": provider.rawValue,
                    "title": provider.title,
                    "symbol": provider.symbol,
                    "hint": provider.hint,
                    "qr": provider.qrProvider != nil,
                    "manualTitle": provider.manualButtonTitle,
                    "configured": provider.isConfigured(in: credentials),
                    "manualDescription": provider.manualDescription,
                    "primaryTitle": provider.primaryFieldTitle,
                    "secondaryTitle": provider.secondaryFieldTitle,
                    "usesSecondary": provider.usesSecondaryField,
                    "isAccountForm": provider.isAccountForm
                ]
            }
            var payload: [String: Any] = [
                "ok": true,
                "available": true,
                "runtimeName": runtime.displayName,
                "credentialName": credentialName,
                "providers": providers,
                "unsupported": NSNull(),
                "error": NSNull(),
                "configuredCount": TVCloudProvider.allCases.filter { $0.isConfigured(in: credentials) }.count,
                "websiteEntry": "/go-website?t=\(token)"
            ]
            if app.cloudCredentialLibrary() == nil {
                payload["unsupported"] = "这个猫源没有提供 /website/api/credentials 账号接口，可以使用手机版源设置中心登录，或切换支持账号接口的猫源。"
            }
            return .jsonObject(payload)
        } catch {
            let failure = error as? SourceFailure
            let unsupported = failure?.kind == .unsupported || failure?.status == 404
            let providers = TVCloudProvider.allCases.map { provider -> [String: Any] in
                [
                    "id": provider.rawValue,
                    "title": provider.title,
                    "symbol": provider.symbol,
                    "hint": provider.hint,
                    "qr": provider.qrProvider != nil,
                    "manualTitle": provider.manualButtonTitle,
                    "configured": false,
                    "manualDescription": provider.manualDescription,
                    "primaryTitle": provider.primaryFieldTitle,
                    "secondaryTitle": provider.secondaryFieldTitle,
                    "usesSecondary": provider.usesSecondaryField,
                    "isAccountForm": provider.isAccountForm
                ]
            }
            let unsupportedValue: Any = unsupported ? cloudFriendlyMessage(error) : NSNull()
            let errorValue: Any = unsupported ? NSNull() : readableMessage(error)
            return .jsonObject([
                "ok": true,
                "available": true,
                "runtimeName": runtime.displayName,
                "credentialName": credentialName,
                "providers": providers,
                "unsupported": unsupportedValue,
                "error": errorValue,
                "configuredCount": 0,
                "websiteEntry": "/go-website?t=\(token)"
            ])
        }
    }

    private func startCloudLogin(_ body: [String: Any]) async -> TVHTTPResponse {
        guard let app else { return .jsonError("应用尚未就绪", status: 500) }
        guard let raw = string(body["provider"]), let provider = TVCloudProvider(rawValue: raw), let qrProvider = provider.qrProvider else {
            return .jsonError("这个网盘不支持扫码登录，请使用 Cookie 登录")
        }
        do {
            let task = try await app.startCloudLogin(provider: qrProvider)
            qrLogin = TVQRSession(title: provider.title, provider: task.provider, task: task)
            qrStatus = "请在电视上扫描 \(provider.title) 登录二维码"
            return .jsonObject([
                "ok": true,
                "title": provider.title,
                "message": task.message,
                "onTV": true
            ])
        } catch {
            return .jsonError(cloudFriendlyMessage(error), status: 422)
        }
    }

    private func saveManualCredential(_ body: [String: Any]) async -> TVHTTPResponse {
        guard let app else { return .jsonError("应用尚未就绪", status: 500) }
        guard let raw = string(body["provider"]), let provider = TVCloudProvider(rawValue: raw) else {
            return .jsonError("未知的网盘类型")
        }
        let first = (string(body["primary"]) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let second = (string(body["secondary"]) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if first.isEmpty && second.isEmpty { return .jsonError("请先填写登录信息") }
        if provider == .pan123, (first.isEmpty || second.isEmpty) { return .jsonError("请输入 123 账号和密码") }
        if provider == .guangya {
            guard let data = first.data(using: .utf8), (try? JSONSerialization.jsonObject(with: data)) != nil else {
                return .jsonError("光鸭 Token 需要是有效的 JSON")
            }
        }
        let requests = provider.manualRequests(primary: first, secondary: second)
        if provider == .uc && requests.isEmpty { return .jsonError("请填写 Cookie 或 Token") }
        do {
            for request in requests {
                try await app.saveCloudCredential(path: request.path, values: request.values)
            }
            cloudRevision += 1
            qrStatus = "\(provider.title)登录信息已保存，并同步到所有猫源"
            return .jsonObject(["ok": true])
        } catch {
            return .jsonError(cloudFriendlyMessage(error), status: 422)
        }
    }

    private func clearCloudCredential(_ body: [String: Any]) async -> TVHTTPResponse {
        guard let app else { return .jsonError("应用尚未就绪", status: 500) }
        guard let raw = string(body["provider"]), let provider = TVCloudProvider(rawValue: raw) else {
            return .jsonError("未知的网盘类型")
        }
        var firstError: Error?
        for path in provider.clearPaths {
            do {
                try await app.deleteCloudCredential(path: path)
            } catch {
                if firstError == nil { firstError = error }
            }
        }
        if let firstError { return .jsonError(cloudFriendlyMessage(firstError), status: 422) }
        cloudRevision += 1
        qrStatus = "已退出\(provider.title)，并同步到所有猫源"
        return .jsonObject(["ok": true])
    }

    // MARK: - Website reverse proxy (phone-side CatPaw config centre)

    private func proxyWebsite(_ request: TVHTTPRequest) async -> TVHTTPResponse {
        guard let app else { return .html("应用尚未就绪", status: 500) }
        var base = await app.cloudRuntimeWebsiteURL()
        if base == nil {
            _ = try? await app.fetchCloudCredentials()
            base = await app.cloudRuntimeWebsiteURL()
        }
        guard let base, let bundlePort = base.port else {
            return .html(Self.websiteUnavailablePage, status: 502)
        }
        var components = URLComponents()
        components.scheme = "http"
        components.host = "127.0.0.1"
        components.port = bundlePort
        components.path = request.path
        if let original = URLComponents(string: "http://placeholder" + request.target) {
            let items = (original.queryItems ?? []).filter { $0.name != "t" }
            components.queryItems = items.isEmpty ? nil : items
        }
        guard let url = components.url else { return .html(Self.websiteUnavailablePage, status: 502) }
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = request.method
        urlRequest.timeoutInterval = 60
        let skipped: Set<String> = ["host", "connection", "content-length", "accept-encoding", "transfer-encoding"]
        for (name, value) in request.headers where !skipped.contains(name.lowercased()) {
            urlRequest.setValue(value, forHTTPHeaderField: name)
        }
        urlRequest.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if !request.body.isEmpty, request.method != "GET", request.method != "HEAD" {
            urlRequest.httpBody = request.body
        }
        do {
            let (data, response) = try await proxyURLSession().data(for: urlRequest)
            guard let http = response as? HTTPURLResponse else {
                return .html(Self.websiteUnavailablePage, status: 502)
            }
            let contentType = http.value(forHTTPHeaderField: "Content-Type") ?? "application/octet-stream"
            var headers: [String: String] = [:]
            let hostHeader = request.headers["host"] ?? "\(hostAddress ?? "127.0.0.1"):\(port)"
            if let location = http.value(forHTTPHeaderField: "Location") {
                headers["Location"] = rewriteLoopback(location, bundlePort: bundlePort, hostHeader: hostHeader)
            }
            var bodyData = data
            if isTextual(contentType), let text = String(data: data, encoding: .utf8) {
                let rewritten = rewriteLoopback(text, bundlePort: bundlePort, hostHeader: hostHeader)
                bodyData = Data(rewritten.utf8)
            }
            return TVHTTPResponse(status: http.statusCode, contentType: contentType, body: bodyData, headers: headers)
        } catch {
            return .html("无法读取源设置中心：\(readableMessage(error))", status: 502)
        }
    }

    private func isTextual(_ contentType: String) -> Bool {
        let lower = contentType.lowercased()
        return lower.contains("text/") || lower.contains("javascript") || lower.contains("json") || lower.contains("xml")
    }

    private func rewriteLoopback(_ text: String, bundlePort: Int, hostHeader: String) -> String {
        var output = text
        for host in ["127.0.0.1", "localhost", "0.0.0.0"] {
            output = output.replacingOccurrences(of: "http://\(host):\(bundlePort)", with: "http://\(hostHeader)")
            output = output.replacingOccurrences(of: "https://\(host):\(bundlePort)", with: "http://\(hostHeader)")
        }
        return output
    }

    private func proxyURLSession() -> URLSession {
        if let proxySession { return proxySession }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 90
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.urlCache = nil
        configuration.connectionProxyDictionary = [:]
        configuration.waitsForConnectivity = false
        let session = URLSession(configuration: configuration)
        proxySession = session
        return session
    }

    // MARK: - Helpers

    private func orNull<T>(_ value: T?) -> Any {
        if let value { return value }
        return NSNull()
    }

    private func jsonBody(_ request: TVHTTPRequest) -> [String: Any] {
        guard !request.body.isEmpty,
              let object = try? JSONSerialization.jsonObject(with: request.body) as? [String: Any] else {
            return [:]
        }
        return object
    }

    private func string(_ value: Any?) -> String? {
        if let text = value as? String { return text }
        return nil
    }

    private func bool(_ value: Any?, defaultValue: Bool) -> Bool {
        if let flag = value as? Bool { return flag }
        if let number = value as? NSNumber { return number.boolValue }
        return defaultValue
    }

    private func uuid(from value: Any?) -> UUID? {
        guard let text = value as? String else { return nil }
        return UUID(uuidString: text)
    }

    private func readableMessage(_ error: Error) -> String {
        if let failure = error as? SourceFailure {
            return failure.localizedSummary
        }
        return error.readableMessage
    }

    private func cloudFriendlyMessage(_ error: Error) -> String {
        if let failure = error as? SourceFailure, failure.kind == .unsupported || failure.status == 404 {
            return "这个猫源没有提供该网盘的账号接口，请在源设置中心登录，或换一个支持账号接口的猫源。"
        }
        return readableMessage(error)
    }

    private static func preferredLANAddress() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var candidates: [(name: String, address: String)] = []
        var pointer: UnsafeMutablePointer<ifaddrs>? = first
        while let current = pointer {
            defer { pointer = current.pointee.ifa_next }
            let flags = Int32(current.pointee.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0 else { continue }
            guard let addr = current.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let result = getnameinfo(
                addr,
                socklen_t(addr.pointee.sa_len),
                &host,
                socklen_t(host.count),
                nil,
                0,
                NI_NUMERICHOST
            )
            guard result == 0 else { continue }
            let ip = String(cString: host)
            guard !ip.isEmpty, !ip.hasPrefix("169.254."), ip != "0.0.0.0" else { continue }
            let name = String(cString: current.pointee.ifa_name)
            candidates.append((name, ip))
        }
        let preferred = candidates.filter { $0.name.hasPrefix("en") || $0.name.hasPrefix("bridge") }
        return (preferred.first ?? candidates.first)?.address
    }

    private static let unauthorizedPage = """
    <!doctype html><html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
    <title>TurboHub 配对</title><style>body{margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;background:#0e0b12;color:#f6f3f8;font-family:-apple-system,BlinkMacSystemFont,"PingFang SC",sans-serif;padding:32px}div{max-width:340px;text-align:center}h1{color:#e9a23b;font-size:24px;margin-bottom:10px}p{color:#a49ca9;line-height:1.6;font-size:15px}</style></head>
    <body><div><h1>配对令牌已失效</h1><p>请在 Apple TV 上重新打开“手机扫码配置”，再扫描电视上的新二维码。</p></div></body></html>
    """

    private static let notFoundPage = """
    <!doctype html><html lang="zh-CN"><head><meta charset="utf-8"><title>TurboHub</title></head><body style="background:#0e0b12;color:#f6f3f8;font-family:-apple-system;padding:32px"><h1>页面不存在</h1><p>请重新扫描 Apple TV 上的二维码。</p></body></html>
    """

    private static let websiteUnavailablePage = """
    <!doctype html><html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
    <title>源设置中心</title><style>body{margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;background:#0e0b12;color:#f6f3f8;font-family:-apple-system,BlinkMacSystemFont,"PingFang SC",sans-serif;padding:32px}div{max-width:340px;text-align:center}h1{color:#e9a23b;font-size:22px}p{color:#a49ca9;line-height:1.6;font-size:15px}</style></head>
    <body><div><h1>源设置中心暂不可用</h1><p>请先在 Apple TV 上连接一个猫源，或在手机配对页刷新来源后重试。</p></div></body></html>
    """
}
