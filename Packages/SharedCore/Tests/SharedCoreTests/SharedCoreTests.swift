import XCTest
@testable import SharedCore

final class SharedCoreTests: XCTestCase {

    // MARK: - Detection

    func testDetectsUserExampleAsCatPawChecksumEntry() throws {
        let url = try SourceDetector.normalizeInput("https://cat.shayin.cc.cd/vip/index.js.md5")
        let detection = try SourceDetector.detect(inputURL: url)
        guard case .catPaw(.checksumEntry(let script, let checksum, let config)) = detection else {
            return XCTFail("Expected a checksum entry")
        }
        XCTAssertEqual(script.absoluteString, "https://cat.shayin.cc.cd/vip/index.js")
        XCTAssertEqual(checksum.absoluteString, "https://cat.shayin.cc.cd/vip/index.js.md5")
        XCTAssertEqual(config.absoluteString, "https://cat.shayin.cc.cd/vip/index.config.js")
    }

    func testOpenServiceURLNormalization() throws {
        let base = try SourceDetector.normalizeInput("example.com/open")
        let detection = try SourceDetector.detect(inputURL: base)
        guard case .openService(let config, let baseURL) = detection else {
            return XCTFail("Expected Open service")
        }
        XCTAssertEqual(config.absoluteString, "https://example.com/open/config")
        XCTAssertEqual(baseURL.absoluteString, "https://example.com/open")

        let explicit = try SourceDetector.normalizeInput("http://192.168.1.20:8080/config")
        let explicitDetection = try SourceDetector.detect(inputURL: explicit)
        guard case .openService(let explicitConfig, let explicitBase) = explicitDetection else {
            return XCTFail("Expected Open service")
        }
        XCTAssertEqual(explicitConfig.absoluteString, "http://192.168.1.20:8080/config")
        XCTAssertEqual(explicitBase.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")), "http://192.168.1.20:8080")
    }

    func testNormalizeExtractsURLFromShareText() throws {
        let url = try SourceDetector.normalizeInput("看看这个源：https://cat.shayin.cc.cd/vip/index.js.md5 ，很好用")
        XCTAssertEqual(url.absoluteString, "https://cat.shayin.cc.cd/vip/index.js.md5")
    }

    func testForcedCatPawOnDirectory() throws {
        let url = try SourceDetector.normalizeInput("https://example.com/cat/vip")
        let detection = try SourceDetector.detect(inputURL: url, mode: .catPaw)
        guard case .catPaw(.checksumEntry(let script, let checksum, let config)) = detection else {
            return XCTFail("Expected checksum entry")
        }
        XCTAssertEqual(script.absoluteString, "https://example.com/cat/vip/index.js")
        XCTAssertEqual(checksum.absoluteString, "https://example.com/cat/vip/index.js.md5")
        XCTAssertEqual(config.absoluteString, "https://example.com/cat/vip/index.config.js")
    }

    func testDistZipIsAnArchive() throws {
        let url = try SourceDetector.normalizeInput("https://example.com/cat/dist.zip")
        let detection = try SourceDetector.detect(inputURL: url)
        guard case .catPaw(.archiveEntry(let archive)) = detection else {
            return XCTFail("Expected archive")
        }
        XCTAssertEqual(archive.absoluteString, "https://example.com/cat/dist.zip")
    }

    // MARK: - Config parsing

    private let catPawConfigJSON = """
    {
      "video": {"sites": [
        {"key":"nodejs_sharequark","name":"夸克|分享","type":3,"enable":true,"searchable":1,"quickSearch":1,"filterable":1,"api":"/spider/sharequark/3"},
        {"key":"nodejs_baseset","name":"配置|中心","type":3,"searchable":0,"quickSearch":0,"filterable":0,"enable":true,"api":"/spider/baseset/3"},
        {"key":"disabled","name":"停用站点","type":3,"enable":false,"api":"/spider/disabled/3"},
        {"key":"book","name":"小说","type":10,"api":"/spider/book/10"}
      ]},
      "read": {"sites": []},
      "color": []
    }
    """

    func testParsesCatPawOpenConfig() throws {
        let config = try OpenConfigParser.parseConfig(Data(catPawConfigJSON.utf8))
        XCTAssertEqual(config.videoSites.map(\.key), ["nodejs_sharequark", "nodejs_baseset"])
        XCTAssertEqual(config.allSiteCount, 4)
        XCTAssertEqual(config.videoSites.first?.api, "/spider/sharequark/3")
        XCTAssertEqual(config.videoSites.first?.searchable, true)
        XCTAssertEqual(config.videoSites.last?.searchable, false)
        XCTAssertTrue(config.videoSites.last?.isConfigCenter ?? false)
    }

    func testParsesOpenLibraryMetadataAndDirectSites() throws {
        let json = """
        {"library":{"name":"家庭片库","emoji":"🍿","logo":"https://example.com/icon.png"},
         "sites":[{"key":"a","name":"站点 A","api":"/spider/a/3"}]}
        """
        let config = try OpenConfigParser.parseConfig(Data(json.utf8))
        XCTAssertEqual(config.videoSites.count, 1)
        XCTAssertEqual(config.metadata?.name, "家庭片库")
        XCTAssertEqual(config.metadata?.emoji, "🍿")
        XCTAssertEqual(config.metadata?.iconURL, "https://example.com/icon.png")
    }

    func testHTMLInsteadOfConfigIsRejected() {
        let html = Data("<!doctype html><html><body>Not JSON</body></html>".utf8)
        XCTAssertThrowsError(try OpenConfigParser.parseConfig(html))
        XCTAssertTrue(PayloadValidator.looksLikeHTML(html))
    }

    // MARK: - Home, filters, page, detail, play

    func testParsesHomeWithBothFilterFormats() throws {
        let json = """
        {
          "class": [{"type_id":"movie","type_name":"电影"},{"type_id":2,"type_name":"剧集"}],
          "filters": {
            "movie": [
              {"key":"area","label":"地区","options":[{"value":"","label":"全部"},{"value":"cn","label":"大陆"}]},
              {"key":"year","name":"年代","init":"2024","value":[{"n":"全部","v":""},{"n":"2024","v":"2024"},{"n":2024,"v":"2024"}]}
            ],
            "missing": [{"bad":"shape"}]
          },
          "list": [{"vod_id":"m1","vod_name":"测试电影","vod_pic":"//img.example.com/a.jpg","vod_remarks":"8.8"}]
        }
        """
        let home = try OpenConfigParser.parseHome(Data(json.utf8))
        XCTAssertEqual(home.categories.map(\.id), ["movie", "2"])
        XCTAssertEqual(home.categories.last?.name, "剧集")
        let groups = try XCTUnwrap(home.filtersByCategory["movie"])
        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(groups[0].options.map(\.value), ["", "cn"])
        XCTAssertEqual(groups[1].options.map(\.value), ["", "2024"])
        XCTAssertEqual(groups[1].options.count, 2, "Duplicate option values should be dropped")
        XCTAssertNil(home.filtersByCategory["missing"])
        XCTAssertEqual(home.items.first?.poster, "https://img.example.com/a.jpg")
    }

    func testParsesPageAndPagination() throws {
        let json = """
        {"page":2,"pagecount":5,"limit":48,"total":230,"list":[{"vod_id":"x1","vod_name":"条目"}]}
        """
        let page = try OpenConfigParser.parsePage(Data(json.utf8))
        XCTAssertEqual(page.page, 2)
        XCTAssertEqual(page.pageCount, 5)
        XCTAssertEqual(page.total, 230)
        XCTAssertTrue(page.hasMore)
        XCTAssertEqual(page.items.count, 1)
    }

    func testParsesDetailLinesAndEpisodes() throws {
        let json = """
        {"list":[{
          "vod_id":"item-1","vod_name":"庆余年","vod_pic":"https://example.com/p.jpg",
          "vod_content":"<p>第一行<br>第二行 &amp; 更多</p>",
          "vod_play_from":"夸克原画$$$夸克极速$$$空线路",
          "vod_play_url":"第1集$qk1#第2集$qk2$$$第1集$qk1-fast#第2集$qk2-fast$$$"
        }]}
        """
        let detail = try OpenConfigParser.parseDetail(Data(json.utf8))
        XCTAssertEqual(detail.lines.count, 2)
        XCTAssertEqual(detail.lines[0].name, "夸克原画")
        XCTAssertEqual(detail.lines[0].episodes.map(\.episodeID), ["qk1", "qk2"])
        XCTAssertEqual(detail.lines[1].episodes.map(\.name), ["第1集", "第2集"])
        XCTAssertEqual(detail.item.content, "第一行\n第二行 & 更多")
        XCTAssertNil(detail.configCenterURL)
    }

    func testDetailFindsConfigCenterWebsiteURL() throws {
        let json = """
        {"list":[{"vod_id":"config-center","vod_name":"扫码配置","vod_content":"请打开 http://127.0.0.1:59597/website 完成登录","vod_play_from":"","vod_play_url":""}]}
        """
        let detail = try OpenConfigParser.parseDetail(Data(json.utf8))
        XCTAssertEqual(detail.configCenterURL, "http://127.0.0.1:59597/website")
        XCTAssertFalse(detail.hasPlayableLines)
    }

    func testDetailUsesFallbackForMissingFields() throws {
        let fallback = MediaItem(id: "id1", title: "原标题", poster: "https://example.com/x.jpg")
        let json = #"{"list":[{"vod_id":"id1","vod_remarks":"更新至 10 集"}]}"#
        let detail = try OpenConfigParser.parseDetail(Data(json.utf8), fallback: fallback)
        XCTAssertEqual(detail.item.title, "原标题")
        XCTAssertEqual(detail.item.poster, "https://example.com/x.jpg")
        XCTAssertEqual(detail.item.remarks, "更新至 10 集")
    }

    func testParsesPlayStringAndQualityPairs() throws {
        let single = try OpenConfigParser.parsePlay(Data(#"{"parse":0,"url":"https://cdn.example.com/a.m3u8","header":{"Referer":"https://example.com"}}"#.utf8))
        XCTAssertEqual(single.options.map(\.url), ["https://cdn.example.com/a.m3u8"])
        XCTAssertEqual(single.headers["Referer"], "https://example.com")
        XCTAssertFalse(single.isWebPage)

        let pairs = try OpenConfigParser.parsePlay(Data(#"{"parse":0,"url":["1080P","https://cdn.example.com/1080.m3u8","720P","https://cdn.example.com/720.m3u8"]}"#.utf8))
        XCTAssertEqual(pairs.options.map(\.name), ["1080P", "720P"])
        XCTAssertEqual(pairs.options.count, 2)

        let web = try OpenConfigParser.parsePlay(Data(#"{"parse":1,"url":"https://example.com/player.html?id=1"}"#.utf8))
        XCTAssertTrue(web.isWebPage)

        XCTAssertThrowsError(try OpenConfigParser.parsePlay(Data(#"{"parse":0,"url":""}"#.utf8)))
        XCTAssertThrowsError(try OpenConfigParser.parsePlay(Data("<html>error</html>".utf8)))
    }

    // MARK: - Name resolution

    func testPrefersLibraryMetadataByNameAndEmoji() {
        let metadata = LibraryMetadata(name: "家庭片库", emoji: "🍿")
        let preferred = LibraryNameResolver.resolve(manualName: "我的简称", manualEmoji: "🔥", preferMetadata: true, metadata: metadata, fallbackName: "host")
        XCTAssertEqual(preferred.name, "家庭片库")
        XCTAssertEqual(preferred.emoji, "🍿")
        XCTAssertTrue(preferred.usedLibraryMetadata)

        let manual = LibraryNameResolver.resolve(manualName: "我的简称", manualEmoji: "🔥", preferMetadata: false, metadata: metadata, fallbackName: "host")
        XCTAssertEqual(manual.name, "我的简称")
        XCTAssertEqual(manual.emoji, "🔥")

        let partial = LibraryNameResolver.resolve(manualName: nil, manualEmoji: "🔥", preferMetadata: true, metadata: LibraryMetadata(name: "片库", emoji: nil), fallbackName: "host")
        XCTAssertEqual(partial.name, "片库")
        XCTAssertEqual(partial.emoji, "🔥")

        let fallback = LibraryNameResolver.resolve(manualName: " ", manualEmoji: nil, preferMetadata: true, metadata: LibraryMetadata(), fallbackName: "example.com")
        XCTAssertEqual(fallback.name, "example.com")
        XCTAssertEqual(fallback.emoji, "🎬")
    }

    // MARK: - ZIP

    /// Builds a tiny stored ZIP archive in memory for the fixture. A deflate archive is covered by the integration test
    /// against a real CatPaw dist.zip when the network is available.
    private func makeStoredZip(files: [(name: String, data: Data)]) -> Data {
        var archive = Data()
        var central = Data()
        for file in files {
            let name = Data(file.name.utf8)
            let crc = testCRC32(file.data)
            let offset = UInt32(archive.count)
            archive.append(contentsOf: [0x50, 0x4B, 0x03, 0x04])
            archive.append(contentsOf: [20, 0, 0, 0, 0, 0, 0, 0, 0, 0]) // version, flags, method 0, time, date
            archive.appendLE(crc)
            archive.appendLE(UInt32(file.data.count))
            archive.appendLE(UInt32(file.data.count))
            archive.appendLE(UInt16(name.count))
            archive.appendLE(UInt16(0))
            archive.append(name)
            archive.append(file.data)

            central.append(contentsOf: [0x50, 0x4B, 0x01, 0x02])
            central.append(contentsOf: [20, 0, 20, 0, 0, 0, 0, 0, 0, 0, 0, 0])
            central.appendLE(crc)
            central.appendLE(UInt32(file.data.count))
            central.appendLE(UInt32(file.data.count))
            central.appendLE(UInt16(name.count))
            central.appendLE(UInt16(0))
            central.appendLE(UInt16(0))
            central.appendLE(UInt16(0))
            central.appendLE(UInt16(0))
            central.appendLE(UInt32(0))
            central.appendLE(offset)
            central.append(name)
        }
        let centralOffset = UInt32(archive.count)
        archive.append(central)
        archive.append(contentsOf: [0x50, 0x4B, 0x05, 0x06])
        archive.append(contentsOf: [0, 0, 0, 0])
        archive.appendLE(UInt16(files.count))
        archive.appendLE(UInt16(files.count))
        archive.appendLE(UInt32(central.count))
        archive.appendLE(centralOffset)
        archive.appendLE(UInt16(0))
        return archive
    }

    private func testCRC32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                crc = (crc & 1) == 1 ? (0xEDB8_8320 ^ (crc >> 1)) : (crc >> 1)
            }
        }
        return crc ^ 0xFFFF_FFFF
    }

    func testExtractsIndexJSFromStoredZip() throws {
        let script = Data(String(repeating: "console.log('ok');\n", count: 20).utf8)
        let config = Data("module.exports = { token: '' };\n".utf8)
        let zipData = makeStoredZip(files: [
            ("dist/index.js", script),
            ("dist/index.config.js", config),
            ("README.md", Data("readme".utf8))
        ])
        let zip = try ZipArchive(data: zipData)
        let scriptEntry = try XCTUnwrap(ZipArchive.pickScriptEntry(from: zip.entries))
        XCTAssertEqual(scriptEntry.name, "dist/index.js")
        let extractedScript = try zip.extract(scriptEntry)
        XCTAssertEqual(extractedScript, script)
        let configEntry = try XCTUnwrap(ZipArchive.pickConfigEntry(from: zip.entries, near: scriptEntry))
        XCTAssertEqual(configEntry.name, "dist/index.config.js")
        XCTAssertEqual(try zip.extract(configEntry), config)

        let inspection = CatPawInspector.inspectLocalArchive(data: zipData, filename: "dist.zip")
        XCTAssertNil(inspection.failure)
        XCTAssertEqual(inspection.package?.approval.origin, .localArchive)
        XCTAssertEqual(inspection.package?.approval.scriptEntryName, "dist/index.js")
        XCTAssertEqual(inspection.package?.configData, config)
    }

    func testRejectsZipWithoutIndexJS() {
        let zipData = makeStoredZip(files: [("readme.txt", Data("hello".utf8))])
        let inspection = CatPawInspector.inspectLocalArchive(data: zipData, filename: "empty.zip")
        XCTAssertNil(inspection.package)
        XCTAssertEqual(inspection.failure?.kind, .protocolViolation)
    }

    // MARK: - Repository

    func testRepositoryPersistsLibrariesHistoryAndBundles() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("TurboHubTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let repo = LibraryRepository(rootURL: root)
        let id = UUID()
        let library = MediaLibrary(id: id, kind: .catPaw, displayName: "测试源", emoji: "🐱", inputURL: "https://example.com/index.js.md5")
        try repo.saveLibraries([library])
        let loaded = repo.loadLibraries()
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded.first?.id, id)
        XCTAssertEqual(loaded.first?.displayName, "测试源")

        let script = Data("module.exports = { start() {} };".utf8)
        let config = Data("module.exports = {};".utf8)
        let urls = try repo.saveBundle(for: id, scriptData: script, configData: config)
        XCTAssertTrue(FileManager.default.fileExists(atPath: urls.scriptURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: urls.configURL?.path ?? ""))
        let bundle = try XCTUnwrap(repo.loadBundle(for: id))
        XCTAssertEqual(bundle.scriptData, script)
        XCTAssertEqual(bundle.configData, config)

        let entry = PlaybackHistoryEntry(libraryID: id, libraryName: "测试源", siteKey: "s", siteName: "站点", itemID: "1", itemTitle: "片名", lineFlag: "线路", lineName: "线路 1", episodeName: "第1集", episodeID: "e1", mediaURL: "https://example.com/a.m3u8", progressSeconds: 38, durationSeconds: 600, progressSource: "Infuse")
        try repo.saveHistory([entry])
        XCTAssertEqual(repo.loadHistory().first?.progressSeconds, 38)

        repo.removeBundle(for: id)
        XCTAssertNil(repo.loadBundle(for: id))
    }

    func testLibraryNameResolverAndHashing() {
        XCTAssertTrue(Hashing.isValidMD5("1a40d22b6b4463ea69f7aeda7d78cbe6"))
        XCTAssertFalse(Hashing.isValidMD5("1a40d22b6b4463ea69f7aeda7d78cbe"))
        XCTAssertFalse(Hashing.isValidMD5("<html>not md5</html>"))
        let md5 = Hashing.md5Hex(Data("abc".utf8))
        XCTAssertEqual(md5, "900150983cd24fb0d6963f7d28e17f72")
    }

    // MARK: - External playback URLs

    func testDecodesCatPawProxyPstStateAndPicksExtension() {
        let json = #"{"url":"https://dl-pc-zb.drive.quark.cn/abc/file.mkv?auth_key=1&token=2","headers":{"Cookie":"secret","User-Agent":"quark"},"threads":16,"chunkKB":256}"#
        let encoded = Data(json.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let proxy = "http://127.0.0.1:58191/spider/zhinan4k/3/proxy/quark/abc?pst=\(encoded)"
        XCTAssertTrue(PlaybackLinkResolver.isCatPawProxyURL(proxy))
        let state = PlaybackLinkResolver.proxyState(from: proxy)
        XCTAssertEqual(state?.url, "https://dl-pc-zb.drive.quark.cn/abc/file.mkv?auth_key=1&token=2")
        XCTAssertEqual(state?.headers["Cookie"], "secret")
        XCTAssertEqual(state?.threads, 16)
        XCTAssertEqual(state?.chunkKB, 256)
        XCTAssertEqual(PlaybackLinkResolver.suggestedExtension(url: proxy, filenameHint: "电影 - 正片", format: nil), "mkv")
        XCTAssertNil(PlaybackLinkResolver.directUpstreamURL(from: "https://cdn.example.com/a.m3u8"))
        XCTAssertEqual(
            PlaybackLinkResolver.suggestedExtension(url: "https://cdn.example.com/a.mp4", filenameHint: nil, format: "video/x-iso"),
            "iso"
        )
        XCTAssertEqual(PlaybackLinkResolver.sanitizedFilename(base: "片名 / 第 1 集", extension: "mkv"), "片名 第 1 集.mkv")
    }

    // MARK: - Episode ordering

    func testEpisodeOrderLabelsAndSorting() {
        let english = EpisodeOrderResolver.info(for: "[8.5GB]Euphoria.S01E03.Made.You.Look.2160p.mkv", index: 0)
        XCTAssertEqual(english.displayLabel, "S01E03")
        XCTAssertTrue(english.isExplicit)
        XCTAssertEqual(english.season, 1)
        XCTAssertEqual(english.episode, 3)

        XCTAssertEqual(EpisodeOrderResolver.info(for: "第3集.mkv", index: 0).displayLabel, "第 3 集")
        XCTAssertEqual(EpisodeOrderResolver.info(for: "第十二话.mp4", index: 0).displayLabel, "第 12 话")
        XCTAssertEqual(EpisodeOrderResolver.info(for: "EP05.mkv", index: 0).displayLabel, "第 5 集")
        XCTAssertEqual(EpisodeOrderResolver.info(for: "2x04.mkv", index: 0).displayLabel, "S02E04")

        let fallback = EpisodeOrderResolver.info(for: "没有编号的片段.mkv", index: 2)
        XCTAssertFalse(fallback.isExplicit)
        XCTAssertEqual(fallback.displayLabel, "第 3 集")

        let names = ["剧.S01E03.mkv", "剧.S01E01.mkv", "剧.S01E02.mkv"]
        XCTAssertEqual(EpisodeOrderResolver.orderedIndices(forNames: names), [1, 2, 0])
        XCTAssertNil(EpisodeOrderResolver.orderedIndices(forNames: ["正片.mkv", "花絮.mkv"]))
        XCTAssertNil(EpisodeOrderResolver.orderedIndices(forNames: ["剧.S01E01.mkv", "花絮.mkv"]))
    }

    // MARK: - Subtitle classification and matching

    func testSubtitleClassifierAndMatcher() {
        XCTAssertTrue(MediaFileClassifier.isSubtitleFile(name: "[39.4MB]The.Stranger.S01E02.chs.ass"))
        XCTAssertTrue(MediaFileClassifier.isSubtitleFile(name: "第3集.srt"))
        XCTAssertTrue(MediaFileClassifier.isSubtitleFile(name: "subs.srt [1.2MB]"))
        XCTAssertFalse(MediaFileClassifier.isSubtitleFile(name: "[8.2GB]The.Stranger.S01E01.2160p.mkv"))
        XCTAssertTrue(MediaFileClassifier.isSidecarFile(name: "poster.jpg"))
        XCTAssertFalse(MediaFileClassifier.isSidecarFile(name: "movie.iso"))
        XCTAssertEqual(MediaFileClassifier.sizeLabel(from: "[24.5 GB] 黑道家族.S04E01.mkv"), "24.5 GB")
        XCTAssertEqual(MediaFileClassifier.sizeLabel(from: "[39.4MB]The.Stranger.S01E02.chs.ass"), "39.4 MB")
        XCTAssertNil(MediaFileClassifier.sizeLabel(from: "no-size.mkv"))

        let videos = [
            Episode(name: "[13.6GB]The.Stranger.S01E01.2160p.mkv", episodeID: "v1"),
            Episode(name: "[39.4MB]The.Stranger.S01E02.chs.ass", episodeID: "s2a"),
            Episode(name: "[8.2GB]The.Stranger.S01E02.2160p.mkv", episodeID: "v2"),
            Episode(name: "[8.0GB]The.Stranger.S01E03.2160p.mkv", episodeID: "v3")
        ]
        let videoOnly = videos.filter { !MediaFileClassifier.isSubtitleFile(name: $0.name) }
        let subs = videos.filter { MediaFileClassifier.isSubtitleFile(name: $0.name) }
        let matched = EpisodeSubtitleMatcher.bestSubtitles(videos: videoOnly, subtitles: subs)
        XCTAssertNil(matched["v1"])
        XCTAssertEqual(matched["v2"]?.episodeID, "s2a")
        XCTAssertNil(matched["v3"])

        let multi = EpisodeSubtitleMatcher.bestSubtitles(
            videos: [Episode(name: "Show.S01E01.mkv", episodeID: "a")],
            subtitles: [
                Episode(name: "Show.S01E01.eng.srt", episodeID: "en"),
                Episode(name: "Show.S01E01.chs.ass", episodeID: "zh")
            ]
        )
        XCTAssertEqual(multi["a"]?.episodeID, "zh")
    }

    // MARK: - Real-world checks (opt-in)

    /// Runs the complete check against the user's example. The .md5 endpoint only returns 32 hex characters, so this
    /// test also asserts that the actual index.js is downloaded and its MD5 matches before the package is considered ready.
    func testLiveCatPawInspectionAgainstUserExample() async throws {
        guard ProcessInfo.processInfo.environment["TURBOHUB_LIVE_TEST"] == "1" else {
            throw XCTSkip("Set TURBOHUB_LIVE_TEST=1 to run the live subscription check")
        }
        let inspection = await CatPawInspector.inspect(rawInput: "https://cat.shayin.cc.cd/vip/index.js.md5")
        XCTAssertNil(inspection.failure, inspection.failure?.localizedSummary ?? "")
        let package = try XCTUnwrap(inspection.package)
        XCTAssertTrue(package.approval.checksumProvided)
        XCTAssertTrue(package.approval.checksumVerified)
        XCTAssertEqual(package.approval.expectedMD5, package.approval.actualMD5)
        XCTAssertGreaterThan(package.approval.scriptBytes, 1_000_000)
        XCTAssertNotNil(package.configData)
        XCTAssertTrue(inspection.steps.contains { $0.title == "下载并校验 index.js" && $0.state == .success })
        XCTAssertTrue(inspection.steps.contains { $0.title == "检查 index.config.js" && $0.state == .success })
    }

    #if os(macOS)
    /// Creates a real deflated ZIP with the system zip tool and imports it through the same code path as local upload.
    func testExtractsDeflatedZipProducedBySystemZip() throws {
        let sandbox = FileManager.default.temporaryDirectory.appendingPathComponent("TurboHubZip-\(UUID().uuidString)")
        let contentDir = sandbox.appendingPathComponent("dist")
        try FileManager.default.createDirectory(at: contentDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: sandbox) }
        let script = Data(String(repeating: "export const start = async () => '猫源';\n", count: 40).utf8)
        let config = Data("export default { token: '' };\n".utf8)
        try script.write(to: contentDir.appendingPathComponent("index.js"))
        try config.write(to: contentDir.appendingPathComponent("index.config.js"))
        let archiveURL = sandbox.appendingPathComponent("dist.zip")

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.arguments = ["-q", "-r", archiveURL.path, "dist"]
        process.currentDirectoryURL = sandbox
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)

        let zipData = try Data(contentsOf: archiveURL)
        let inspection = CatPawInspector.inspectLocalArchive(data: zipData, filename: "dist.zip")
        XCTAssertNil(inspection.failure, inspection.failure?.localizedSummary ?? "")
        let package = try XCTUnwrap(inspection.package)
        XCTAssertEqual(package.scriptData, script)
        XCTAssertEqual(package.configData, config)
        XCTAssertEqual(package.approval.scriptEntryName?.hasSuffix("dist/index.js"), true)
    }
    #endif
}

private extension Data {
    mutating func appendLE(_ value: UInt16) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
    }

    mutating func appendLE(_ value: UInt32) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8((value >> 16) & 0xFF))
        append(UInt8((value >> 24) & 0xFF))
    }
}
