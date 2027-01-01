import Foundation
import Observation
import Security

struct CloudSyncFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

struct CloudSyncSummary: Codable, Equatable {
    var libraries: Int = 0
    var history: Int = 0
    var posters: Int = 0
    var credentials: Bool = false
    var files: Int = 0
    var totalBytes: Int = 0
    var appVersion: String = ""
    var device: String = ""
    var createdAt: Date = Date()

    var displayText: String {
        var parts: [String] = ["\(libraries) 个来源", "\(history) 条观看记录"]
        if posters > 0 { parts.append("\(posters) 部自定义海报") }
        if credentials { parts.append("含网盘登录凭据") }
        return parts.joined(separator: " · ")
    }
}

struct CloudSyncArchive: Codable {
    var v: Int = 1
    var createdAt: Date = Date()
    var files: [String: Data] = [:]
    var settings: [String: String] = [:]
    var summary = CloudSyncSummary()
}

enum CloudSyncKeychain {
    private static var service: String {
        (Bundle.main.bundleIdentifier ?? "TurboHub") + ".cloudsync"
    }
    private static let tokenAccount = "token"
    private static let emailAccount = "email"
    private static let expiryAccount = "expiry"
    private static let iso = ISO8601DateFormatter()

    private static func query(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    private static func save(_ value: String, account: String) {
        let base = query(account)
        SecItemDelete(base as CFDictionary)
        var item = base
        item[kSecValueData as String] = Data(value.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }

    private static func read(_ account: String) -> String? {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let text = String(data: data, encoding: .utf8), !text.isEmpty else { return nil }
        return text
    }

    static var token: String? { read(tokenAccount) }
    static var email: String? { read(emailAccount) }
    static var expiresAt: Date? {
        guard let raw = read(expiryAccount) else { return nil }
        return iso.date(from: raw)
    }

    static func save(token: String, email: String, expiresAt: Date) {
        save(token, account: tokenAccount)
        save(email, account: emailAccount)
        save(iso.string(from: expiresAt), account: expiryAccount)
    }

    static func clear() {
        for account in [tokenAccount, emailAccount, expiryAccount] {
            SecItemDelete(query(account) as CFDictionary)
        }
    }
}

enum CloudSyncScope {
    static let storageKey = "TurboHub.cloudSync.scope.v1"

    static var raw: String { UserDefaults.standard.string(forKey: storageKey) ?? "" }
    static var isLimited: Bool { !raw.isEmpty }
    static var selectedIDs: Set<UUID> { ids(from: raw) }

    static func ids(from raw: String) -> Set<UUID> {
        Set(raw.split(separator: ",").compactMap { UUID(uuidString: String($0)) })
    }

    static func raw(from ids: Set<UUID>) -> String {
        ids.map(\.uuidString).sorted().joined(separator: ",")
    }
}

/// Mirrors the sync.shayin.cc.cd account backup used by Turbo/Muse, storing TurboHub's data in its own `turboHub`
/// namespace so an existing account backup from the other app is never overwritten.
enum TurboCloudSyncService {
    static let baseURL = URL(string: "https://sync.shayin.cc.cd")!
    private static let iso = ISO8601DateFormatter()
    private static let namespaceKey = "turboHub"

    struct AuthResponse: Codable {
        let token: String
        let expires_at: String?
        let email: String?
    }

    struct RemoteBackup {
        let summary: CloudSyncSummary?
        let updatedAt: Date?
        let hasArchive: Bool
    }

    struct DownloadResult {
        let summary: CloudSyncSummary
        let updatedAt: Date?
    }

    // MARK: Auth

    static func register(email: String, password: String) async throws -> AuthResponse {
        try await auth(path: "/api/auth/register", email: email, password: password)
    }

    static func login(email: String, password: String) async throws -> AuthResponse {
        try await auth(path: "/api/auth/login", email: email, password: password)
    }

    private static func auth(path: String, email: String, password: String) async throws -> AuthResponse {
        var request = URLRequest(url: baseURL.appendingPathComponent(path))
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["email": email, "password": password])
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else {
            throw CloudSyncFailure(message: errorMessage(data, status: status))
        }
        return try JSONDecoder().decode(AuthResponse.self, from: data)
    }

    // MARK: Remote data

    /// Fetches the whole root object (keeping other apps' keys) and extracts our namespace.
    private static func fetchRoot() async throws -> (root: [String: Any], updatedAt: Date?) {
        guard let token = CloudSyncKeychain.token else {
            throw CloudSyncFailure(message: "请先登录云同步")
        }
        var request = URLRequest(url: baseURL.appendingPathComponent("/api/data"))
        request.timeoutInterval = 25
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 {
            CloudSyncKeychain.clear()
            throw CloudSyncFailure(message: "登录已过期，请重新登录")
        }
        guard status == 200 else {
            throw CloudSyncFailure(message: errorMessage(data, status: status))
        }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return ([:], nil)
        }
        let updatedAt = (object["updated_at"] as? String).flatMap { iso.date(from: $0) }
        let root = object["data"] as? [String: Any] ?? [:]
        return (root, updatedAt)
    }

    static func fetchRemoteBackup() async throws -> RemoteBackup {
        let (root, updatedAt) = try await fetchRoot()
        guard let ns = root[namespaceKey] as? [String: Any] else {
            return RemoteBackup(summary: nil, updatedAt: updatedAt, hasArchive: false)
        }
        var summary: CloudSyncSummary?
        if let summaryData = try? JSONSerialization.data(withJSONObject: ns["summary"] ?? [:]),
           let decoded = try? JSONDecoder.cloudSync.decode(CloudSyncSummary.self, from: summaryData) {
            summary = decoded
        }
        let hasBlob = (ns["blob"] as? String)?.isEmpty == false
        return RemoteBackup(summary: summary, updatedAt: updatedAt, hasArchive: hasBlob)
    }

    static func buildArchive(rootURL: URL, includeCredentials: Bool) throws -> CloudSyncArchive {
        let fileManager = FileManager.default
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]

        let allLibraries = (try? decoder.decode([MediaLibrary].self, from: Data(contentsOf: rootURL.appendingPathComponent("libraries.json")))) ?? []
        let selectedIDs = CloudSyncScope.selectedIDs
        let libraries: [MediaLibrary]
        if CloudSyncScope.isLimited {
            let kept = allLibraries.filter { selectedIDs.contains($0.id) }
            libraries = kept.isEmpty ? allLibraries : kept
        } else {
            libraries = allLibraries
        }
        let ids = Set(libraries.map(\.id))

        var archive = CloudSyncArchive()
        var includeIDs = ids
        if !CloudSyncScope.isLimited || includeIDs.isEmpty { includeIDs = Set(allLibraries.map(\.id)) }

        archive.files["libraries.json"] = try encoder.encode(libraries)

        if let historyData = try? Data(contentsOf: rootURL.appendingPathComponent("history.json")),
           let history = try? decoder.decode([PlaybackHistoryEntry].self, from: historyData) {
            let filtered = CloudSyncScope.isLimited ? history.filter { includeIDs.contains($0.libraryID) } : history
            archive.files["history.json"] = try encoder.encode(filtered)
            archive.summary.history = filtered.count
        }
        if let favoritesData = try? Data(contentsOf: rootURL.appendingPathComponent("favorites.json")),
           favoritesData.count <= 512 * 1024 {
            archive.files["favorites.json"] = favoritesData
        }
        if let collectionsData = try? Data(contentsOf: rootURL.appendingPathComponent("collections.json")),
           collectionsData.count <= 1024 * 1024 {
            archive.files["collections.json"] = collectionsData
        }
        if let diagnosticsData = try? Data(contentsOf: rootURL.appendingPathComponent("diagnostics.json")),
           diagnosticsData.count <= 512 * 1024 {
            archive.files["diagnostics.json"] = diagnosticsData
        }

        // Sources' script bundles and profile configs: needed so restored CatPaw sources still start.
        for library in libraries where ids.contains(library.id) {
            let libDir = rootURL.appendingPathComponent("Libraries", isDirectory: true).appendingPathComponent(library.id.uuidString, isDirectory: true)
            for name in ["index.js", "index.config.js", "package.json"] {
                let url = libDir.appendingPathComponent("bundle", isDirectory: true).appendingPathComponent(name)
                if let data = try? Data(contentsOf: url), data.count <= 12 * 1024 * 1024 {
                    archive.files["Libraries/\(library.id.uuidString)/bundle/\(name)"] = data
                }
            }
            if includeCredentials {
                let profile = libDir.appendingPathComponent("profile", isDirectory: true).appendingPathComponent(SharedCredentialStore.configFileName)
                if let data = try? Data(contentsOf: profile), data.count <= 2 * 1024 * 1024 {
                    archive.files["Libraries/\(library.id.uuidString)/profile/\(SharedCredentialStore.configFileName)"] = data
                }
            }
        }

        if includeCredentials {
            let shared = SharedCredentialStore.sharedFileURL(rootURL: rootURL)
            if let data = try? Data(contentsOf: shared) {
                archive.files["SharedCredentials/\(SharedCredentialStore.configFileName)"] = data
                archive.summary.credentials = !data.isEmpty
            }
        }

        // TMDB overrides, matches, ratings, caches and the poster wall.
        let tmdbDir = rootURL.appendingPathComponent("TMDB", isDirectory: true)
        if let names = try? fileManager.contentsOfDirectory(atPath: tmdbDir.path).sorted() {
            for name in names where name.hasSuffix(".json") {
                let url = tmdbDir.appendingPathComponent(name)
                let limit = name == "cache.json" ? 1536 * 1024 : (name == "wall.json" ? 1024 * 1024 : 512 * 1024)
                if let data = try? Data(contentsOf: url), data.count <= limit {
                    archive.files["TMDB/\(name)"] = data
                    if name == "overrides.json",
                       let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                        archive.summary.posters = object.count
                    }
                }
            }
        }

        // Small app settings; keys are migrated explicitly so nothing secret leaks by accident.
        let defaults = UserDefaults.standard
        for key in ["TurboHub.activeLibraryID", "TurboHub.pinnedCloudLibraryID", HomeLayoutStore.storageKey] {
            if let value = defaults.string(forKey: key), !value.isEmpty {
                archive.settings[key] = value
            }
        }
        if let key = TMDBKeyStore.apiKey, !key.isEmpty {
            archive.settings["TMDB_API_KEY"] = key
        }

        archive.summary.libraries = libraries.count
        archive.summary.files = archive.files.count
        archive.summary.totalBytes = archive.files.values.reduce(0) { $0 + $1.count }
        let info = Bundle.main.infoDictionary ?? [:]
        let version = (info["CFBundleShortVersionString"] as? String) ?? "1.0.0"
        let build = (info["CFBundleVersion"] as? String) ?? "1"
        archive.summary.appVersion = "\(version) (\(build))"
        #if os(tvOS)
        archive.summary.device = "Apple TV"
        #else
        archive.summary.device = "iPhone / iPad"
        #endif
        return archive
    }

    static func upload(rootURL: URL, includeCredentials: Bool) async throws -> CloudSyncSummary {
        guard let token = CloudSyncKeychain.token else {
            throw CloudSyncFailure(message: "请先登录云同步")
        }
        let archive = try buildArchive(rootURL: rootURL, includeCredentials: includeCredentials)
        let encoder = JSONEncoder.cloudSync
        let archiveData = try encoder.encode(archive)
        let compressed = try (archiveData as NSData).compressed(using: .zlib) as Data
        let summaryData = try encoder.encode(archive.summary)
        let summaryObject = (try? JSONSerialization.jsonObject(with: summaryData)) ?? [:]

        // Preserve everything else stored for this account (for example the Muse backup in the root object).
        // If reading the existing root fails, stop instead of uploading an empty root that would wipe it.
        let existingRoot = try await fetchRoot().root
        var root = existingRoot
        root[namespaceKey] = [
            "v": 1,
            "format": "TurboHubSync.v1",
            "compression": "zlib+base64",
            "blob": compressed.base64EncodedString(),
            "summary": summaryObject,
            "updatedAt": iso.string(from: Date())
        ]

        var request = URLRequest(url: baseURL.appendingPathComponent("/api/data"))
        request.httpMethod = "PUT"
        request.timeoutInterval = 60
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["data": root])
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 {
            CloudSyncKeychain.clear()
            throw CloudSyncFailure(message: "登录已过期，请重新登录")
        }
        guard (200...299).contains(status) else {
            throw CloudSyncFailure(message: errorMessage(data, status: status))
        }
        return archive.summary
    }

    static func download(rootURL: URL) async throws -> DownloadResult {
        let (root, updatedAt) = try await fetchRoot()
        guard let ns = root[namespaceKey] as? [String: Any] else {
            throw CloudSyncFailure(message: "云端还没有 TurboHub 的备份，请先点「立即上传到云端」")
        }
        guard let blobText = ns["blob"] as? String,
              let compressed = Data(base64Encoded: blobText),
              let archiveData = try? (compressed as NSData).decompressed(using: .zlib) as Data,
              let archive = try? JSONDecoder.cloudSync.decode(CloudSyncArchive.self, from: archiveData) else {
            throw CloudSyncFailure(message: "云端备份无法读取或已损坏")
        }
        try apply(archive, rootURL: rootURL)
        return DownloadResult(summary: archive.summary, updatedAt: updatedAt)
    }

    private static func apply(_ archive: CloudSyncArchive, rootURL: URL) throws {
        let fileManager = FileManager.default
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        // Merge libraries/history with local unselected entries when the sync scope is limited.
        var files = archive.files
        let cloudLibraries: [MediaLibrary] = (try? decoder.decode([MediaLibrary].self, from: files["libraries.json"] ?? Data())) ?? []
        let cloudIDs = Set(cloudLibraries.map(\.id))
        if CloudSyncScope.isLimited {
            let localLibraries = (try? decoder.decode([MediaLibrary].self, from: Data(contentsOf: rootURL.appendingPathComponent("libraries.json")))) ?? []
            let localOnly = localLibraries.filter { !cloudIDs.contains($0.id) }
            let merged = localOnly + cloudLibraries
            files["libraries.json"] = try encoder.encode(merged)
            if let cloudHistoryData = files["history.json"],
               let cloudHistory = try? decoder.decode([PlaybackHistoryEntry].self, from: cloudHistoryData) {
                let localHistory = (try? decoder.decode([PlaybackHistoryEntry].self, from: Data(contentsOf: rootURL.appendingPathComponent("history.json")))) ?? []
                let localOnlyHistory = localHistory.filter { !cloudIDs.contains($0.libraryID) }
                files["history.json"] = try encoder.encode(localOnlyHistory + cloudHistory)
            }
        }

        for (path, data) in files {
            let url = rootURL.appendingPathComponent(path)
            try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        }

        let defaults = UserDefaults.standard
        for (key, value) in archive.settings {
            if key == "TMDB_API_KEY" {
                if !value.isEmpty { TMDBKeyStore.save(value) }
            } else {
                defaults.set(value, forKey: key)
            }
        }
    }

    private static func errorMessage(_ data: Data, status: Int) -> String {
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let error = object["error"] as? String, !error.isEmpty {
            return error
        }
        return "云同步失败（HTTP \(status)）"
    }
}

private extension JSONEncoder {
    static var cloudSync: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}

private extension JSONDecoder {
    static var cloudSync: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

@MainActor
@Observable
final class CloudSyncModel {
    let rootURL: URL

    var email: String?
    var expiresAt: Date?
    var summary: CloudSyncSummary?
    var cloudUpdatedAt: Date?
    var statusMessage = ""
    var isWorking = false
    var cloudSummaryText = ""
    var isLoadingSummary = false

    var includeCredentials: Bool
    var autoSyncEnabled: Bool
    var scopeRaw: String

    @ObservationIgnored private var autoSyncTask: Task<Void, Never>?
    @ObservationIgnored private var lastAutoHash: Int?
    @ObservationIgnored private var lastAutoUpload: Date?

    private static let credentialsKey = "TurboHub.cloudSync.includeCredentials"
    private static let autoKey = "TurboHub.cloudSync.auto"

    init(rootURL: URL) {
        self.rootURL = rootURL
        self.includeCredentials = UserDefaults.standard.object(forKey: Self.credentialsKey) as? Bool ?? false
        self.autoSyncEnabled = UserDefaults.standard.bool(forKey: Self.autoKey)
        self.scopeRaw = CloudSyncScope.raw
        self.email = CloudSyncKeychain.email
        self.expiresAt = CloudSyncKeychain.expiresAt
        if self.email != nil, self.expiresAt == nil {
            self.expiresAt = Self.fallbackExpiry()
        }
        if autoSyncEnabled { startAutoSync() }
    }

    var isLoggedIn: Bool { email != nil && CloudSyncKeychain.token != nil }

    var expiryText: String? {
        guard let expiresAt else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日 HH:mm"
        let text = formatter.string(from: expiresAt)
        if expiresAt <= Date() { return "登录已过期（\(text)），请退出后重新登录" }
        return "登录有效期至 \(text)，到期后需要重新登录"
    }

    var scopeSummary: String {
        if !CloudSyncScope.isLimited { return "全部来源" }
        let count = CloudSyncScope.selectedIDs.count
        return count == 0 ? "全部来源" : "已选 \(count) 个来源"
    }

    var autoSyncSummary: String {
        autoSyncEnabled ? "已开启 · 自动上传" : "未开启"
    }

    func setIncludeCredentials(_ value: Bool) {
        includeCredentials = value
        UserDefaults.standard.set(value, forKey: Self.credentialsKey)
    }

    func setAutoSync(_ value: Bool) {
        autoSyncEnabled = value
        UserDefaults.standard.set(value, forKey: Self.autoKey)
        if value { startAutoSync() } else {
            autoSyncTask?.cancel()
            autoSyncTask = nil
        }
    }

    func setScopeRaw(_ raw: String) {
        scopeRaw = raw
        UserDefaults.standard.set(raw, forKey: CloudSyncScope.storageKey)
    }

    private static func fallbackExpiry() -> Date {
        Calendar.current.date(byAdding: .day, value: 30, to: Date()) ?? Date().addingTimeInterval(30 * 86400)
    }

    private func applyAuth(_ response: TurboCloudSyncService.AuthResponse, email: String) {
        let expiry = response.expires_at.flatMap { ISO8601DateFormatter().date(from: $0) } ?? Self.fallbackExpiry()
        CloudSyncKeychain.save(token: response.token, email: response.email ?? email, expiresAt: expiry)
        self.email = response.email ?? email
        self.expiresAt = expiry
    }

    func login(email: String, password: String) async {
        await authenticate(email: email, password: password, register: false)
    }

    func register(email: String, password: String) async {
        await authenticate(email: email, password: password, register: true)
    }

    private func authenticate(email: String, password: String, register: Bool) async {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.contains("@") else { statusMessage = "请填写正确的邮箱地址"; return }
        guard password.count >= 8 else { statusMessage = "密码至少需要 8 位"; return }
        isWorking = true
        statusMessage = ""
        defer { isWorking = false }
        do {
            let response = register
                ? try await TurboCloudSyncService.register(email: trimmed, password: password)
                : try await TurboCloudSyncService.login(email: trimmed, password: password)
            applyAuth(response, email: trimmed)
            statusMessage = "登录成功，正在读取云端备份…"
            await refreshCloudSummary()
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func logout() {
        CloudSyncKeychain.clear()
        email = nil
        expiresAt = nil
        summary = nil
        cloudUpdatedAt = nil
        cloudSummaryText = ""
        statusMessage = "已退出云同步"
    }

    func refreshCloudSummary() async {
        guard isLoggedIn else { cloudSummaryText = ""; return }
        isLoadingSummary = true
        defer { isLoadingSummary = false }
        do {
            let remote = try await TurboCloudSyncService.fetchRemoteBackup()
            summary = remote.summary
            cloudUpdatedAt = remote.updatedAt
            guard remote.hasArchive, let summary = remote.summary else {
                cloudSummaryText = "云端还没有 TurboHub 的备份，点「立即上传到云端」会写入一份"
                return
            }
            let when = remote.updatedAt.map { "，" + Self.relativeText($0) + "上传" } ?? ""
            cloudSummaryText = "云端备份：\(summary.displayText)\(when)"
        } catch {
            cloudSummaryText = "读取云端备份失败：\(error.localizedDescription)"
        }
    }

    func upload() async {
        guard isLoggedIn else { statusMessage = "请先登录云同步"; return }
        isWorking = true
        statusMessage = ""
        defer { isWorking = false }
        do {
            let summary = try await TurboCloudSyncService.upload(rootURL: rootURL, includeCredentials: includeCredentials)
            self.summary = summary
            cloudUpdatedAt = Date()
            lastAutoUpload = Date()
            statusMessage = "已上传到云端（\(summary.files) 个文件，\(Self.byteText(summary.totalBytes))）"
            await refreshCloudSummary()
        } catch {
            if CloudSyncKeychain.token == nil {
                email = nil
                expiresAt = nil
            }
            statusMessage = error.localizedDescription
        }
    }

    func download() async -> Bool {
        guard isLoggedIn else { statusMessage = "请先登录云同步"; return false }
        isWorking = true
        statusMessage = ""
        defer { isWorking = false }
        do {
            let result = try await TurboCloudSyncService.download(rootURL: rootURL)
            summary = result.summary
            cloudUpdatedAt = result.updatedAt
            statusMessage = "已从云端拉取：\(result.summary.displayText)"
            return true
        } catch {
            if CloudSyncKeychain.token == nil {
                email = nil
                expiresAt = nil
            }
            statusMessage = error.localizedDescription
            return false
        }
    }

    // MARK: Auto sync (realtime toggle)

    private func startAutoSync() {
        autoSyncTask?.cancel()
        autoSyncTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                guard !Task.isCancelled, let self else { return }
                await self.autoSyncTick()
            }
        }
    }

    private func autoSyncTick() async {
        guard autoSyncEnabled, isLoggedIn, !isWorking else { return }
        let hash = Self.fingerprint(rootURL: rootURL)
        if lastAutoHash == nil {
            lastAutoHash = hash
            return
        }
        guard hash != lastAutoHash else { return }
        // At most one automatic upload every five minutes; changes in between are folded into that upload.
        if let lastAutoUpload, Date().timeIntervalSince(lastAutoUpload) < 300 { return }
        isWorking = true
        defer { isWorking = false }
        do {
            let summary = try await TurboCloudSyncService.upload(rootURL: rootURL, includeCredentials: includeCredentials)
            self.summary = summary
            lastAutoHash = hash
            lastAutoUpload = Date()
            let formatter = DateFormatter()
            formatter.dateFormat = "HH:mm"
            statusMessage = "已实时同步 \(formatter.string(from: Date()))"
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    private static func fingerprint(rootURL: URL) -> Int {
        let fm = FileManager.default
        var hash = Hasher()
        if let layout = UserDefaults.standard.string(forKey: HomeLayoutStore.storageKey) {
            hash.combine("homeLayout")
            hash.combine(layout)
        }
        let candidates = [
            rootURL.appendingPathComponent("libraries.json"),
            rootURL.appendingPathComponent("history.json"),
            rootURL.appendingPathComponent("favorites.json"),
            rootURL.appendingPathComponent("collections.json"),
            rootURL.appendingPathComponent("SharedCredentials"),
            rootURL.appendingPathComponent("TMDB"),
            rootURL.appendingPathComponent("Libraries")
        ]
        for url in candidates {
            if let attrs = try? fm.attributesOfItem(atPath: url.path) {
                hash.combine(url.lastPathComponent)
                hash.combine((attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)
                hash.combine((attrs[.size] as? NSNumber)?.intValue ?? 0)
            }
            if let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey]) {
                for case let child as URL in enumerator {
                    let ext = child.pathExtension.lowercased()
                    let name = child.lastPathComponent.lowercased()
                    guard ext == "json" || ext == "js" || name == "package.json" else { continue }
                    if let values = try? child.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]) {
                        hash.combine(child.lastPathComponent)
                        hash.combine(values.contentModificationDate?.timeIntervalSince1970 ?? 0)
                        hash.combine(values.fileSize ?? 0)
                    }
                }
            }
        }
        return hash.finalize()
    }

    private static func byteText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    private static func relativeText(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}
