import SwiftUI
import AVKit

// MARK: - Live TV Browser & Full Multi-Hour Electronic Program Guide (EPG)

struct LiveTVView: View {
    @EnvironmentObject private var repo: LibraryRepository
    @State private var selectedCategory: String = "ALL"

    private var categories: [String] {
        let groups = Set(repo.liveChannels.map(\.groupCategory))
        return ["ALL", "FAVORITES"] + groups.sorted()
    }

    private var filteredChannels: [MediaItem] {
        switch selectedCategory {
        case "ALL":
            return repo.liveChannels
        case "FAVORITES":
            return repo.liveChannels.filter { repo.isFavorite($0) }
        default:
            return repo.liveChannels.filter { $0.groupCategory == selectedCategory }
        }
    }

    var body: some View {
        ZStack {
            AmbientThemeBackground(theme: repo.theme, backdropURL: nil)

            HStack(spacing: 32) {
                // Sidebar Categories
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(L10n.t("تصنيفات القنوات", "Categories", lang: repo.language))
                            .font(.headline)
                            .foregroundStyle(.secondary)
                            .padding(.bottom, 6)

                        ForEach(categories, id: \.self) { cat in
                            Button {
                                selectedCategory = cat
                            } label: {
                                HStack {
                                    Text(localizedCategoryName(cat))
                                        .font(.callout.weight(.semibold))
                                    Spacer()
                                    if selectedCategory == cat {
                                        Circle()
                                            .fill(repo.theme.accentColor)
                                            .frame(width: 10, height: 10)
                                    }
                                }
                                .padding(.horizontal, 18)
                                .padding(.vertical, 12)
                            }
                        }
                    }
                    .padding(28)
                }
                .frame(width: 360)
                .background(repo.theme.cardSurfaceColor, in: RoundedRectangle(cornerRadius: 28, style: .continuous))

                // Channels List with Live EPG Progress
                ScrollView {
                    LazyVStack(spacing: 18) {
                        ForEach(filteredChannels) { channel in
                            channelRow(channel)
                        }
                    }
                    .padding(.vertical, 12)
                }
            }
            .padding(44)
        }
    }

    private func channelRow(_ channel: MediaItem) -> some View {
        Button {
            repo.startPlayback(item: channel)
        } label: {
            HStack(spacing: 22) {
                Text(channel.channelNumber.map { "#\($0)" } ?? "TV")
                    .font(.title3.monospacedDigit().bold())
                    .foregroundStyle(repo.theme.accentColor)
                    .frame(width: 72)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        Text(channel.title)
                            .font(.title3.bold())
                            .foregroundStyle(.white)
                        if let days = channel.catchupDays, days > 0 {
                            Text("CATCH-UP \(days)D")
                                .font(.caption2.weight(.heavy))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.orange, in: Capsule())
                        }
                        if repo.isFavorite(channel) {
                            Image(systemName: "heart.fill")
                                .foregroundStyle(.pink)
                        }
                    }

                    if let now = repo.currentProgram(for: channel) {
                        Text("\(L10n.t("الآن:", "Now:", lang: repo.language)) \(now.title)")
                            .font(.callout)
                            .foregroundStyle(.white.opacity(0.85))
                        ProgressView(value: now.progress())
                            .tint(repo.theme.accentColor)
                            .frame(maxWidth: 520)
                    } else {
                        Text(channel.groupCategory)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                if let badge = channel.streams.first?.qualityBadge {
                    Text(badge)
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.14), in: Capsule())
                }

                Image(systemName: "play.circle.fill")
                    .font(.largeTitle)
                    .foregroundStyle(repo.theme.accentColor)
            }
            .padding(22)
            .background(repo.theme.cardSurfaceColor, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.card)
        .contextMenu {
            Button {
                repo.toggleFavorite(channel)
            } label: {
                Label(
                    repo.isFavorite(channel)
                        ? L10n.t("إزالة من المفضلة", "Unfavorite", lang: repo.language)
                        : L10n.t("إضافة إلى المفضلة", "Favorite", lang: repo.language),
                    systemImage: "heart"
                )
            }
        }
    }

    private func localizedCategoryName(_ key: String) -> String {
        switch key {
        case "ALL": return L10n.t("جميع القنوات", "All Channels", lang: repo.language)
        case "FAVORITES": return L10n.t("المفضلة", "Favorites", lang: repo.language)
        default: return key
        }
    }
}

// MARK: - Multi-Hour Horizontal EPG Guide with Live Mini-Player Preview

struct EPGGuideView: View {
    @EnvironmentObject private var repo: LibraryRepository
    @State private var previewChannel: MediaItem?
    @State private var selectedProgram: EPGProgram?
    @State private var miniPlayer = AVPlayer()

    private let pixelsPerMinute: CGFloat = 7.0

    var body: some View {
        ZStack {
            AmbientThemeBackground(theme: repo.theme, backdropURL: nil)

            VStack(alignment: .leading, spacing: 24) {
                // Top Live Mini-Player + Focused Program Details Banner
                epgHeaderPreview
                    .frame(height: 210)

                // Horizontal Multi-Channel Timeline Grid
                ScrollView([.vertical, .horizontal]) {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(repo.liveChannels) { channel in
                            HStack(spacing: 16) {
                                // Sticky-style Channel Badge
                                Button {
                                    activatePreview(channel)
                                } label: {
                                    HStack {
                                        Text(channel.channelNumber.map { "\($0)" } ?? "•")
                                            .font(.callout.monospacedDigit().bold())
                                            .foregroundStyle(repo.theme.accentColor)
                                        Text(channel.title)
                                            .font(.callout.weight(.semibold))
                                            .lineLimit(1)
                                        Spacer()
                                    }
                                    .padding(.horizontal, 16)
                                    .frame(width: 280, height: 86)
                                    .background(repo.theme.cardSurfaceColor, in: RoundedRectangle(cornerRadius: 16))
                                }
                                .buttonStyle(.card)

                                // Program Blocks along Timeline
                                let programs = schedule(for: channel)
                                HStack(spacing: 10) {
                                    ForEach(programs) { prog in
                                        programCell(prog, channel: channel)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.vertical, 8)
                }
            }
            .padding(44)
        }
        .onAppear {
            if let first = repo.liveChannels.first {
                activatePreview(first)
            }
        }
        .onDisappear {
            miniPlayer.pause()
        }
    }

    private var epgHeaderPreview: some View {
        HStack(spacing: 28) {
            // Live Floating Mini-Player (Chillio signature TV guide preview)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Color.black)
                SilentAVLayerView(player: miniPlayer)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                Text("LIVE PREVIEW")
                    .font(.caption2.weight(.black))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.red, in: Capsule())
                    .padding(12)
            }
            .frame(width: 360, height: 204)

            VStack(alignment: .leading, spacing: 10) {
                Text(previewChannel?.title ?? L10n.tabGuide(repo.language))
                    .font(.title2.bold())
                    .foregroundStyle(.white)

                if let prog = selectedProgram ?? previewChannel.flatMap({ repo.currentProgram(for: $0) }) {
                    HStack(spacing: 12) {
                        Text(prog.title)
                            .font(.headline)
                            .foregroundStyle(repo.theme.accentColor)
                        Text(timeRangeText(prog))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        if prog.hasCatchup {
                            Text("CATCH-UP")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.orange, in: Capsule())
                        }
                    }
                    Text(prog.description)
                        .font(.callout)
                        .foregroundStyle(.white.opacity(0.8))
                        .lineLimit(2)
                }

                if let ch = previewChannel {
                    Button {
                        miniPlayer.pause()
                        repo.startPlayback(item: ch)
                    } label: {
                        Label(L10n.t("مشاهدة بملء الشاشة", "Watch Fullscreen", lang: repo.language), systemImage: "arrow.up.left.and.arrow.down.right")
                    }
                }
            }
            Spacer()
        }
        .padding(20)
        .background(repo.theme.cardSurfaceColor, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func programCell(_ prog: EPGProgram, channel: MediaItem) -> some View {
        let durationMins = max(30, prog.endTime.timeIntervalSince(prog.startTime) / 60.0)
        let width = CGFloat(durationMins) * pixelsPerMinute
        let isLive = prog.isCurrentlyAiring()

        return Button {
            selectedProgram = prog
            activatePreview(channel)
            if isLive {
                miniPlayer.pause()
                repo.startPlayback(item: channel)
            } else if prog.hasCatchup,
                      let sid = channel.xtreamStreamID,
                      let acc = repo.accounts.first(where: { $0.id == channel.primarySourceID }),
                      let catchupURL = XtreamCodesClient.buildCatchupURL(
                          account: acc,
                          streamID: sid,
                          start: prog.startTime,
                          durationMinutes: Int(durationMins)
                      ) {
                let catchupStream = StreamCandidate(
                    id: "catchup-\(prog.id)",
                    sourceID: acc.id,
                    sourceName: acc.name,
                    title: "\(prog.title) (Catch-up)",
                    url: catchupURL,
                    qualityBadge: "ARCHIVE",
                    containerExtension: "ts"
                )
                miniPlayer.pause()
                repo.startPlayback(item: channel, stream: catchupStream)
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(prog.title)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer()
                    if isLive {
                        Circle().fill(repo.theme.accentColor).frame(width: 8, height: 8)
                    }
                }
                Text(timeRangeText(prog))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .frame(width: width, height: 86, alignment: .leading)
            .background(
                isLive ? repo.theme.accentColor.opacity(0.24) : repo.theme.cardSurfaceColor,
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
        }
        .buttonStyle(.card)
    }

    private func schedule(for channel: MediaItem) -> [EPGProgram] {
        if let key = channel.epgChannelID, let items = repo.epgByChannel[key], !items.isEmpty {
            return items
        }
        let now = Date()
        return [
            EPGProgram(
                id: "fallback-\(channel.id)",
                channelID: channel.id,
                title: channel.title,
                description: channel.groupCategory,
                startTime: now,
                endTime: now.addingTimeInterval(3600)
            )
        ]
    }

    private func activatePreview(_ channel: MediaItem) {
        guard previewChannel?.id != channel.id else { return }
        previewChannel = channel
        selectedProgram = repo.currentProgram(for: channel)
        if let url = channel.primaryStreamURL {
            miniPlayer.replaceCurrentItem(with: AVPlayerItem(url: url))
            miniPlayer.play()
        }
    }

    private func timeRangeText(_ prog: EPGProgram) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return "\(f.string(from: prog.startTime)) – \(f.string(from: prog.endTime))"
    }
}
