import SwiftUI
import UIKit

struct DetailPlayTarget: Identifiable {
    let id = UUID()
    let line: PlayLine
    let episode: Episode
    let item: MediaItem
}

struct DetailView: View {
    let route: MediaRoute

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var detail: MediaDetail?
    @State private var isLoading = true
    @State private var error: SourceFailure?
    @State private var selectedLineIndex = 0
    @State private var synopsisExpanded = false
    @State private var playTarget: DetailPlayTarget?
    @State private var shareItems: [Any] = []
    @State private var showShare = false
    @State private var didLoad = false

    private var session: ActiveSession? { app.session }
    private var site: OpenSite? {
        session?.sites.first { $0.key == route.siteKey } ?? session?.selectedSite
    }
    private var currentItem: MediaItem { detail?.item ?? route.item }
    private var lines: [PlayLine] { detail?.lines ?? [] }
    private var currentLine: PlayLine? {
        guard !lines.isEmpty else { return nil }
        return lines[min(max(selectedLineIndex, 0), lines.count - 1)]
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                AmbientBackground(style: .detail)
                    .ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        hero(height: heroHeight(proxy))
                        VStack(alignment: .leading, spacing: 15) {
                            titleBlock
                            actionRow
                            playButton
                            contentArea
                        }
                        .padding(.horizontal, 18)
                        .padding(.bottom, 48)
                    }
                }
                .ignoresSafeArea(edges: .top)

                topOverlay
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.dark)
        .environment(\.posterOrigin, session?.posterOrigin)
        .task {
            guard !didLoad else { return }
            didLoad = true
            await loadDetail()
        }
        .sheet(item: $playTarget) { target in
            PlaybackSheet(route: route, target: target)
                .environment(app)
        }
        .sheet(isPresented: $showShare) {
            ShareSheet(items: shareItems)
                .presentationDetents([.medium, .large])
        }
    }

    private func heroHeight(_ proxy: GeometryProxy) -> CGFloat {
        max(390, min(510, proxy.size.height * 0.50))
    }

    // MARK: - Hero & chrome

    private func hero(height: CGFloat) -> some View {
        ZStack(alignment: .bottom) {
            Color(hex: 0x0F1320)
            GeometryReader { geometry in
                PosterImage(rawURL: currentItem.poster)
                    .frame(width: geometry.size.width, height: height + 26)
                    .clipped()
            }
            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.28), location: 0.0),
                    .init(color: .clear, location: 0.26),
                    .init(color: Color(hex: 0x0F1320).opacity(0.16), location: 0.55),
                    .init(color: Color(hex: 0x0F1320).opacity(0.86), location: 0.84),
                    .init(color: Color(hex: 0x0F1320), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .frame(height: height)
        .clipped()
    }

    private var topOverlay: some View {
        HStack {
            BackCircleButton()
            Spacer()
            GlassCircleButton(systemName: "arrow.clockwise", size: 42) {
                Task { await loadDetail() }
            }
            .opacity(isLoading ? 0.55 : 1)
            .disabled(isLoading)
            .accessibilityLabel("刷新详情")
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }

    // MARK: - Title & actions

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(currentItem.title)
                .font(.system(size: 29, weight: .bold))
                .foregroundStyle(Color.thText)
                .fixedSize(horizontal: false, vertical: true)

            QualityBadgeRow(tags: heroTags)

            Text(metadataLine)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.thSecondary)
                .lineLimit(2)

            if let synopsis = synopsisText {
                VStack(alignment: .leading, spacing: 5) {
                    Text(synopsis)
                        .font(.system(size: 14.5))
                        .foregroundStyle(Color.thText.opacity(0.88))
                        .lineSpacing(3)
                        .lineLimit(synopsisExpanded ? nil : 4)
                        .fixedSize(horizontal: false, vertical: true)
                    if synopsis.count > 95 {
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) { synopsisExpanded.toggle() }
                        } label: {
                            Text(synopsisExpanded ? "收起" : "展开全部")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Color.thAccent)
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else if isLoading && detail == nil {
                Text("正在读取站点提供的简介、线路与剧集…")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.thSecondary)
            }
        }
        .padding(.top, 2)
    }

    private var actionRow: some View {
        HStack(spacing: 9) {
            if let line = currentLine {
                Menu {
                    ForEach(Array(lines.enumerated()), id: \.element.id) { index, item in
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) { selectedLineIndex = index }
                        } label: {
                            if index == selectedLineIndex {
                                Label("\(item.name) · \(item.episodes.count) 集", systemImage: "checkmark")
                            } else {
                                Text("\(item.name) · \(item.episodes.count) 集")
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(line.name)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Color.thText)
                    .padding(.horizontal, 14)
                    .frame(height: 40)
                    .frame(maxWidth: 190)
                    .background(.ultraThinMaterial, in: Capsule(style: .continuous))
                    .background(Color.white.opacity(0.07), in: Capsule(style: .continuous))
                    .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8))
                }
            }
            if let center = preferredCenterURL {
                GlassCircleButton(systemName: "slider.horizontal.3", size: 40) {
                    app.path.append(.webCenter(center))
                }
                .accessibilityLabel("打开源设置中心")
            }
            GlassCircleButton(systemName: "square.and.arrow.up", size: 40) {
                shareItems = [shareText]
                showShare = true
            }
            .accessibilityLabel("分享片名")
            Spacer(minLength: 0)
        }
    }

    private var playButton: some View {
        Button {
            playDefault()
        } label: {
            HStack(spacing: 9) {
                Image(systemName: "play.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color.thAccent)
                Text("播放")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Color.thText)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8))
            .shadow(color: .black.opacity(0.18), radius: 12, x: 0, y: 6)
        }
        .buttonStyle(.plain)
        .disabled(currentLine == nil)
        .opacity(currentLine == nil ? 0.45 : 1)
    }

    // MARK: - Content

    @ViewBuilder
    private var contentArea: some View {
        if isLoading && detail == nil {
            VStack(spacing: 12) {
                ProgressView().tint(Color.thAccent).scaleEffect(1.05)
                Text("正在读取线路与剧集…")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.thText.opacity(0.92))
                Text("猫源详情接口有时需要几秒，尤其是需要解析网盘分享时。")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.thTertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 32)
            .padding(.bottom, 18)
        } else if let error, detail == nil {
            VStack(alignment: .leading, spacing: 12) {
                ErrorNoticeCard(
                    title: error.title,
                    message: error.message,
                    detail: error.detail,
                    primaryTitle: "重试",
                    primaryAction: { Task { await loadDetail() } },
                    secondaryTitle: preferredCenterURL != nil ? "源设置中心" : nil,
                    secondaryAction: preferredCenterURL != nil ? { openSourceCenter() } : nil
                )
                if needsLoginHint(error), preferredCenterURL != nil {
                    noticeCard(
                        icon: "person.crop.circle.badge.exclamationmark",
                        title: "可能需要先在源设置中心登录",
                        message: "站点提示需要 Cookie 或登录。打开源设置中心完成网盘登录后，再回来点“重试”。",
                        color: .thAccent,
                        buttonTitle: "打开源设置中心",
                        buttonAction: { openSourceCenter() }
                    )
                }
            }
        } else if let detail {
            if detail.lines.isEmpty {
                noLinesCard(detail)
            } else {
                episodesSection(detail)
            }
        }
    }

    private func noLinesCard(_ detail: MediaDetail) -> some View {
        let isConfigEntry = detail.item.isConfigCenterEntry || detail.configCenterURL != nil
        return VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(Color.thAccent.opacity(0.14))
                    Image(systemName: isConfigEntry ? "slider.horizontal.3" : "list.bullet.rectangle")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color.thAccent)
                }
                .frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(isConfigEntry ? "这是一个源配置入口" : "详情里暂时没有可用线路")
                        .font(.thHeadline(17))
                        .foregroundStyle(Color.thText)
                    Text("\(site?.name ?? "当前站点") · 来自站点详情接口")
                        .font(.thCaption(12))
                        .foregroundStyle(Color.thSecondary)
                        .lineLimit(1)
                }
            }
            Text(isConfigEntry
                 ? "它不是影片，而是来源提供的配置中心。打开它完成网盘登录或来源设置，再返回刷新详情。"
                 : "站点返回了影片信息，但没有返回可播放的线路。常见原因是该站点需要先在“源设置中心”登录网盘账号（如夸克、115、百度），或者来源暂时失效。")
                .font(.system(size: 13.5))
                .foregroundStyle(Color.thSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 9) {
                if preferredCenterURL != nil {
                    Button {
                        openSourceCenter()
                    } label: {
                        Text(isConfigEntry ? "打开源设置中心" : "去源设置中心")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(Color(hex: 0x1D1408))
                            .padding(.horizontal, 17)
                            .frame(height: 40)
                            .background(Color.thAccent, in: Capsule(style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    Task { await loadDetail() }
                } label: {
                    Text("刷新详情")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(Color.thText)
                        .padding(.horizontal, 17)
                        .frame(height: 40)
                        .background(Color.white.opacity(0.08), in: Capsule(style: .continuous))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8))
                }
                .buttonStyle(.plain)
                if !isConfigEntry {
                    Button {
                        dismiss()
                    } label: {
                        Text("返回")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(Color.thText)
                            .padding(.horizontal, 15)
                            .frame(height: 40)
                            .glassPill(selected: false)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 22)
        .padding(.top, 2)
    }

    private func episodesSection(_ detail: MediaDetail) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            if let line = currentLine {
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    Text("选集")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(Color.thText)
                    Text("\(line.episodes.count) 集")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.thSecondary)
                    Spacer()
                    Text("线路 \(selectedLineIndex + 1)/\(detail.lines.count)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.thSecondary)
                        .padding(.horizontal, 11)
                        .frame(height: 29)
                        .glassPill(selected: false)
                }
                .padding(.top, 4)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 11), GridItem(.flexible(), spacing: 11)], spacing: 11) {
                    ForEach(Array(line.episodes.enumerated()), id: \.element.id) { _, episode in
                        episodeCard(line: line, episode: episode)
                    }
                }

                if detail.lines.count > 1 {
                    moreLinesSection(detail)
                }
            }
        }
    }

    private func episodeCard(line: PlayLine, episode: Episode) -> some View {
        let entry = historyEntry(line: line, episode: episode)
        return Button {
            playTarget = DetailPlayTarget(line: line, episode: episode, item: currentItem)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                QualityBadgeRow(tags: BadgeParser.tags(fromLine: line.name))
                HStack(alignment: .center, spacing: 6) {
                    Text(episode.name)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.thText)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    if let entry {
                        if entry.completed == true {
                            Text("已看完")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(Color.thGreen)
                        } else if let progress = entry.progressSeconds, progress >= 1 {
                            Text("续播 \(shortTime(progress))")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(Color.thAccent)
                        } else {
                            playGlyph
                        }
                    } else {
                        playGlyph
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                (entry != nil ? Color.white.opacity(0.085) : Color.white.opacity(0.06)),
                in: RoundedRectangle(cornerRadius: 17, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .strokeBorder(entry != nil ? Color.thAccent.opacity(0.55) : Color.white.opacity(0.10), lineWidth: entry != nil ? 1.1 : 0.8)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var playGlyph: some View {
        Image(systemName: "play.fill")
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(Color.thAccent.opacity(0.92))
            .frame(width: 23, height: 23)
            .background(Color.white.opacity(0.07), in: Circle())
    }

    private func moreLinesSection(_ detail: MediaDetail) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .firstTextBaseline) {
                Text("更多线路")
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(Color.thText)
                Spacer()
                Text("\(detail.lines.count - 1) 条")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.thSecondary)
            }
            .padding(.top, 16)

            ForEach(Array(detail.lines.enumerated()).filter { $0.offset != selectedLineIndex }, id: \.element.id) { index, line in
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { selectedLineIndex = index }
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 7) {
                            QualityBadgeRow(tags: BadgeParser.tags(fromLine: line.name))
                            Text(line.name)
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(Color.thText)
                                .lineLimit(1)
                            Text("\(line.episodes.count) 集 · \(site?.name ?? "")")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Color.thSecondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 6)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.thSecondary)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassCard(radius: 18, tint: Color(hex: 0x181621), tintOpacity: 0.68)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Derived text

    private var heroTags: [String] {
        if let line = currentLine {
            return BadgeParser.tags(fromLine: line.name)
        }
        let fallback = currentItem.remarks?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let fallback, !fallback.isEmpty { return BadgeParser.tags(fromLine: fallback) }
        if let type = currentItem.typeName, !type.isEmpty { return BadgeParser.tags(fromLine: type) }
        return ["详情"]
    }

    private var metadataLine: String {
        var parts: [String] = []
        if let name = site?.name, !name.isEmpty { parts.append(name) }
        if let year = currentItem.year, !year.isEmpty { parts.append(year) }
        if let type = currentItem.typeName, !type.isEmpty { parts.append(type) }
        if let area = currentItem.area, !area.isEmpty { parts.append(area) }
        return parts.isEmpty ? "来自站点详情" : parts.joined(separator: " · ")
    }

    private var synopsisText: String? {
        let raw = detail?.item.content ?? currentItem.content
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private var shareText: String {
        var text = currentItem.title
        if let year = currentItem.year, !year.isEmpty { text += "（\(year)）" }
        if let remarks = currentItem.remarks, !remarks.isEmpty { text += " · \(remarks)" }
        if let siteName = site?.name { text += " · 来自 \(siteName)" }
        return text
    }

    private var preferredCenterURL: URL? {
        if let local = session?.websiteURL { return local }
        if let raw = detail?.configCenterURL, let url = URL(string: raw) { return url }
        return nil
    }

    private func openSourceCenter() {
        if let url = preferredCenterURL {
            app.path.append(.webCenter(url))
        }
    }

    private func historyEntry(line: PlayLine, episode: Episode) -> PlaybackHistoryEntry? {
        let itemID = currentItem.id
        return app.historyForActiveLibrary.first {
            $0.siteKey == route.siteKey && $0.itemID == itemID && $0.lineFlag == line.flag && $0.episodeID == episode.episodeID
        }
    }

    private func shortTime(_ seconds: Double) -> String {
        let total = Int(max(0, seconds))
        let minutes = total / 60
        let secs = total % 60
        if minutes >= 60 {
            return String(format: "%d:%02d:%02d", minutes / 60, minutes % 60, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    private func needsLoginHint(_ failure: SourceFailure) -> Bool {
        let text = (failure.message + " " + (failure.detail ?? "")).lowercased()
        return text.contains("cookie") || text.contains("登录") || text.contains("配置中心") || text.contains("未配置") || text.contains("鉴权")
    }

    private func noticeCard(icon: String, title: String, message: String, color: Color, buttonTitle: String? = nil, buttonAction: (() -> Void)? = nil) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(color)
                    .padding(.top, 1)
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.thText)
            }
            Text(message)
                .font(.system(size: 12.5))
                .foregroundStyle(Color.thSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let buttonTitle, let buttonAction {
                Button(action: buttonAction) {
                    Text(buttonTitle)
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(Color(hex: 0x1D1408))
                        .padding(.horizontal, 16)
                        .frame(height: 36)
                        .background(Color.thAccent, in: Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 18, tint: Color(hex: 0x211A22), tintOpacity: 0.66)
    }

    // MARK: - Actions

    private func playDefault() {
        guard let line = currentLine, !line.episodes.isEmpty else { return }
        let episode = defaultEpisode(in: line)
        playTarget = DetailPlayTarget(line: line, episode: episode, item: currentItem)
    }

    private func defaultEpisode(in line: PlayLine) -> Episode {
        let itemID = currentItem.id
        if let entry = app.historyForActiveLibrary.first(where: {
            $0.siteKey == route.siteKey && $0.itemID == itemID && $0.lineFlag == line.flag
        }), let index = line.episodes.firstIndex(where: { $0.episodeID == entry.episodeID }) {
            if entry.completed == true, index + 1 < line.episodes.count {
                return line.episodes[index + 1]
            }
            return line.episodes[index]
        }
        return line.episodes[0]
    }

    @MainActor
    private func loadDetail() async {
        guard let session else {
            isLoading = false
            error = SourceFailure(kind: .runtime, title: "媒体库未连接", message: "请返回首页重新连接媒体库后再打开详情", retryable: true)
            return
        }
        guard let site = session.sites.first(where: { $0.key == route.siteKey }) ?? session.selectedSite else {
            isLoading = false
            error = SourceFailure(kind: .invalidInput, title: "找不到条目所属的站点", message: "这个站点可能已从媒体库里移除，请返回并切换站点")
            return
        }
        isLoading = true
        error = nil
        let started = Date()
        do {
            let result = try await session.client.detail(site: site, id: route.item.id, fallback: route.item)
            let elapsed = Int(Date().timeIntervalSince(started) * 1000)
            detail = result
            if selectedLineIndex >= result.lines.count { selectedLineIndex = 0 }
            isLoading = false
            if result.lines.isEmpty {
                app.log(.warning, stage: "详情", message: "详情已读取，但没有可播放线路", detail: "\(result.item.title) · \(site.name) · \(elapsed) ms · 可在源设置中心确认网盘登录")
            }
        } catch {
            let failure = (error as? SourceFailure) ?? SourceFailure(kind: .transport, title: "读取详情失败", message: error.readableMessage, retryable: true)
            self.error = failure
            isLoading = false
            app.log(.error, stage: "详情", message: "读取详情失败", detail: [failure.localizedSummary, failure.detail].compactMap { $0 }.joined(separator: "\n"))
        }
    }
}

// MARK: - Playback sheet

private struct PlaybackNotice: Identifiable {
    let id = UUID()
    let icon: String
    let title: String
    let message: String
    let color: Color
}

private struct PlaybackSheet: View {
    let route: MediaRoute
    let target: DetailPlayTarget

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    private enum Phase { case loading, ready, failed }

    @State private var phase: Phase = .loading
    @State private var resolution: PlayResolution?
    @State private var selectedOptionIndex = 0
    @State private var failure: SourceFailure?
    @State private var alertMessage: String?
    @State private var shareItems: [Any] = []
    @State private var showShare = false
    @State private var copied = false

    private var session: ActiveSession? { app.session }
    private var site: OpenSite? {
        session?.sites.first { $0.key == route.siteKey } ?? session?.selectedSite
    }
    private var options: [PlayOption] { resolution?.options ?? [] }
    private var selectedOption: PlayOption? {
        guard selectedOptionIndex >= 0, selectedOptionIndex < options.count else { return nil }
        return options[selectedOptionIndex]
    }
    private var centerURL: URL? { session?.websiteURL }

    var body: some View {
        ZStack {
            AmbientBackground(style: .plain)
                .ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 15) {
                    Capsule()
                        .fill(Color.white.opacity(0.22))
                        .frame(width: 38, height: 5)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                    header
                    switch phase {
                    case .loading:
                        loadingCard
                    case .failed:
                        failedContent
                    case .ready:
                        readyContent
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 32)
            }
        }
        .preferredColorScheme(.dark)
        .task {
            if phase == .loading, resolution == nil {
                await loadResolution()
            }
        }
        .sheet(isPresented: $showShare) {
            ShareSheet(items: shareItems)
                .presentationDetents([.medium, .large])
        }
        .alert("提示", isPresented: Binding(get: { alertMessage != nil }, set: { if !$0 { alertMessage = nil } })) {
            Button("好", role: .cancel) { }
        } message: {
            Text(alertMessage ?? "")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(target.item.title)
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(Color.thText)
                .lineLimit(2)
            Text("\(target.episode.name) · \(target.line.name)")
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundStyle(Color.thAccent)
                .lineLimit(1)
            Text("由“\(site?.name ?? "当前站点")”解析 · TurboHub 不内置播放内核")
                .font(.system(size: 12.5))
                .foregroundStyle(Color.thSecondary)
                .lineLimit(1)
        }
    }

    private var loadingCard: some View {
        VStack(spacing: 13) {
            ProgressView().tint(Color.thAccent).scaleEffect(1.05)
            Text("正在向站点解析播放地址…")
                .font(.system(size: 15.5, weight: .semibold))
                .foregroundStyle(Color.thText)
            Text("这一步由站点完成，网盘线路解析可能需要几秒；解析完成后由你选择交给哪个外部播放器。")
                .font(.system(size: 12.5))
                .foregroundStyle(Color.thSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
        .padding(.horizontal, 16)
        .glassCard(radius: 22)
    }

    @ViewBuilder
    private var failedContent: some View {
        ErrorNoticeCard(
            title: failure?.title ?? "解析失败",
            message: failure?.message ?? "站点没有返回播放地址",
            detail: failure?.detail,
            primaryTitle: "重试",
            primaryAction: { Task { await loadResolution() } },
            secondaryTitle: "关闭",
            secondaryAction: { dismiss() }
        )
        if let failure, needsLoginHint(failure), centerURL != nil {
            notice(
                icon: "person.crop.circle.badge.exclamationmark",
                title: "站点提示需要先完成登录或配置",
                message: "这通常是源站要求登录网盘账号（如夸克、115、百度）。打开源设置中心完成登录后，回到这里点“重试”。",
                color: .thAccent,
                buttonTitle: "打开源设置中心",
                action: { openCenterAndDismiss() }
            )
        }
    }

    @ViewBuilder
    private var readyContent: some View {
        if options.count > 1 {
            VStack(alignment: .leading, spacing: 8) {
                Text("解析出的地址")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.thSecondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                            Button {
                                selectedOptionIndex = index
                                copied = false
                            } label: {
                                Text(option.name)
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(selectedOptionIndex == index ? Color.thAccent : Color.thSecondary)
                                    .padding(.horizontal, 14)
                                    .frame(height: 36)
                                    .glassPill(selected: selectedOptionIndex == index)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }

        if let option = selectedOption {
            addressCard(option)
        }

        let notices = buildNotices()
        if !notices.isEmpty {
            VStack(spacing: 10) {
                ForEach(notices) { item in
                    notice(icon: item.icon, title: item.title, message: item.message, color: item.color)
                }
            }
        }

        playerSection
        otherWaysSection
        footnote
    }

    private func addressCard(_ option: PlayOption) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: resolution?.isWebPage == true ? "safari" : "link")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Color.thAccent)
                Text(resolution?.isWebPage == true ? "站点返回了网页地址" : "媒体直链")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.thText)
                Spacer()
                Button {
                    copy(externalURL(for: option))
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        Text(copied ? "已复制" : "复制")
                    }
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(copied ? Color.thGreen : Color.thAccent)
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .glassPill(selected: copied)
                }
                .buttonStyle(.plain)
            }
            Text(option.url)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(Color.thSecondary)
                .lineLimit(3)
                .truncationMode(.middle)
                .textSelection(.enabled)
            Text("名称：\(displayName(for: option)) · 请求头：\(resolution?.headers.count ?? 0) 项" + formatSuffix(option))
                .font(.system(size: 12))
                .foregroundStyle(Color.thTertiary)
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 20)
    }

    private func displayName(for option: PlayOption) -> String {
        option.name == "默认" ? target.line.name : option.name
    }

    private func externalURL(for option: PlayOption) -> String {
        PlaybackLinkResolver.directUpstreamURL(from: option.url) ?? option.url
    }

    private func formatSuffix(_ option: PlayOption) -> String {
        guard let label = PlaybackLinkResolver.formatLabel(url: option.url, filenameHint: target.episode.name, format: resolution?.format) else {
            return ""
        }
        return " · 格式：\(label)"
    }

    private func playbackFilename(for option: PlayOption) -> String {
        let base = "\(target.item.title) - \(target.episode.name)"
        let ext = PlaybackLinkResolver.suggestedExtension(url: option.url, filenameHint: target.episode.name, format: resolution?.format)
        return PlaybackLinkResolver.sanitizedFilename(base: base, extension: ext)
    }

    private var playerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("交给播放器")
                .font(.system(size: 21, weight: .bold))
                .foregroundStyle(Color.thText)
                .padding(.top, 4)
            Text("点击已安装的播放器直接跳转；未安装的会提示。TurboHub 只解析与交接，不接管播放。")
                .font(.system(size: 12.5))
                .foregroundStyle(Color.thSecondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 0) {
                ForEach(Array(ExternalPlayerID.allCases.enumerated()), id: \.element.id) { index, player in
                    if index > 0 { RowDivider() }
                    playerRow(player)
                }
            }
            .glassCard(radius: 22)
        }
    }

    private func playerRow(_ player: ExternalPlayerID) -> some View {
        let installed = ExternalPlayerAdapter.isInstalled(player)
        return Button {
            Task { await launch(player) }
        } label: {
            HStack(spacing: 13) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.white.opacity(0.07))
                    Image(systemName: player.iconName)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(installed ? Color.thAccent : Color.thSecondary)
                }
                .frame(width: 42, height: 42)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 7) {
                        Text(player.displayName)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color.thText)
                        InfoBadge(text: player.badgeText, color: player.supportsProgressCallback ? .thGreen : .thSecondary)
                    }
                    Text(player.interfaceSummary)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.thSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 4)
                if installed {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(Color.thAccent)
                        .frame(width: 28, height: 28)
                        .background(Color.thAccent.opacity(0.14), in: Circle())
                } else {
                    Text("未检测到")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.thTertiary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(installed ? 1 : 0.62)
    }

    private var otherWaysSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("其他方式")
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(Color.thText)
                .padding(.top, 2)
            VStack(spacing: 0) {
                systemRow(icon: "square.and.arrow.up", title: "系统分享…", subtitle: "交给已安装的播放器或其他 App；不保证回传进度") {
                    presentShare()
                }
                if resolution?.isWebPage == true {
                    RowDivider()
                    systemRow(icon: "safari", title: "在浏览器打开", subtitle: "当前地址是网页，不是媒体直链") {
                        openInBrowser()
                    }
                }
                RowDivider()
                systemRow(icon: copied ? "checkmark.circle.fill" : "doc.on.doc", title: copied ? "已复制地址" : "复制地址", subtitle: "优先复制可脱离本机代理使用的上游直链") {
                    if let option = selectedOption { copy(externalURL(for: option)) }
                }
            }
            .glassCard(radius: 22)
        }
    }

    private func systemRow(icon: String, title: String, subtitle: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 13) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color.thAccent)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(Color.thText)
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.thSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.thTertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var footnote: some View {
        Text("Infuse 会在退出播放时通过 x-success 回传 position 并写入续播位置；SenPlayer 的公开接口只接收 url，只记录打开过的条目，不伪造进度。交给播放器时由 TurboHub 本机代理补上请求头并转发，Infuse 与 SenPlayer 各自解码 MKV、MP4、ISO 等格式。")
            .font(.system(size: 11.5))
            .foregroundStyle(Color.thTertiary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 2)
            .padding(.top, 2)
    }

    private func notice(icon: String, title: String, message: String, color: Color, buttonTitle: String? = nil, action: (() -> Void)? = nil) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(color)
                    .padding(.top, 1)
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.thText)
            }
            Text(message)
                .font(.system(size: 12.5))
                .foregroundStyle(Color.thSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let buttonTitle, let action {
                Button(action: action) {
                    Text(buttonTitle)
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(Color(hex: 0x1D1408))
                        .padding(.horizontal, 16)
                        .frame(height: 36)
                        .background(Color.thAccent, in: Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 18, tint: Color(hex: 0x211A22), tintOpacity: 0.66)
    }

    private func buildNotices() -> [PlaybackNotice] {
        var list: [PlaybackNotice] = []
        guard let option = selectedOption else { return list }
        if resolution?.isWebPage == true {
            list.append(PlaybackNotice(
                icon: "safari",
                title: "网页地址不是媒体直链",
                message: "可以把网页地址交给播放器尝试，或点击下方“在浏览器打开”；TurboHub 不内置播放内核，也不在后台嗅探网页视频。",
                color: .thAccent
            ))
        }
        if let headers = resolution?.headers, !headers.isEmpty {
            let keys = headers.keys.sorted().joined(separator: "、")
            list.append(PlaybackNotice(
                icon: "curlybraces",
                title: "该地址需要 \(headers.count) 个请求头",
                message: "\(keys)。外部播放器无法直接携带这些请求头，TurboHub 会通过本机代理在转发时补上，并同时保留 Range 与 HLS 分片请求。",
                color: .thBlue
            ))
        }
        let lowered = option.url.lowercased()
        if lowered.hasPrefix("http://127.0.0.1") || lowered.hasPrefix("http://localhost") {
            list.append(PlaybackNotice(
                icon: "desktopcomputer",
                title: "这是猫源的本机代理地址",
                message: "交给播放器时，TurboHub 会再套一层自己的本机播放代理，并在播放期间保持后台运行；返回 TurboHub 或收到 Infuse 回调后停止。",
                color: .thAccent
            ))
        }
        if let label = PlaybackLinkResolver.formatLabel(url: option.url, filenameHint: target.episode.name, format: resolution?.format), label == "ISO" {
            list.append(PlaybackNotice(
                icon: "opticaldiscdrive",
                title: "蓝光 ISO 原盘",
                message: "将按原始文件流式转发，不转码也不拆分。Infuse 与 SenPlayer 都支持 ISO 原盘；首次打开、选择章节或拖动进度时可能需要等待几秒。",
                color: .thAccent
            ))
        }
        return list
    }

    private func needsLoginHint(_ failure: SourceFailure) -> Bool {
        let text = (failure.message + " " + (failure.detail ?? "")).lowercased()
        return text.contains("cookie") || text.contains("登录") || text.contains("配置中心") || text.contains("未配置") || text.contains("鉴权")
    }

    // MARK: - Actions

    @MainActor
    private func loadResolution() async {
        guard let session else {
            failure = SourceFailure(kind: .runtime, title: "媒体库未连接", message: "请返回首页重新连接媒体库")
            phase = .failed
            return
        }
        guard let site = session.sites.first(where: { $0.key == route.siteKey }) ?? session.selectedSite else {
            failure = SourceFailure(kind: .invalidInput, title: "找不到条目所属的站点", message: "请返回并重新选择站点")
            phase = .failed
            return
        }
        phase = .loading
        failure = nil
        resolution = nil
        selectedOptionIndex = 0
        copied = false
        let started = Date()
        do {
            let result = try await session.client.play(site: site, flag: target.line.flag, episodeID: target.episode.episodeID)
            guard !result.options.isEmpty else {
                throw SourceFailure(kind: .protocolViolation, title: "播放接口没有返回地址", message: "站点返回了空地址列表")
            }
            resolution = result
            selectedOptionIndex = 0
            phase = .ready
            let elapsed = Int(Date().timeIntervalSince(started) * 1000)
            let host = URL(string: result.primaryOption?.url ?? "")?.host ?? "本地或相对地址"
            let format = result.primaryOption.flatMap { PlaybackLinkResolver.formatLabel(url: $0.url, filenameHint: target.episode.name, format: result.format) } ?? "未知"
            app.log(.success, stage: "播放解析", message: "已解析 \(target.item.title) · \(target.episode.name)", detail: "\(site.name) · \(target.line.name) · \(result.options.count) 个地址 · 直链=\(!result.isWebPage) · 请求头 \(result.headers.count) 项 · 格式 \(format) · \(host) · \(elapsed) ms")
        } catch {
            let failure = (error as? SourceFailure) ?? SourceFailure(kind: .transport, title: "解析播放地址失败", message: error.readableMessage, retryable: true)
            self.failure = failure
            phase = .failed
            app.log(.error, stage: "播放解析", message: "解析播放地址失败", detail: [failure.localizedSummary, failure.detail].compactMap { $0 }.joined(separator: "\n"))
        }
    }

    @MainActor
    private func launch(_ player: ExternalPlayerID) async {
        guard let option = selectedOption else { return }
        let effectiveRoute = MediaRoute(siteKey: route.siteKey, item: target.item)
        let start = app.resumePosition(for: effectiveRoute, line: target.line, episode: target.episode)
        let filename = playbackFilename(for: option)
        let handoffURL: String
        if resolution?.isWebPage == true {
            handoffURL = option.url
        } else {
            do {
                let proxyURL = try await app.makePlaybackProxyURL(
                    target: option.url,
                    headers: resolution?.headers ?? [:],
                    filename: filename
                )
                handoffURL = proxyURL.absoluteString
            } catch {
                let headers = resolution?.headers ?? [:]
                if headers.isEmpty {
                    // Direct, header-free links can still be handed over even if the embedded proxy failed to start.
                    app.log(.warning, stage: "播放代理", message: "本机播放代理创建失败，改用原始地址", detail: error.readableMessage)
                    handoffURL = option.url
                } else {
                    alertMessage = ((error as? SourceFailure) ?? SourceFailure(kind: .runtime, title: "本机播放代理不可用", message: error.readableMessage)).localizedSummary
                    return
                }
            }
        }
        let outcome = await app.launchPlayer(
            player: player,
            mediaURL: handoffURL,
            sourceURL: option.url,
            filename: filename,
            optionName: option.name,
            route: effectiveRoute,
            line: target.line,
            episode: target.episode,
            startPosition: start
        )
        switch outcome {
        case .success:
            dismiss()
        case .failure(let message):
            alertMessage = message
        }
    }

    private func presentShare() {
        guard let option = selectedOption else { return }
        let effectiveRoute = MediaRoute(siteKey: route.siteKey, item: target.item)
        let url = externalURL(for: option)
        app.recordShareOrCopy(mediaURL: url, optionName: option.name, route: effectiveRoute, line: target.line, episode: target.episode, playerName: "系统分享")
        shareItems = [url]
        showShare = true
    }

    private func openInBrowser() {
        guard let option = selectedOption, let url = URL(string: externalURL(for: option)) else { return }
        let effectiveRoute = MediaRoute(siteKey: route.siteKey, item: target.item)
        app.recordShareOrCopy(mediaURL: url.absoluteString, optionName: option.name, route: effectiveRoute, line: target.line, episode: target.episode, playerName: "浏览器")
        UIApplication.shared.open(url)
    }

    private func copy(_ value: String) {
        UIPasteboard.general.string = value
        copied = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copied { copied = false }
        }
    }

    private func openCenterAndDismiss() {
        guard let centerURL else { return }
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) {
            app.path.append(.webCenter(centerURL))
        }
    }
}
