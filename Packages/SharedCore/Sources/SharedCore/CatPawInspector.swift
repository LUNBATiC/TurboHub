import Foundation
import CryptoKit

public enum ScriptOrigin: String, Codable, Sendable {
    case remoteChecksum
    case remoteScript
    case remoteArchive
    case localArchive
    case localScript
}

public struct ScriptApproval: Codable, Hashable, Sendable {
    public var origin: ScriptOrigin
    public var sourceURL: String?
    public var checksumURL: String?
    public var configURL: String?
    public var expectedMD5: String?
    public var actualMD5: String
    public var checksumProvided: Bool
    public var checksumVerified: Bool
    public var scriptSHA256: String
    public var configSHA256: String?
    public var scriptBytes: Int
    public var configBytes: Int?
    public var scriptEntryName: String?
    public var configEntryName: String?
    public var trustedAt: Date

    public init(
        origin: ScriptOrigin,
        sourceURL: String? = nil,
        checksumURL: String? = nil,
        configURL: String? = nil,
        expectedMD5: String? = nil,
        actualMD5: String,
        checksumProvided: Bool,
        checksumVerified: Bool,
        scriptSHA256: String,
        configSHA256: String? = nil,
        scriptBytes: Int,
        configBytes: Int? = nil,
        scriptEntryName: String? = nil,
        configEntryName: String? = nil,
        trustedAt: Date = Date()
    ) {
        self.origin = origin
        self.sourceURL = sourceURL
        self.checksumURL = checksumURL
        self.configURL = configURL
        self.expectedMD5 = expectedMD5
        self.actualMD5 = actualMD5
        self.checksumProvided = checksumProvided
        self.checksumVerified = checksumVerified
        self.scriptSHA256 = scriptSHA256
        self.configSHA256 = configSHA256
        self.scriptBytes = scriptBytes
        self.configBytes = configBytes
        self.scriptEntryName = scriptEntryName
        self.configEntryName = configEntryName
        self.trustedAt = trustedAt
    }
}

public struct CatPawPackage: Sendable {
    public var scriptData: Data
    public var configData: Data?
    public var approval: ScriptApproval

    public init(scriptData: Data, configData: Data?, approval: ScriptApproval) {
        self.scriptData = scriptData
        self.configData = configData
        self.approval = approval
    }
}

public struct CatPawInspection: Sendable {
    public var package: CatPawPackage?
    public var steps: [InspectionStep]
    public var failure: SourceFailure?
    public var normalizedInput: String
    public var planSummary: String
    public var host: String?

    public init(
        package: CatPawPackage?,
        steps: [InspectionStep],
        failure: SourceFailure?,
        normalizedInput: String,
        planSummary: String,
        host: String?
    ) {
        self.package = package
        self.steps = steps
        self.failure = failure
        self.normalizedInput = normalizedInput
        self.planSummary = planSummary
        self.host = host
    }
}

public struct OpenServiceEndpoint: Codable, Hashable, Sendable {
    public var baseURL: String
    public var configURL: String
    public var host: String

    public init(baseURL: String, configURL: String, host: String) {
        self.baseURL = baseURL
        self.configURL = configURL
        self.host = host
    }
}

public struct OpenInspection: Sendable {
    public var config: OpenConfig?
    public var endpoint: OpenServiceEndpoint?
    public var steps: [InspectionStep]
    public var failure: SourceFailure?
    public var normalizedInput: String
}

public struct LibraryIdentity: Equatable, Sendable {
    public var name: String
    public var emoji: String
    public var usedLibraryMetadata: Bool

    public init(name: String, emoji: String, usedLibraryMetadata: Bool) {
        self.name = name
        self.emoji = emoji
        self.usedLibraryMetadata = usedLibraryMetadata
    }
}

public enum LibraryNameResolver {
    /// Priority when `preferMetadata` is on: library metadata first, then the optional short name, then the host fallback.
    /// With it off, the user's short name and emoji win.
    public static func resolve(
        manualName: String?,
        manualEmoji: String?,
        preferMetadata: Bool,
        metadata: LibraryMetadata?,
        fallbackName: String,
        defaultEmoji: String = "🎬"
    ) -> LibraryIdentity {
        let libraryName = nonEmpty(metadata?.name)
        let manual = nonEmpty(manualName)
        let libraryEmoji = nonEmpty(metadata?.emoji)
        let manualEmojiValue = nonEmpty(manualEmoji)
        let fallback = nonEmpty(fallbackName) ?? "媒体库"

        let name: String
        if preferMetadata, let libraryName {
            name = libraryName
        } else {
            name = manual ?? libraryName ?? fallback
        }

        let emoji: String
        if preferMetadata, let libraryEmoji {
            emoji = libraryEmoji
        } else {
            emoji = manualEmojiValue ?? libraryEmoji ?? defaultEmoji
        }

        let usedMetadata = (preferMetadata && (libraryName != nil || libraryEmoji != nil)) ||
            (manual == nil && libraryName != nil) || (manualEmojiValue == nil && libraryEmoji != nil)
        return LibraryIdentity(name: name, emoji: emoji, usedLibraryMetadata: usedMetadata)
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

// MARK: - Digest helper

public enum Hashing {
    public static func md5Hex(_ data: Data) -> String {
        Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public static func isValidMD5(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count == 32 else { return false }
        return trimmed.allSatisfy { $0.isHexDigit }
    }
}

// MARK: - Binary downloader

struct BinaryDownloader: Sendable {
    let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 26
        configuration.timeoutIntervalForResource = 150
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.urlCache = nil
        configuration.waitsForConnectivity = false
        session = URLSession(configuration: configuration)
    }

    struct Result: Sendable {
        var status: Int
        var data: Data
        var elapsedMs: Int
        var contentType: String?
        var finalURL: URL?
    }

    func fetch(url: URL, maxBytes: Int, timeout: TimeInterval = 26, retries: Int = 2) async throws -> Result {
        if maxBytes >= 512 * 1024 {
            return try await fetchInChunks(url: url, maxBytes: maxBytes, timeout: timeout, retries: retries)
        }
        return try await fetchSingle(url: url, maxBytes: maxBytes, timeout: timeout, retries: retries, rangeHeader: nil)
    }

    /// Large scripts are downloaded with explicit Range chunks. Some CDNs stream a single large response without a
    /// Content-Length (chunked transfer), which can stall on tvOS URLSession; Range replies always carry a length,
    /// resume cleanly and report errors within a bounded timeout.
    private func fetchInChunks(url: URL, maxBytes: Int, timeout: TimeInterval, retries: Int) async throws -> Result {
        let started = Date()
        let chunkSize = 1024 * 1024
        let chunkTimeout = min(max(timeout, 12), 25)
        var combined = Data()
        var start = 0
        var contentType: String?
        var finalURL: URL?
        var sawRangeResponse = false

        while true {
            let end = start + chunkSize - 1
            let requestedLength = end - start + 1
            let result = try await fetchSingle(
                url: url,
                maxBytes: maxBytes,
                timeout: chunkTimeout,
                retries: retries,
                rangeHeader: "bytes=\(start)-\(end)"
            )
            if result.status == 200 {
                guard result.data.count <= maxBytes else {
                    throw SourceFailure(kind: .protocolViolation, title: "文件过大", message: "下载内容超过 \(ByteCountFormatter.string(fromByteCount: Int64(maxBytes), countStyle: .file)) 上限")
                }
                return Result(
                    status: 200,
                    data: result.data,
                    elapsedMs: Int(Date().timeIntervalSince(started) * 1000),
                    contentType: result.contentType,
                    finalURL: result.finalURL
                )
            }
            if result.status == 416 {
                break
            }
            guard result.status == 206 else {
                let failure = SourceFailure(
                    kind: .http,
                    title: "下载失败",
                    message: "服务器返回 HTTP \(result.status)",
                    detail: OpenConfigParser.bodyPreview(result.data),
                    status: result.status,
                    retryable: result.status >= 500
                )
                throw failure
            }
            sawRangeResponse = true
            contentType = result.contentType ?? contentType
            finalURL = result.finalURL ?? finalURL
            if result.data.isEmpty { break }
            combined.append(result.data)
            guard combined.count <= maxBytes else {
                throw SourceFailure(kind: .protocolViolation, title: "文件过大", message: "下载内容超过 \(ByteCountFormatter.string(fromByteCount: Int64(maxBytes), countStyle: .file)) 上限")
            }
            if result.data.count < requestedLength { break }
            start += result.data.count
        }

        guard sawRangeResponse else {
            throw SourceFailure(kind: .transport, title: "下载失败", message: "服务器没有返回有效内容", retryable: true)
        }
        return Result(
            status: 200,
            data: combined,
            elapsedMs: Int(Date().timeIntervalSince(started) * 1000),
            contentType: contentType,
            finalURL: finalURL
        )
    }

    private func fetchSingle(url: URL, maxBytes: Int, timeout: TimeInterval, retries: Int, rangeHeader: String?) async throws -> Result {
        var lastFailure: SourceFailure?
        for attempt in 0...retries {
            if Task.isCancelled {
                throw SourceFailure(kind: .cancelled, title: "已取消", message: "下载已取消")
            }
            if attempt > 0 {
                try? await Task.sleep(nanoseconds: UInt64(350_000_000 * attempt))
            }
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.timeoutInterval = timeout
            request.setValue("TurboHub/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
            request.setValue("*/*", forHTTPHeaderField: "Accept")
            if let rangeHeader {
                request.setValue(rangeHeader, forHTTPHeaderField: "Range")
                request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
            }
            let started = Date()
            do {
                let (data, response) = try await session.data(for: request)
                let elapsed = Int(Date().timeIntervalSince(started) * 1000)
                guard let http = response as? HTTPURLResponse else {
                    throw SourceFailure(kind: .transport, title: "网络响应无效", message: "服务器没有返回 HTTP 响应", retryable: true)
                }
                if data.count > maxBytes {
                    throw SourceFailure(kind: .protocolViolation, title: "文件过大", message: "下载内容超过 \(ByteCountFormatter.string(fromByteCount: Int64(maxBytes), countStyle: .file)) 上限")
                }
                if http.statusCode >= 500 && attempt < retries {
                    lastFailure = SourceFailure(kind: .http, title: "下载失败", message: "HTTP \(http.statusCode)", status: http.statusCode, retryable: true)
                    continue
                }
                return Result(
                    status: http.statusCode,
                    data: data,
                    elapsedMs: elapsed,
                    contentType: http.value(forHTTPHeaderField: "Content-Type"),
                    finalURL: response.url
                )
            } catch let failure as SourceFailure {
                if failure.kind == .protocolViolation || failure.kind == .invalidInput { throw failure }
                lastFailure = failure
                if attempt < retries { continue }
                throw failure
            } catch is CancellationError {
                throw SourceFailure(kind: .cancelled, title: "已取消", message: "下载已取消")
            } catch let error as URLError {
                let elapsed = Int(Date().timeIntervalSince(started) * 1000)
                let failure: SourceFailure
                switch error.code {
                case .cancelled:
                    throw SourceFailure(kind: .cancelled, title: "已取消", message: "下载已取消")
                case .timedOut:
                    failure = SourceFailure(kind: .timeout, title: "下载超时", message: "服务器在 \(Int(timeout)) 秒内没有响应", detail: "\(url.host ?? "") · \(elapsed) ms", retryable: true)
                case .cannotFindHost, .dnsLookupFailed:
                    failure = SourceFailure(kind: .transport, title: "无法解析域名", message: url.host ?? "未知主机", detail: error.localizedDescription, retryable: false)
                case .cannotConnectToHost:
                    failure = SourceFailure(kind: .transport, title: "无法连接服务器", message: "\(url.host ?? "服务器") 拒绝了连接", detail: error.localizedDescription, retryable: true)
                case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateNotYetValid:
                    failure = SourceFailure(kind: .transport, title: "HTTPS 证书校验失败", message: "为保护你的连接，TurboHub 不会跳过证书校验", detail: error.localizedDescription, retryable: false)
                default:
                    failure = SourceFailure(kind: .transport, title: "下载失败", message: error.localizedDescription, retryable: true)
                }
                lastFailure = failure
                if attempt < retries { continue }
                throw failure
            } catch {
                throw SourceFailure(kind: .transport, title: "下载失败", message: error.localizedDescription, retryable: true)
            }
        }
        throw lastFailure ?? SourceFailure(kind: .transport, title: "下载失败", message: "未知错误", retryable: true)
    }
}

enum PayloadValidator {
    static func looksLikeHTML(_ data: Data) -> Bool {
        guard let text = String(data: data.prefix(2048), encoding: .utf8) ?? String(data: data.prefix(2048), encoding: .isoLatin1) else {
            return false
        }
        let lower = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if lower.hasPrefix("<!doctype html") || lower.hasPrefix("<html") { return true }
        if lower.hasPrefix("<") && lower.contains("<head") && lower.contains("<body") { return true }
        return false
    }

    static func looksLikeJavaScript(_ data: Data) -> Bool {
        guard !data.isEmpty, !looksLikeHTML(data) else { return false }
        guard let text = String(data: data.prefix(4096), encoding: .utf8) ?? String(data: data.prefix(4096), encoding: .isoLatin1) else {
            return true
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{") {
            // A plain JSON error body is not a script.
            if let json = try? JSONValue.parse(data.prefix(64 * 1024)), json.object?["error"] != nil || json.object?["message"] != nil {
                return false
            }
        }
        return true
    }

    static func byteString(_ count: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(count), countStyle: .file)
    }
}

// MARK: - Remote CatPaw inspection

public enum CatPawInspector {

    public static func inspect(rawInput: String) async -> CatPawInspection {
        let normalized: URL
        do {
            normalized = try SourceDetector.normalizeInput(rawInput)
        } catch {
            let step = InspectionStep.failure("识别入口", detail: "请输入有效的 http 或 https 地址")
            return CatPawInspection(
                package: nil,
                steps: [step],
                failure: .invalidInput("请输入有效的 http 或 https 地址"),
                normalizedInput: rawInput,
                planSummary: "无法识别",
                host: nil
            )
        }

        let detection: SourceDetection
        do {
            detection = try SourceDetector.detect(inputURL: normalized, mode: .catPaw)
        } catch {
            let step = InspectionStep.failure("识别入口", detail: "不支持的地址格式")
            return CatPawInspection(
                package: nil,
                steps: [step],
                failure: .invalidInput("不支持的地址格式"),
                normalizedInput: normalized.absoluteString,
                planSummary: "无法识别",
                host: normalized.host
            )
        }

        guard case .catPaw(let plan) = detection else {
            return CatPawInspection(package: nil, steps: [.failure("识别入口")], failure: .invalidInput("不是 CatPaw 入口"), normalizedInput: normalized.absoluteString, planSummary: "无法识别", host: normalized.host)
        }

        let downloader = BinaryDownloader()
        switch plan {
        case .checksumEntry(let scriptURL, let checksumURL, let configURL):
            return await inspectRemoteScript(
                plan: plan,
                scriptURL: scriptURL,
                checksumURL: checksumURL,
                requiresChecksum: true,
                configURL: configURL,
                downloader: downloader,
                host: normalized.host
            )
        case .scriptEntry(let scriptURL, let checksumURL, let configURL):
            return await inspectRemoteScript(
                plan: plan,
                scriptURL: scriptURL,
                checksumURL: checksumURL,
                requiresChecksum: false,
                configURL: configURL,
                downloader: downloader,
                host: normalized.host
            )
        case .archiveEntry(let archiveURL):
            return await inspectRemoteArchive(plan: plan, archiveURL: archiveURL, downloader: downloader, host: normalized.host)
        }
    }

    private static func inspectRemoteScript(
        plan: CatPawPlan,
        scriptURL: URL,
        checksumURL: URL?,
        requiresChecksum: Bool,
        configURL: URL?,
        downloader: BinaryDownloader,
        host: String?
    ) async -> CatPawInspection {
        var steps: [InspectionStep] = []
        let planSummary: String
        if case .checksumEntry = plan {
            planSummary = "CatPaw 校验入口 · \(checksumURL?.lastPathComponent ?? "index.js.md5")"
        } else {
            planSummary = "CatPaw 脚本 · \(scriptURL.lastPathComponent)"
        }
        steps.append(.success("识别入口", detail: planSummary, durationMs: nil))

        // 1. Checksum (the 32 hex characters are only the MD5 of index.js, not a media list).
        var expectedMD5: String?
        var checksumProvided = false
        if let checksumURL {
            let started = Date()
            do {
                let result = try await downloader.fetch(url: checksumURL, maxBytes: 4096, timeout: 20, retries: requiresChecksum ? 2 : 1)
                let elapsed = Int(Date().timeIntervalSince(started) * 1000)
                if result.status == 200 {
                    let text = String(data: result.data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    if Hashing.isValidMD5(text) {
                        expectedMD5 = text.lowercased()
                        checksumProvided = true
                        steps.append(.success("读取校验值", detail: "\(expectedMD5!)（32 位十六进制 MD5，仅用于校验 index.js）", durationMs: elapsed))
                    } else if requiresChecksum {
                        let failure = SourceFailure.protocolViolation(
                            "校验入口返回的不是 32 位十六进制 MD5",
                            detail: "实际内容：\(OpenConfigParser.bodyPreview(result.data, limit: 120))"
                        )
                        steps.append(.failure("读取校验值", detail: "返回内容不是 32 位十六进制 MD5，可能是错误页面或不是 .md5 入口", durationMs: elapsed))
                        return CatPawInspection(package: nil, steps: steps, failure: failure, normalizedInput: checksumURL.absoluteString, planSummary: planSummary, host: host)
                    } else {
                        steps.append(.warning("读取校验值", detail: "校验地址没有返回 MD5，已忽略并继续校验脚本本身", durationMs: elapsed))
                    }
                } else if result.status == 404 {
                    if requiresChecksum {
                        let failure = SourceFailure(kind: .http, title: "校验值不存在", message: "服务器上找不到 MD5 文件", status: 404, retryable: false)
                        steps.append(.failure("读取校验值", detail: "HTTP 404 · 找不到 \(checksumURL.path)", durationMs: elapsed))
                        return CatPawInspection(package: nil, steps: steps, failure: failure, normalizedInput: checksumURL.absoluteString, planSummary: planSummary, host: host)
                    } else {
                        steps.append(.skipped("读取校验值", detail: "未提供可选的 .md5 文件，将记录脚本 SHA-256 指纹"))
                    }
                } else if requiresChecksum {
                    let failure = SourceFailure(kind: .http, title: "读取校验值失败", message: "服务器返回 HTTP \(result.status)", detail: OpenConfigParser.bodyPreview(result.data), status: result.status, retryable: result.status >= 500)
                    steps.append(.failure("读取校验值", detail: "HTTP \(result.status)", durationMs: elapsed))
                    return CatPawInspection(package: nil, steps: steps, failure: failure, normalizedInput: checksumURL.absoluteString, planSummary: planSummary, host: host)
                } else {
                    steps.append(.warning("读取校验值", detail: "HTTP \(result.status)，已忽略并继续校验脚本本身", durationMs: elapsed))
                }
            } catch let failure as SourceFailure {
                let elapsed = Int(Date().timeIntervalSince(started) * 1000)
                if requiresChecksum {
                    steps.append(.failure("读取校验值", detail: failure.localizedSummary, durationMs: elapsed))
                    return CatPawInspection(package: nil, steps: steps, failure: failure, normalizedInput: checksumURL.absoluteString, planSummary: planSummary, host: host)
                } else {
                    steps.append(.warning("读取校验值", detail: "可选的校验值读取失败：\(failure.message)", durationMs: elapsed))
                }
            } catch {
                if requiresChecksum {
                    steps.append(.failure("读取校验值", detail: error.readableMessage))
                    return CatPawInspection(package: nil, steps: steps, failure: SourceFailure(kind: .transport, title: "读取校验值失败", message: error.readableMessage), normalizedInput: checksumURL.absoluteString, planSummary: planSummary, host: host)
                }
            }
        } else {
            steps.append(.skipped("读取校验值", detail: "该入口没有校验文件，将记录脚本 SHA-256 指纹"))
        }

        // 2. Download index.js and verify its digest.
        let scriptStarted = Date()
        let scriptResult: BinaryDownloader.Result
        do {
            scriptResult = try await downloader.fetch(url: scriptURL, maxBytes: 30 * 1024 * 1024, timeout: 35, retries: 2)
        } catch let failure as SourceFailure {
            let elapsed = Int(Date().timeIntervalSince(scriptStarted) * 1000)
            steps.append(.failure("下载 index.js", detail: failure.localizedSummary, durationMs: elapsed))
            return CatPawInspection(package: nil, steps: steps, failure: failure, normalizedInput: scriptURL.absoluteString, planSummary: planSummary, host: host)
        } catch {
            steps.append(.failure("下载 index.js", detail: error.readableMessage))
            return CatPawInspection(package: nil, steps: steps, failure: SourceFailure(kind: .transport, title: "下载失败", message: error.readableMessage), normalizedInput: scriptURL.absoluteString, planSummary: planSummary, host: host)
        }
        let scriptElapsed = Int(Date().timeIntervalSince(scriptStarted) * 1000)
        guard scriptResult.status == 200 else {
            let failure = SourceFailure(kind: .http, title: "下载 index.js 失败", message: "服务器返回 HTTP \(scriptResult.status)", detail: OpenConfigParser.bodyPreview(scriptResult.data), status: scriptResult.status, retryable: scriptResult.status >= 500)
            steps.append(.failure("下载 index.js", detail: "HTTP \(scriptResult.status) · \(PayloadValidator.byteString(scriptResult.data.count))", durationMs: scriptElapsed))
            return CatPawInspection(package: nil, steps: steps, failure: failure, normalizedInput: scriptURL.absoluteString, planSummary: planSummary, host: host)
        }
        let scriptData = scriptResult.data
        guard PayloadValidator.looksLikeJavaScript(scriptData) else {
            let failure = SourceFailure.protocolViolation("下载到的 index.js 不是 JavaScript，而是网页或错误内容", detail: OpenConfigParser.bodyPreview(scriptData))
            steps.append(.failure("下载 index.js", detail: "响应像是网页或错误内容，地址可能已失效", durationMs: scriptElapsed))
            return CatPawInspection(package: nil, steps: steps, failure: failure, normalizedInput: scriptURL.absoluteString, planSummary: planSummary, host: host)
        }
        guard scriptData.count >= 32 else {
            let failure = SourceFailure.protocolViolation("index.js 内容过短，明显不是完整脚本", detail: "\(scriptData.count) 字节")
            steps.append(.failure("下载 index.js", detail: "仅 \(scriptData.count) 字节", durationMs: scriptElapsed))
            return CatPawInspection(package: nil, steps: steps, failure: failure, normalizedInput: scriptURL.absoluteString, planSummary: planSummary, host: host)
        }

        let actualMD5 = Hashing.md5Hex(scriptData)
        if let expectedMD5, actualMD5 != expectedMD5 {
            let failure = SourceFailure.protocolViolation(
                "index.js 的 MD5 与校验文件不一致",
                detail: "远端校验值：\(expectedMD5)\n实际 MD5：\(actualMD5)"
            )
            steps.append(.failure("校验 index.js", detail: "MD5 不一致：远端 \(expectedMD5.prefix(8))… / 实际 \(actualMD5.prefix(8))… · 已下载 \(PayloadValidator.byteString(scriptData.count))", durationMs: scriptElapsed))
            return CatPawInspection(package: nil, steps: steps, failure: failure, normalizedInput: scriptURL.absoluteString, planSummary: planSummary, host: host)
        }

        let checksumVerified = expectedMD5 != nil && actualMD5 == expectedMD5
        let scriptDetail: String
        if checksumVerified {
            scriptDetail = "\(PayloadValidator.byteString(scriptData.count)) · MD5 一致（\(actualMD5)）"
        } else if checksumProvided {
            scriptDetail = "\(PayloadValidator.byteString(scriptData.count)) · MD5 一致（\(actualMD5)）"
        } else {
            scriptDetail = "\(PayloadValidator.byteString(scriptData.count)) · 未提供 MD5，已计算 SHA-256 指纹"
        }
        steps.append(.success("下载并校验 index.js", detail: scriptDetail, durationMs: scriptElapsed))

        // 3. Optional index.config.js.
        var configData: Data?
        var configName: String?
        var configElapsed: Int?
        if let configURL {
            let started = Date()
            do {
                let result = try await downloader.fetch(url: configURL, maxBytes: 3 * 1024 * 1024, timeout: 22, retries: 1)
                configElapsed = Int(Date().timeIntervalSince(started) * 1000)
                if result.status == 200 {
                    if PayloadValidator.looksLikeJavaScript(result.data), !result.data.isEmpty {
                        configData = result.data
                        configName = configURL.lastPathComponent
                        steps.append(.success("检查 index.config.js", detail: "\(PayloadValidator.byteString(result.data.count)) · 可选配置已获取", durationMs: configElapsed))
                    } else if PayloadValidator.looksLikeHTML(result.data) {
                        steps.append(.warning("检查 index.config.js", detail: "返回了网页而不是脚本，已忽略可选配置", durationMs: configElapsed))
                    } else {
                        steps.append(.warning("检查 index.config.js", detail: "内容为空，已忽略可选配置", durationMs: configElapsed))
                    }
                } else if result.status == 404 {
                    steps.append(.skipped("检查 index.config.js", detail: "源站没有提供可选配置"))
                } else {
                    steps.append(.warning("检查 index.config.js", detail: "HTTP \(result.status)，将不加载可选配置", durationMs: configElapsed))
                }
            } catch let failure as SourceFailure {
                configElapsed = Int(Date().timeIntervalSince(started) * 1000)
                steps.append(.warning("检查 index.config.js", detail: "可选配置下载失败：\(failure.message)", durationMs: configElapsed))
            } catch {
                steps.append(.warning("检查 index.config.js", detail: "可选配置下载失败：\(error.readableMessage)"))
            }
        }

        let approval = ScriptApproval(
            origin: (expectedMD5 != nil || requiresChecksum) ? .remoteChecksum : .remoteScript,
            sourceURL: scriptURL.absoluteString,
            checksumURL: (checksumProvided || requiresChecksum) ? checksumURL?.absoluteString : nil,
            configURL: configURL?.absoluteString,
            expectedMD5: expectedMD5,
            actualMD5: actualMD5,
            checksumProvided: checksumProvided,
            checksumVerified: checksumVerified,
            scriptSHA256: Hashing.sha256Hex(scriptData),
            configSHA256: configData.map(Hashing.sha256Hex),
            scriptBytes: scriptData.count,
            configBytes: configData?.count,
            scriptEntryName: "index.js",
            configEntryName: configName,
            trustedAt: Date()
        )
        let package = CatPawPackage(scriptData: scriptData, configData: configData, approval: approval)
        return CatPawInspection(
            package: package,
            steps: steps,
            failure: nil,
            normalizedInput: scriptURL.absoluteString,
            planSummary: planSummary,
            host: host
        )
    }

    private static func inspectRemoteArchive(
        plan: CatPawPlan,
        archiveURL: URL,
        downloader: BinaryDownloader,
        host: String?
    ) async -> CatPawInspection {
        var steps: [InspectionStep] = []
        let planSummary = "CatPaw 分发包 · \(archiveURL.lastPathComponent)"
        steps.append(.success("识别入口", detail: planSummary))

        let started = Date()
        let result: BinaryDownloader.Result
        do {
            result = try await downloader.fetch(url: archiveURL, maxBytes: 30 * 1024 * 1024, timeout: 38, retries: 2)
        } catch let failure as SourceFailure {
            steps.append(.failure("下载 \(archiveURL.lastPathComponent)", detail: failure.localizedSummary, durationMs: Int(Date().timeIntervalSince(started) * 1000)))
            return CatPawInspection(package: nil, steps: steps, failure: failure, normalizedInput: archiveURL.absoluteString, planSummary: planSummary, host: host)
        } catch {
            steps.append(.failure("下载 \(archiveURL.lastPathComponent)", detail: error.readableMessage))
            return CatPawInspection(package: nil, steps: steps, failure: SourceFailure(kind: .transport, title: "下载失败", message: error.readableMessage), normalizedInput: archiveURL.absoluteString, planSummary: planSummary, host: host)
        }
        let elapsed = Int(Date().timeIntervalSince(started) * 1000)
        guard result.status == 200 else {
            let failure = SourceFailure(kind: .http, title: "下载分发包失败", message: "服务器返回 HTTP \(result.status)", detail: OpenConfigParser.bodyPreview(result.data), status: result.status, retryable: result.status >= 500)
            steps.append(.failure("下载 \(archiveURL.lastPathComponent)", detail: "HTTP \(result.status)", durationMs: elapsed))
            return CatPawInspection(package: nil, steps: steps, failure: failure, normalizedInput: archiveURL.absoluteString, planSummary: planSummary, host: host)
        }
        if result.data.count >= 4, Array(result.data.prefix(2)) == [0x50, 0x4B] {
            steps.append(.success("下载 \(archiveURL.lastPathComponent)", detail: "\(PayloadValidator.byteString(result.data.count)) · ZIP 格式", durationMs: elapsed))
        } else {
            let failure = SourceFailure.protocolViolation("下载到的不是 ZIP 压缩包", detail: OpenConfigParser.bodyPreview(result.data))
            steps.append(.failure("检查压缩包", detail: "文件头不是 ZIP（PK），可能是错误页面", durationMs: elapsed))
            return CatPawInspection(package: nil, steps: steps, failure: failure, normalizedInput: archiveURL.absoluteString, planSummary: planSummary, host: host)
        }

        return inspectArchiveData(
            result.data,
            steps: steps,
            origin: .remoteArchive,
            sourceURL: archiveURL.absoluteString,
            checksumURL: nil,
            configURL: nil,
            normalizedInput: archiveURL.absoluteString,
            planSummary: planSummary,
            host: host
        )
    }

    // MARK: - Local imports

    public static func inspectLocalArchive(data: Data, filename: String) -> CatPawInspection {
        var steps: [InspectionStep] = [.success("读取本地压缩包", detail: "\(filename) · \(PayloadValidator.byteString(data.count))")]
        let host = filename
        guard data.count >= 4, Array(data.prefix(2)) == [0x50, 0x4B] else {
            let failure = SourceFailure.protocolViolation("所选文件不是 ZIP 压缩包", detail: "请选择 CatPaw dist.zip 或包含 index.js 的压缩包")
            steps.append(.failure("检查压缩包", detail: "文件头不是 ZIP（PK）"))
            return CatPawInspection(package: nil, steps: steps, failure: failure, normalizedInput: filename, planSummary: "本地压缩包 · \(filename)", host: host)
        }
        return inspectArchiveData(
            data,
            steps: steps,
            origin: .localArchive,
            sourceURL: nil,
            checksumURL: nil,
            configURL: nil,
            normalizedInput: filename,
            planSummary: "本地压缩包 · \(filename)",
            host: host
        )
    }

    public static func inspectLocalScript(scriptData: Data, configData: Data?, filename: String) -> CatPawInspection {
        var steps: [InspectionStep] = []
        let planSummary = "本地脚本 · \(filename)"
        steps.append(.success("读取本地脚本", detail: "\(filename) · \(PayloadValidator.byteString(scriptData.count))"))
        guard PayloadValidator.looksLikeJavaScript(scriptData), scriptData.count >= 32 else {
            let failure = SourceFailure.protocolViolation("所选文件不是有效的 JavaScript 脚本", detail: "脚本为空、过短，或内容像网页")
            steps.append(.failure("检查脚本", detail: "不是有效的 JavaScript"))
            return CatPawInspection(package: nil, steps: steps, failure: failure, normalizedInput: filename, planSummary: planSummary, host: filename)
        }
        let actualMD5 = Hashing.md5Hex(scriptData)
        let config = configData.flatMap { PayloadValidator.looksLikeJavaScript($0) && !$0.isEmpty ? $0 : nil }
        steps.append(.success("检查 index.js", detail: "\(PayloadValidator.byteString(scriptData.count)) · 已计算 SHA-256 指纹"))
        if config != nil {
            steps.append(.success("检查 index.config.js", detail: "\(PayloadValidator.byteString(config?.count ?? 0)) · 可选配置已读取"))
        } else {
            steps.append(.skipped("检查 index.config.js", detail: "未同时提供可选配置"))
        }
        let approval = ScriptApproval(
            origin: .localScript,
            actualMD5: actualMD5,
            checksumProvided: false,
            checksumVerified: false,
            scriptSHA256: Hashing.sha256Hex(scriptData),
            configSHA256: config.map(Hashing.sha256Hex),
            scriptBytes: scriptData.count,
            configBytes: config?.count,
            scriptEntryName: filename,
            configEntryName: config == nil ? nil : "index.config.js",
            trustedAt: Date()
        )
        return CatPawInspection(
            package: CatPawPackage(scriptData: scriptData, configData: config, approval: approval),
            steps: steps,
            failure: nil,
            normalizedInput: filename,
            planSummary: planSummary,
            host: filename
        )
    }

    private static func inspectArchiveData(
        _ data: Data,
        steps initialSteps: [InspectionStep],
        origin: ScriptOrigin,
        sourceURL: String?,
        checksumURL: String?,
        configURL: String?,
        normalizedInput: String,
        planSummary: String,
        host: String?
    ) -> CatPawInspection {
        var steps = initialSteps
        let archive: ZipArchive
        do {
            archive = try ZipArchive(data: data)
        } catch {
            let failure = SourceFailure.protocolViolation("无法读取 ZIP 压缩包", detail: error.localizedDescription)
            steps.append(.failure("解析压缩包", detail: error.localizedDescription))
            return CatPawInspection(package: nil, steps: steps, failure: failure, normalizedInput: normalizedInput, planSummary: planSummary, host: host)
        }

        guard let scriptEntry = ZipArchive.pickScriptEntry(from: archive.entries) else {
            let names = archive.entries.prefix(8).map(\.name).joined(separator: "、")
            let failure = SourceFailure.protocolViolation("压缩包里没有找到 index.js", detail: "包内文件：\(names.isEmpty ? "（空）" : names)")
            steps.append(.failure("定位 index.js", detail: "包内没有名为 index.js 的脚本"))
            return CatPawInspection(package: nil, steps: steps, failure: failure, normalizedInput: normalizedInput, planSummary: planSummary, host: host)
        }

        let scriptData: Data
        do {
            scriptData = try archive.extract(scriptEntry)
        } catch {
            let failure = SourceFailure.protocolViolation("无法解压 index.js", detail: error.localizedDescription)
            steps.append(.failure("解压 index.js", detail: error.localizedDescription))
            return CatPawInspection(package: nil, steps: steps, failure: failure, normalizedInput: normalizedInput, planSummary: planSummary, host: host)
        }
        guard PayloadValidator.looksLikeJavaScript(scriptData), scriptData.count >= 32 else {
            let failure = SourceFailure.protocolViolation("压缩包里的 index.js 不是有效的 JavaScript", detail: OpenConfigParser.bodyPreview(scriptData))
            steps.append(.failure("检查 index.js", detail: "内容为空、过短或像网页"))
            return CatPawInspection(package: nil, steps: steps, failure: failure, normalizedInput: normalizedInput, planSummary: planSummary, host: host)
        }
        steps.append(.success("解压并检查 index.js", detail: "\(scriptEntry.name) · \(PayloadValidator.byteString(scriptData.count)) · 尚未运行"))

        var configData: Data?
        var configEntryName: String?
        if let configEntry = ZipArchive.pickConfigEntry(from: archive.entries, near: scriptEntry) {
            if let extracted = try? archive.extract(configEntry), PayloadValidator.looksLikeJavaScript(extracted), !extracted.isEmpty {
                configData = extracted
                configEntryName = configEntry.name
                steps.append(.success("检查 index.config.js", detail: "\(configEntry.name) · \(PayloadValidator.byteString(extracted.count))"))
            } else {
                steps.append(.warning("检查 index.config.js", detail: "包内的配置文件无法读取，已忽略"))
            }
        } else {
            steps.append(.skipped("检查 index.config.js", detail: "压缩包内没有可选配置"))
        }

        let actualMD5 = Hashing.md5Hex(scriptData)
        let approval = ScriptApproval(
            origin: origin,
            sourceURL: sourceURL,
            checksumURL: checksumURL,
            configURL: configURL,
            expectedMD5: nil,
            actualMD5: actualMD5,
            checksumProvided: false,
            checksumVerified: false,
            scriptSHA256: Hashing.sha256Hex(scriptData),
            configSHA256: configData.map(Hashing.sha256Hex),
            scriptBytes: scriptData.count,
            configBytes: configData?.count,
            scriptEntryName: scriptEntry.name,
            configEntryName: configEntryName,
            trustedAt: Date()
        )
        return CatPawInspection(
            package: CatPawPackage(scriptData: scriptData, configData: configData, approval: approval),
            steps: steps,
            failure: nil,
            normalizedInput: normalizedInput,
            planSummary: planSummary,
            host: host
        )
    }
}

// MARK: - Open service inspection

public enum OpenServiceInspector {

    public static func inspect(rawInput: String, forcedOpenMode: Bool = false) async -> OpenInspection {
        let normalized: URL
        do {
            normalized = try SourceDetector.normalizeInput(rawInput)
        } catch {
            return OpenInspection(
                config: nil,
                endpoint: nil,
                steps: [.failure("识别入口", detail: "请输入有效的 http 或 https 地址")],
                failure: .invalidInput("请输入有效的 http 或 https 地址"),
                normalizedInput: rawInput
            )
        }

        let detection: SourceDetection
        do {
            detection = try SourceDetector.detect(inputURL: normalized, mode: .openService)
        } catch {
            return OpenInspection(config: nil, endpoint: nil, steps: [.failure("识别入口", detail: "不支持的地址格式")], failure: .invalidInput("不支持的地址格式"), normalizedInput: normalized.absoluteString)
        }
        guard case .openService(let configURL, let baseURL) = detection else {
            return OpenInspection(config: nil, endpoint: nil, steps: [.failure("识别入口")], failure: .invalidInput("不是 Open 服务地址"), normalizedInput: normalized.absoluteString)
        }

        var steps: [InspectionStep] = [.success("识别入口", detail: "Open 服务 · \(configURL.absoluteString)")]
        let transport = URLSessionTransport(baseURL: baseURL, configURL: configURL)
        let started = Date()
        let response: TransportResponse
        do {
            response = try await transport.send(SourceCall(method: "GET", path: "/config", timeout: 25, retries: 2))
        } catch let failure as SourceFailure {
            let elapsed = Int(Date().timeIntervalSince(started) * 1000)
            steps.append(.failure("请求 /config", detail: "\(failure.localizedSummary) · \(elapsed) ms", durationMs: elapsed))
            return OpenInspection(config: nil, endpoint: nil, steps: steps, failure: failure, normalizedInput: normalized.absoluteString)
        } catch {
            steps.append(.failure("请求 /config", detail: error.readableMessage))
            return OpenInspection(config: nil, endpoint: nil, steps: steps, failure: SourceFailure(kind: .transport, title: "请求失败", message: error.readableMessage), normalizedInput: normalized.absoluteString)
        }
        let elapsed = response.elapsedMs
        guard response.status == 200 else {
            let preview = OpenConfigParser.bodyPreview(response.data)
            let message: String
            switch response.status {
            case 404: message = "该地址没有提供 /config（HTTP 404）。请确认它是 Open 服务，而不是 CatPaw 的 .js / .md5 脚本入口"
            case 401, 403: message = "Open 服务拒绝了请求（HTTP \(response.status)），可能需要访问令牌或登录"
            default: message = "Open 服务返回 HTTP \(response.status)"
            }
            let failure = SourceFailure(
                kind: .http,
                title: "读取 /config 失败",
                message: message,
                detail: "GET \(configURL.absoluteString)\nHTTP \(response.status) · \(elapsed) ms\n\(preview)",
                status: response.status,
                retryable: response.status >= 500 || response.status == 429
            )
            steps.append(.failure("请求 /config", detail: "HTTP \(response.status) · \(elapsed) ms", durationMs: elapsed))
            return OpenInspection(config: nil, endpoint: nil, steps: steps, failure: failure, normalizedInput: normalized.absoluteString)
        }
        if PayloadValidator.looksLikeHTML(response.data) {
            let failure = SourceFailure.protocolViolation(
                "该地址返回的是网页，不是 Open 服务的 JSON /config",
                detail: "如果这是 CatPaw 的 index.js / index.js.md5，请把接入方式切换为 CatPaw 订阅"
            )
            steps.append(.failure("请求 /config", detail: "HTTP 200，但内容是 HTML 网页", durationMs: elapsed))
            return OpenInspection(config: nil, endpoint: nil, steps: steps, failure: failure, normalizedInput: normalized.absoluteString)
        }
        steps.append(.success("请求 /config", detail: "HTTP 200 · \(elapsed) ms · \(PayloadValidator.byteString(response.data.count))", durationMs: elapsed))

        let config: OpenConfig
        do {
            config = try OpenConfigParser.parseConfig(response.data)
        } catch let failure as SourceFailure {
            steps.append(.failure("解析站点列表", detail: failure.message))
            return OpenInspection(config: nil, endpoint: nil, steps: steps, failure: failure, normalizedInput: normalized.absoluteString)
        } catch {
            steps.append(.failure("解析站点列表", detail: error.readableMessage))
            return OpenInspection(config: nil, endpoint: nil, steps: steps, failure: .decoding(error.readableMessage), normalizedInput: normalized.absoluteString)
        }

        guard !config.videoSites.isEmpty else {
            let failure = SourceFailure.protocolViolation(
                "配置已读取，但没有可用的视频站点",
                detail: "共发现 \(config.allSiteCount) 个条目，其中 0 个是可播放的视频站点。请确认该服务返回了 video.sites，或稍后重试。"
            )
            steps.append(.failure("解析站点列表", detail: "0 个视频站点（总条目 \(config.allSiteCount)）"))
            return OpenInspection(config: nil, endpoint: nil, steps: steps, failure: failure, normalizedInput: normalized.absoluteString)
        }
        steps.append(.success("解析站点列表", detail: "\(config.videoSites.count) 个视频站点 · 共 \(config.allSiteCount) 个条目（含其他分区）"))

        if let metadata = config.metadata, !metadata.isEmpty {
            var parts: [String] = []
            if let name = metadata.name, !name.isEmpty { parts.append(name) }
            if let emoji = metadata.emoji, !emoji.isEmpty { parts.append(emoji) }
            if !parts.isEmpty {
                steps.append(.success("读取媒体库元数据", detail: "发现 \(parts.joined(separator: " "))，开启“优先媒体库元数据”时会优先采用"))
            } else if metadata.iconURL != nil {
                steps.append(.success("读取媒体库元数据", detail: "发现媒体库图标地址"))
            }
        } else {
            steps.append(.skipped("读取媒体库元数据", detail: "配置里没有媒体库名称或图标，将使用你填写的简称"))
        }

        let endpoint = OpenServiceEndpoint(
            baseURL: baseURL.absoluteString,
            configURL: configURL.absoluteString,
            host: configURL.host ?? normalized.host ?? "Open"
        )
        return OpenInspection(config: config, endpoint: endpoint, steps: steps, failure: nil, normalizedInput: normalized.absoluteString)
    }
}
