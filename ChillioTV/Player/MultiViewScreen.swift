import SwiftUI
import AVKit

// MARK: - 4-Screen Live TV MultiView for Apple TV

struct MultiViewScreen: View {
    @EnvironmentObject private var repo: LibraryRepository
    @FocusState private var focusedQuadrant: Int?

    @State private var slotChannels: [Int: MediaItem] = [:]
    @State private var players: [Int: AVPlayer] = [
        0: AVPlayer(),
        1: AVPlayer(),
        2: AVPlayer(),
        3: AVPlayer()
    ]
    @State private var activePickerSlot: Int?

    private let columns = [
        GridItem(.flexible(), spacing: 24),
        GridItem(.flexible(), spacing: 24)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.t("المشاهدة المتعددة (MultiView 4x)", "MultiView Live Wall (Up to 4 Channels)", lang: repo.language))
                        .font(.title2.bold())
                    Text(L10n.t("حرّك التركيز بالريموت بين الشاشات الأربع لتفعيل صوت الشاشة المختارة تلقائياً، أو اضغط للتكبير.", "Move Siri Remote focus across quadrants to route live audio automatically, or press Select to change/expand.", lang: repo.language))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            LazyVGrid(columns: columns, spacing: 24) {
                ForEach(0..<4, id: \.self) { slot in
                    quadrantCard(slot: slot)
                }
            }
        }
        .padding(40)
        .onAppear {
            seedDefaultQuadrants()
            focusedQuadrant = 0
            syncAudioRouting(activeSlot: 0)
        }
        .onChange(of: focusedQuadrant) { _, newSlot in
            if let newSlot {
                syncAudioRouting(activeSlot: newSlot)
            }
        }
        .onDisappear {
            for player in players.values {
                player.pause()
            }
        }
        .sheet(isPresented: Binding(
            get: { activePickerSlot != nil },
            set: { if !$0 { activePickerSlot = nil } }
        )) {
            if let slot = activePickerSlot {
                channelSelectorSheet(for: slot)
            }
        }
    }

    @ViewBuilder
    private func quadrantCard(slot: Int) -> some View {
        let isFocused = (focusedQuadrant == slot)
        let assigned = slotChannels[slot]

        Button {
            activePickerSlot = slot
        } label: {
            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color.black)

                if assigned != nil, let player = players[slot] {
                    SilentAVLayerView(player: player)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "plus.rectangle.on.rectangle")
                            .font(.largeTitle)
                        Text(L10n.t("اختر قناة مباشرة", "Assign Live Channel", lang: repo.language))
                            .font(.headline)
                    }
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                // Bottom Gradient Banner with Audio Active Indicator
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(assigned?.title ?? L10n.t("شاشة فارغة #\(slot + 1)", "Empty Slot #\(slot + 1)", lang: repo.language))
                            .font(.headline)
                            .foregroundStyle(.white)
                        if let assigned, let prog = repo.currentProgram(for: assigned) {
                            Text(prog.title)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.75))
                        }
                    }
                    Spacer()
                    Image(systemName: isFocused ? "speaker.wave.3.fill" : "speaker.slash.fill")
                        .font(.headline)
                        .foregroundStyle(isFocused ? repo.theme.accentColor : .white.opacity(0.5))
                        .padding(10)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .padding(18)
                .background(
                    LinearGradient(
                        colors: [.clear, .black.opacity(0.85)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }
            .frame(height: 360)
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(isFocused ? repo.theme.accentColor : Color.white.opacity(0.12), lineWidth: isFocused ? 5 : 1)
            )
        }
        .buttonStyle(.card)
        .focused($focusedQuadrant, equals: slot)
    }

    private func channelSelectorSheet(for slot: Int) -> some View {
        NavigationStack {
            List {
                if let current = slotChannels[slot] {
                    Section {
                        Button {
                            activePickerSlot = nil
                            repo.startPlayback(item: current)
                        } label: {
                            Label(L10n.t("تكبير هذه القناة لملء الشاشة", "Expand Channel to Fullscreen", lang: repo.language), systemImage: "arrow.up.left.and.arrow.down.right")
                        }
                    }
                }
                Section(L10n.t("اختر قناة للشاشة رقم \(slot + 1)", "Choose Channel for Quadrant \(slot + 1)", lang: repo.language)) {
                    ForEach(repo.liveChannels) { channel in
                        Button {
                            assign(channel: channel, to: slot)
                            activePickerSlot = nil
                        } label: {
                            HStack {
                                Text(channel.title)
                                Spacer()
                                Text(channel.groupCategory)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle(L10n.t("تخصيص الشاشة #\(slot + 1)", "Configure Slot #\(slot + 1)", lang: repo.language))
        }
    }

    private func seedDefaultQuadrants() {
        guard slotChannels.isEmpty else { return }
        for (idx, ch) in repo.liveChannels.prefix(4).enumerated() {
            assign(channel: ch, to: idx)
        }
    }

    private func assign(channel: MediaItem, to slot: Int) {
        slotChannels[slot] = channel
        guard let url = channel.primaryStreamURL, let player = players[slot] else { return }
        player.replaceCurrentItem(with: AVPlayerItem(url: url))
        player.isMuted = (focusedQuadrant != slot)
        player.play()
    }

    private func syncAudioRouting(activeSlot: Int) {
        for (slot, player) in players {
            player.isMuted = (slot != activeSlot)
        }
    }
}

struct SilentAVLayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerLayerContainerView {
        let view = PlayerLayerContainerView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PlayerLayerContainerView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
    }

    final class PlayerLayerContainerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}
