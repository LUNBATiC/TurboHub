import SwiftUI

struct HistoryView: View {
    @Environment(AppModel.self) private var app

    private var entries: [PlaybackHistoryEntry] { app.historyForActiveLibrary }

    var body: some View {
        ZStack {
            AmbientBackground(style: .home)
                .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 15) {
                    HStack {
                        BackCircleButton()
                        Spacer()
                    }
                    .padding(.top, 4)

                    ScreenTitle(title: "正在追剧", subtitle: "点按条目继续播放；只有播放器回调真的带回 position 时才写入进度")

                    if entries.isEmpty {
                        emptyCard
                    } else {
                        LazyVStack(spacing: 10) {
                            ForEach(entries) { entry in
                                historyCard(entry)
                            }
                        }
                        Text("Infuse 的公开接口会回传播放位置；SenPlayer 已附带标准回调参数，返回 position 时记录，否则只记录打开过的条目。TurboHub 不会猜测或补写进度。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color.thTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 4)
                            .padding(.top, 2)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 40)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.dark)
        .environment(\.posterOrigin, app.session?.posterOrigin)
    }

    private var emptyCard: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle().fill(Color.thAccent.opacity(0.12))
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 25, weight: .semibold))
                    .foregroundStyle(Color.thAccent)
            }
            .frame(width: 62, height: 62)
            Text("还没有观看记录")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Color.thText)
            Text("从详情页把剧集交给外部播放器后，这里会记录打开过的条目、播放器和线路；收到带 position 的回调后，还会显示续播进度。")
                .font(.system(size: 13))
                .foregroundStyle(Color.thSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 34)
        .glassCard(radius: 22)
    }

    private func historyCard(_ entry: PlaybackHistoryEntry) -> some View {
        Button {
            Task { await app.openHistoryEntry(entry) }
        } label: {
            HStack(alignment: .top, spacing: 13) {
                PosterImage(rawURL: entry.posterURL)
                    .frame(width: 58, height: 84)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 0.7))

                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(entry.itemTitle)
                            .font(.system(size: 16.5, weight: .bold))
                            .foregroundStyle(Color.thText)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(relativeTime(entry.playedAt))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.thTertiary)
                    }
                    Text("\(entry.episodeName) · \(entry.lineName)")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.thAccent)
                        .lineLimit(1)
                    Text("\(entry.siteName) · \(entry.playerName ?? "未记录播放器")")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.thSecondary)
                        .lineLimit(1)

                    progressView(entry)
                        .padding(.top, 2)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(radius: 20, tint: Color(hex: 0x18151E), tintOpacity: 0.70)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func progressView(_ entry: PlaybackHistoryEntry) -> some View {
        if let progress = entry.progressSeconds {
            VStack(alignment: .leading, spacing: 4) {
                if let fraction = entry.resumeFraction {
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.10))
                            Capsule()
                                .fill(entry.completed == true ? Color.thGreen : Color.thAccent)
                                .frame(width: max(4, geometry.size.width * fraction))
                        }
                    }
                    .frame(height: 4)
                }
                HStack(spacing: 6) {
                    Text(entry.completed == true ? "已看完" : "看到 \(clock(progress))")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(entry.completed == true ? Color.thGreen : Color.thAccent)
                    if let duration = entry.durationSeconds {
                        Text("/ \(clock(duration))")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.thTertiary)
                    }
                    Spacer(minLength: 2)
                    Text("进度来自 \(entry.progressSource ?? entry.playerName ?? "回调")")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.thTertiary)
                        .lineLimit(1)
                }
            }
        } else {
            HStack(spacing: 5) {
                Image(systemName: "smallcircle.filled.circle")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Color.thTertiary)
                Text(entry.playerName == "系统分享" || entry.playerName == "浏览器" ? "已交出地址 · \(entry.playerName ?? "") 不回传播放进度" : "未回传播放进度 · 仅记录打开")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.thTertiary)
            }
        }
    }

    private func relativeTime(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    private func clock(_ seconds: Double) -> String {
        let total = Int(max(0, seconds))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }
}
