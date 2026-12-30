import SwiftUI
import AVKit
#if canImport(KSPlayer)
import KSPlayer
#endif

// MARK: - Dual Video Playback Engine (Apple AVPlayer + KSPlayer Metal/FFmpeg)

enum ActiveDecoderBackend: String {
    case avPlayer = "AVPlayer (Native tvOS)"
    case ksPlayer = "KSPlayer (FFmpeg / Metal)"
}

struct DualVideoPlayerView: View {
    @EnvironmentObject private var repo: LibraryRepository
    let session: LibraryRepository.PlaybackSession
    let onDismiss: () -> Void

    @State private var currentItem: MediaItem
    @State private var currentStream: StreamCandidate
    @State private var currentEpisode: SeriesEpisode?
    @State private var activeBackend: ActiveDecoderBackend = .avPlayer
    @State private var avPlayer = AVPlayer()

    // Playback Telemetry & Subtitles
    @State private var currentTimeSeconds: Double = 0
    @State private var durationSeconds: Double = 0
    @State private var isControlsOverlayVisible: Bool = true
    @State private var showStreamPicker: Bool = false
    @State private var showSubtitlePicker: Bool = false
    @State private var availableSubtitles: [SubtitleTrackInfo] = []
    @State private var activeSubtitleCues: [SubtitleCue] = []
    @State private var currentSubtitleText: String?
    @State private var timeObserverToken: Any?

    init(session: LibraryRepository.PlaybackSession, onDismiss: @escaping () -> Void) {
        self.session = session
        self.onDismiss = onDismiss
        _currentItem = State(initialValue: session.item)
        _currentStream = State(initialValue: session.selectedStream)
        _currentEpisode = State(initialValue: session.episode)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            // Underlying Video Surface
            videoEngineSurface
                .ignoresSafeArea()

            // Custom Chillio Subtitle Renderer (supports Lowest / Low / Standard / Raised & None / Transparent / Solid)
            if let cueText = currentSubtitleText, !cueText.isEmpty {
                VStack {
                    Spacer()
                    Text(cueText)
                        .font(.system(size: repo.subtitleAppearance.fontSize, weight: .semibold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .shadow(
                            color: repo.subtitleAppearance.backgroundMode == .none ? .black.opacity(0.95) : .clear,
                            radius: 4,
                            x: 0,
                            y: 2
                        )
                        .padding(.horizontal, 28)
                        .padding(.vertical, 12)
                        .background(subtitleBackgroundView)
                        .padding(.bottom, repo.subtitleAppearance.verticalPosition.bottomPaddingPoints)
                }
                .allowsHitTesting(false)
            }

            // Chillio Smart Player HUD Overlay
            if isControlsOverlayVisible {
                playerOverlayHUD
                    .transition(.opacity)
            }
        }
        .onAppear {
            configureAndStartStream(seekTo: session.startPositionSeconds)
            Task { await loadOpenSubtitlesIfAvailable() }
        }
        .onDisappear {
            tearDownPlayer()
        }
        .onExitCommand {
            if isControlsOverlayVisible && (showStreamPicker || showSubtitlePicker) {
                showStreamPicker = false
                showSubtitlePicker = false
            } else {
                onDismiss()
            }
        }
    }

    // MARK: - Dual Engine Routing

    @ViewBuilder
    private var videoEngineSurface: some View {
        switch activeBackend {
        case .avPlayer:
            TVOSAVPlayerRepresentable(player: avPlayer)
        case .ksPlayer:
            #if canImport(KSPlayer)
            KSPlayerSurfaceRepresentable(
                url: currentStream.url,
                userAgent: currentStream.userAgent,
                onTimeUpdate: { pos, dur in
                    handleTimeTick(position: pos, duration: dur)
                }
            )
            #else
            TVOSAVPlayerRepresentable(player: avPlayer)
            #endif
        }
    }

    @ViewBuilder
    private var subtitleBackgroundView: some View {
        switch repo.subtitleAppearance.backgroundMode {
        case .none:
            Color.clear
        case .transparent:
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.black.opacity(0.52))
        case .solid:
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.black.opacity(0.92))
        }
    }

    // MARK: - Chillio HUD Overlay (Live EPG Description, Versions, Subtitles, Zapping)

    private var playerOverlayHUD: some View {
        VStack(alignment: .leading, spacing: 18) {
            // Top Bar: Engine badge + Close + Quick Actions
            HStack(spacing: 20) {
                Button(action: onDismiss) {
                    Label(L10n.t("إغلاق", "Close", lang: repo.language), systemImage: "xmark")
                }

                Text(activeBackend.rawValue)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())

                Text(currentStream.qualityBadge)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(repo.theme.accentColor, in: Capsule())

                Spacer()

                if currentItem.kind == .liveChannel {
                    Button {
                        zapChannel(offset: -1)
                    } label: {
                        Label(L10n.t("القناة السابقة", "Prev Ch", lang: repo.language), systemImage: "chevron.up")
                    }

                    Button {
                        zapChannel(offset: 1)
                    } label: {
                        Label(L10n.t("القناة التالية", "Next Ch", lang: repo.language), systemImage: "chevron.down")
                    }
                }

                if currentItem.streams.count > 1 {
                    Button {
                        showStreamPicker.toggle()
                        showSubtitlePicker = false
                    } label: {
                        Label(
                            L10n.t("نسخ البث (\(currentItem.streams.count))", "Versions (\(currentItem.streams.count))", lang: repo.language),
                            systemImage: "square.stack.3d.up.fill"
                        )
                    }
                }

                Button {
                    showSubtitlePicker.toggle()
                    showStreamPicker = false
                } label: {
                    Label(L10n.t("الترجمة والموضع", "Subtitles", lang: repo.language), systemImage: "captions.bubble.fill")
                }

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isControlsOverlayVisible = false
                    }
                } label: {
                    Label(L10n.t("إخفاء الواجهة", "Hide HUD", lang: repo.language), systemImage: "eye.slash")
                }
            }
            .padding(.horizontal, 48)
            .padding(.top, 36)

            if showStreamPicker {
                streamVersionDrawer
                    .padding(.horizontal, 48)
            }

            if showSubtitlePicker {
                subtitleCustomizationDrawer
                    .padding(.horizontal, 48)
            }

            Spacer()

            // Bottom Info Card: Title, Episode / Live EPG Program + Description below title
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    if let chNum = currentItem.channelNumber {
                        Text("CH \(chNum)")
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(repo.theme.accentColor)
                    }
                    Text(currentItem.title)
                        .font(.title2.bold())
                        .foregroundStyle(.white)

                    if let ep = currentEpisode {
                        Text("• S\(ep.seasonNumber):E\(ep.episodeNumber) — \(ep.title)")
                            .font(.headline)
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    Spacer()
                }

                if currentItem.kind == .liveChannel,
                   let nowProg = repo.currentProgram(for: currentItem) {
                    Text("\(L10n.t("الآن:", "Now:", lang: repo.language)) \(nowProg.title)")
                        .font(.headline)
                        .foregroundStyle(repo.theme.accentColor)

                    if !nowProg.description.isEmpty {
                        Text(nowProg.description)
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.78))
                            .lineLimit(2)
                    }

                    ProgressView(value: nowProg.progress())
                        .tint(repo.theme.accentColor)

                    if let nextProg = repo.nextProgram(for: currentItem) {
                        Text("\(L10n.t("التالي:", "Next:", lang: repo.language)) \(nextProg.title)")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.65))
                    }
                } else if !currentItem.overview.isEmpty {
                    Text(currentEpisode?.overview.isEmpty == false ? (currentEpisode?.overview ?? "") : currentItem.overview)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(2)
                }
            }
            .padding(28)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .padding(.horizontal, 48)
            .padding(.bottom, 36)
        }
    }

    private var streamVersionDrawer: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 16) {
                ForEach(currentItem.streams) { candidate in
                    Button {
                        currentStream = candidate
                        configureAndStartStream(seekTo: currentTimeSeconds)
                        showStreamPicker = false
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: candidate.id == currentStream.id ? "checkmark.circle.fill" : "play.circle")
                            VStack(alignment: .leading, spacing: 2) {
                                Text(candidate.title)
                                    .font(.callout.weight(.semibold))
                                Text("\(candidate.sourceName) • \(candidate.qualityBadge)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                    }
                }
            }
        }
        .padding(18)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var subtitleCustomizationDrawer: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                Text(L10n.t("موضع الترجمة:", "Position:", lang: repo.language))
                    .font(.callout.weight(.semibold))
                ForEach(SubtitleVerticalPosition.allCases) { pos in
                    Button(pos.title(isArabic: repo.isArabic)) {
                        repo.subtitleAppearance.verticalPosition = pos
                    }
                }

                Divider().frame(height: 28)

                Text(L10n.t("الخلفية:", "Background:", lang: repo.language))
                    .font(.callout.weight(.semibold))
                ForEach(SubtitleBackgroundMode.allCases) { bg in
                    Button(bg.title(isArabic: repo.isArabic)) {
                        repo.subtitleAppearance.backgroundMode = bg
                    }
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    Button(L10n.t("إيقاف الترجمة", "Subtitles Off", lang: repo.language)) {
                        activeSubtitleCues = []
                        currentSubtitleText = nil
                    }

                    Button(L10n.t("ترجمة تجريبية فورية", "Sample Arabic Subtitle", lang: repo.language)) {
                        currentSubtitleText = "ترجمة Chillio الذكية — معاينة الموضع والخلفية على شاشة Apple TV"
                    }

                    ForEach(availableSubtitles) { track in
                        Button("\(track.languageName) • \(track.releaseName)") {
                            if let fileID = track.fileID {
                                Task {
                                    if let cues = try? await repo.subtitlesService.downloadAndParseCues(
                                        fileID: fileID,
                                        apiKey: repo.openSubtitlesAPIKey
                                    ) {
                                        activeSubtitleCues = cues
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(20)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: - Lifecycle & Stream Control

    private func decideBackend(for candidate: StreamCandidate) -> ActiveDecoderBackend {
        #if canImport(KSPlayer)
        switch repo.playerEngine {
        case .ksPlayerPreferred:
            return .ksPlayer
        case .avPlayerOnly:
            return .avPlayer
        case .autoDual:
            return candidate.requiresExtendedDecoder ? .ksPlayer : .avPlayer
        }
        #else
        return .avPlayer
        #endif
    }

    private func configureAndStartStream(seekTo position: Double) {
        tearDownPlayer()
        activeBackend = decideBackend(for: currentStream)

        guard activeBackend == .avPlayer else { return }

        var assetOptions: [String: Any] = [:]
        if let ua = currentStream.userAgent, !ua.isEmpty {
            assetOptions["AVURLAssetHTTPHeaderFieldsKey"] = ["User-Agent": ua]
        }
        let asset = AVURLAsset(url: currentStream.url, options: assetOptions)
        let playerItem = AVPlayerItem(asset: asset)
        avPlayer.replaceCurrentItem(with: playerItem)

        if position > 5 && currentItem.kind != .liveChannel {
            let target = CMTime(seconds: position, preferredTimescale: 600)
            avPlayer.seek(to: target)
        }
        avPlayer.play()

        let interval = CMTime(seconds: 1.0, preferredTimescale: 600)
        timeObserverToken = avPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { time in
            let pos = CMTimeGetSeconds(time)
            let dur = CMTimeGetSeconds(avPlayer.currentItem?.duration ?? .zero)
            if pos.isFinite {
                handleTimeTick(position: pos, duration: dur.isFinite ? dur : 0)
            }
            // Automatic fallback to KSPlayer if AVPlayer fails on MPEG-TS/MKV codec
            #if canImport(KSPlayer)
            if avPlayer.currentItem?.status == .failed && repo.playerEngine == .autoDual {
                activeBackend = .ksPlayer
            }
            #endif
        }
    }

    private func handleTimeTick(position: Double, duration: Double) {
        currentTimeSeconds = position
        durationSeconds = duration

        if !activeSubtitleCues.isEmpty {
            currentSubtitleText = activeSubtitleCues.first(where: {
                position >= $0.startSeconds && position <= $0.endSeconds
            })?.text
        }

        if currentItem.kind != .liveChannel && Int(position) % 5 == 0 && duration > 0 {
            repo.updateWatchProgress(
                for: currentItem,
                episode: currentEpisode,
                positionSeconds: position,
                durationSeconds: duration
            )
        }
    }

    private func zapChannel(offset: Int) {
        let list = repo.liveChannels
        guard !list.isEmpty,
              let idx = list.firstIndex(where: { $0.id == currentItem.id }) else { return }
        let nextIdx = ((idx + offset) % list.count + list.count) % list.count
        let nextChannel = list[nextIdx]
        guard let nextStream = nextChannel.streams.first else { return }
        currentItem = nextChannel
        currentStream = nextStream
        configureAndStartStream(seekTo: 0)
    }

    private func loadOpenSubtitlesIfAvailable() async {
        guard currentItem.kind != .liveChannel, !repo.openSubtitlesAPIKey.isEmpty else { return }
        if let tracks = try? await repo.subtitlesService.searchSubtitles(
            query: currentItem.title,
            imdbID: currentItem.imdbID,
            tmdbID: currentItem.tmdbID,
            apiKey: repo.openSubtitlesAPIKey
        ) {
            availableSubtitles = tracks
        }
    }

    private func tearDownPlayer() {
        if let token = timeObserverToken {
            avPlayer.removeTimeObserver(token)
            timeObserverToken = nil
        }
        avPlayer.pause()
    }
}

// MARK: - tvOS AVPlayerViewController Wrapper

struct TVOSAVPlayerRepresentable: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.showsPlaybackControls = true
        return controller
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {
        if uiViewController.player !== player {
            uiViewController.player = player
        }
    }
}

#if canImport(KSPlayer)
// MARK: - KSPlayer FFmpeg / Metal Surface Wrapper (Active when KSPlayer SPM is linked)

struct KSPlayerSurfaceRepresentable: UIViewRepresentable {
    let url: URL
    let userAgent: String?
    var onTimeUpdate: ((Double, Double) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(onTimeUpdate: onTimeUpdate)
    }

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .black
        let options = KSOptions()
        if let ua = userAgent, !ua.isEmpty {
            options.appendHeader(["User-Agent": ua])
        }
        let layer = KSPlayerLayer(url: url, options: options, delegate: context.coordinator)
        layer.player.view.frame = container.bounds
        layer.player.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(layer.player.view)
        layer.play()
        context.coordinator.playerLayer = layer
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {}

    final class Coordinator: NSObject, KSPlayerLayerDelegate {
        var playerLayer: KSPlayerLayer?
        var onTimeUpdate: ((Double, Double) -> Void)?

        init(onTimeUpdate: ((Double, Double) -> Void)?) {
            self.onTimeUpdate = onTimeUpdate
        }

        func player(layer: KSPlayerLayer, state: KSPlayerState) {}

        func player(layer: KSPlayerLayer, currentTime: TimeInterval, totalTime: TimeInterval) {
            onTimeUpdate?(currentTime, totalTime)
        }

        func player(layer: KSPlayerLayer, finish error: Error?) {}

        func player(layer: KSPlayerLayer, bufferedCount: Int, consumeTime: TimeInterval) {}
    }
}
#endif
