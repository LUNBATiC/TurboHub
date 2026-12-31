import Foundation

/// Shares cloud-drive credentials (Quark, UC, Baidu, 115, 123, 天翼, 光鸭, 移动, 迅雷, Bili, ...) across every CatPaw
/// source. Each CatPaw bundle keeps its credentials and settings in `wexfnwconfig.json` under its profile folder;
/// this helper keeps a shared copy of the credential sections (`pan` and `siteCookie`) and merges it into every
/// library profile before that library's bundle starts.
enum SharedCredentialStore {
    static let configFileName = "wexfnwconfig.json"
    private static let credentialSections = ["pan", "siteCookie"]

    static func sharedFileURL(rootURL: URL) -> URL {
        rootURL.appendingPathComponent("SharedCredentials", isDirectory: true)
            .appendingPathComponent(configFileName)
    }

    static func profileFileURL(rootURL: URL, libraryID: UUID) -> URL {
        rootURL.appendingPathComponent("Libraries", isDirectory: true)
            .appendingPathComponent(libraryID.uuidString, isDirectory: true)
            .appendingPathComponent("profile", isDirectory: true)
            .appendingPathComponent(configFileName)
    }

    static func readDictionary(_ url: URL) -> [String: Any] {
        guard let data = try? Data(contentsOf: url),
              let object = try? JSONSerialization.jsonObject(with: data),
              let dictionary = object as? [String: Any] else {
            return [:]
        }
        return dictionary
    }

    static func writeDictionary(_ dictionary: [String: Any], to url: URL) {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONSerialization.data(withJSONObject: dictionary, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: url, options: .atomic)
        } catch {
            // Credential syncing is best-effort; a failed write must never break browsing or playback.
        }
    }

    static func credentialSubset(from config: [String: Any], includeEmpty: Bool) -> [String: Any] {
        var result: [String: Any] = [:]
        for section in credentialSections {
            guard let value = config[section] as? [String: Any] else { continue }
            let filtered = includeEmpty ? value : nonEmptySubset(value)
            if includeEmpty || !filtered.isEmpty {
                result[section] = filtered
            }
        }
        return result
    }

    private static func nonEmptySubset(_ dictionary: [String: Any]) -> [String: Any] {
        var output: [String: Any] = [:]
        for (key, value) in dictionary {
            if let nested = value as? [String: Any] {
                let filtered = nonEmptySubset(nested)
                if !filtered.isEmpty { output[key] = filtered }
            } else if let text = value as? String {
                if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { output[key] = text }
            } else if !(value is NSNull) {
                output[key] = value
            }
        }
        return output
    }

    static func deepMerge(_ target: inout [String: Any], _ source: [String: Any]) {
        for (key, value) in source {
            if let sourceDictionary = value as? [String: Any] {
                var targetDictionary = target[key] as? [String: Any] ?? [:]
                deepMerge(&targetDictionary, sourceDictionary)
                target[key] = targetDictionary
            } else {
                target[key] = value
            }
        }
    }

    /// Merges shared credentials into one library's profile config while preserving its own sites/settings.
    static func applyShared(rootURL: URL, libraryID: UUID) {
        let shared = readDictionary(sharedFileURL(rootURL: rootURL))
        guard !shared.isEmpty else { return }
        let profileURL = profileFileURL(rootURL: rootURL, libraryID: libraryID)
        var profile = readDictionary(profileURL)
        deepMerge(&profile, shared)
        writeDictionary(profile, to: profileURL)
    }

    /// On first run after this feature is added, collects credentials from all existing CatPaw profiles and
    /// propagates the combined set to every profile.
    static func migrateIfNeeded(rootURL: URL, libraries: [MediaLibrary]) {
        let fileManager = FileManager.default
        let sharedURL = sharedFileURL(rootURL: rootURL)
        if fileManager.fileExists(atPath: sharedURL.path) { return }
        let profileURLs = libraries.filter { $0.kind == .catPaw }.compactMap { library -> URL? in
            let url = profileFileURL(rootURL: rootURL, libraryID: library.id)
            return fileManager.fileExists(atPath: url.path) ? url : nil
        }.sorted { lhs, rhs in
            let left = (try? fileManager.attributesOfItem(atPath: lhs.path)[.modificationDate] as? Date) ?? .distantPast
            let right = (try? fileManager.attributesOfItem(atPath: rhs.path)[.modificationDate] as? Date) ?? .distantPast
            return left < right
        }
        var shared: [String: Any] = [:]
        for url in profileURLs {
            let subset = credentialSubset(from: readDictionary(url), includeEmpty: false)
            deepMerge(&shared, subset)
        }
        writeDictionary(shared, to: sharedURL)
        for library in libraries where library.kind == .catPaw {
            applyShared(rootURL: rootURL, libraryID: library.id)
        }
    }

    /// Reads the current credentials from a library profile, stores them in the shared copy, and applies them to all
    /// other CatPaw libraries. Empty values are kept so signing out of one provider clears it everywhere.
    static func capture(rootURL: URL, libraryID: UUID, otherLibraryIDs: [UUID]) {
        let profileURL = profileFileURL(rootURL: rootURL, libraryID: libraryID)
        guard FileManager.default.fileExists(atPath: profileURL.path) else { return }
        let subset = credentialSubset(from: readDictionary(profileURL), includeEmpty: true)
        guard !subset.isEmpty else { return }
        let sharedURL = sharedFileURL(rootURL: rootURL)
        var shared = readDictionary(sharedURL)
        deepMerge(&shared, subset)
        writeDictionary(shared, to: sharedURL)
        for otherID in otherLibraryIDs where otherID != libraryID {
            applyShared(rootURL: rootURL, libraryID: otherID)
        }
    }
}
