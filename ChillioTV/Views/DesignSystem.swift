import SwiftUI

// MARK: - Chillio tvOS Design System (Blurish / Midnight OLED / Poster Badges)

struct AmbientThemeBackground: View {
    let theme: ChillioThemeID
    let backdropURL: URL?

    var body: some View {
        ZStack {
            theme.backgroundColor
                .ignoresSafeArea()

            if theme.usesDynamicBackdropBlur {
                if let backdropURL {
                    AsyncImage(url: backdropURL) { phase in
                        if let img = phase.image {
                            img
                                .resizable()
                                .scaledToFill()
                                .blur(radius: 90)
                                .opacity(0.38)
                        }
                    }
                    .ignoresSafeArea()
                } else {
                    RadialGradient(
                        colors: [
                            theme.accentColor.opacity(0.24),
                            Color(red: 0.08, green: 0.14, blue: 0.26).opacity(0.30),
                            theme.backgroundColor
                        ],
                        center: .topTrailing,
                        startRadius: 80,
                        endRadius: 1100
                    )
                    .ignoresSafeArea()
                }
            }
        }
    }
}

struct RatingBadgesRow: View {
    let item: MediaItem
    var displayMode: PosterRatingDisplay = .allBadges

    var body: some View {
        if displayMode != .hidden {
            HStack(spacing: 8) {
                if let imdb = item.ratingIMDb, imdb > 0 {
                    HStack(spacing: 4) {
                        Text("IMDb")
                            .font(.system(size: 13, weight: .black))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.yellow, in: RoundedRectangle(cornerRadius: 4))
                        Text(String(format: "%.1f", imdb))
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.72), in: Capsule())
                }

                if displayMode == .allBadges, let rt = item.ratingRottenTomatoes, rt > 0 {
                    HStack(spacing: 4) {
                        Image(systemName: "flame.fill")
                            .font(.caption2)
                            .foregroundStyle(.red)
                        Text("\(rt)%")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.72), in: Capsule())
                }
            }
        }
    }
}

struct PosterCardView: View {
    @EnvironmentObject private var repo: LibraryRepository
    let item: MediaItem
    var progress: WatchProgress?
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 10) {
                ZStack(alignment: .topLeading) {
                    // Poster Artwork or Curated Cinema Gradient
                    posterSurface
                        .frame(width: 260, height: 380)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

                    // Top Overlay: IMDb / RT Ratings + Watched Badge
                    HStack {
                        RatingBadgesRow(item: item, displayMode: repo.posterRatingDisplay)
                        Spacer()
                        if repo.isWatched(item) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title3)
                                .foregroundStyle(.green)
                                .background(Circle().fill(.black.opacity(0.7)))
                        } else if repo.isFavorite(item) {
                            Image(systemName: "heart.fill")
                                .font(.callout)
                                .foregroundStyle(.pink)
                                .padding(7)
                                .background(Circle().fill(.black.opacity(0.7)))
                        }
                    }
                    .padding(12)

                    // Bottom Overlay: Quality Badge & Continue Watching Progress Bar
                    VStack {
                        Spacer()
                        HStack {
                            if let badge = item.streams.first?.qualityBadge {
                                Text(badge)
                                    .font(.caption2.weight(.heavy))
                                    .foregroundStyle(.black)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(repo.theme.accentColor, in: Capsule())
                            }
                            if item.streams.count > 1 {
                                Text("+\(item.streams.count)")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(.black.opacity(0.75), in: Capsule())
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 12)
                        .padding(.bottom, progress == nil ? 12 : 6)

                        if let progress {
                            ProgressView(value: progress.fractionCompleted)
                                .tint(repo.theme.accentColor)
                                .padding(.horizontal, 12)
                                .padding(.bottom, 10)
                        }
                    }
                }
                .frame(width: 260, height: 380)

                Text(item.title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .frame(width: 260, alignment: .leading)

                HStack(spacing: 6) {
                    if let year = item.releaseYear {
                        Text(year)
                    }
                    if let genre = item.genres.first {
                        Text("• \(genre)")
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: 260, alignment: .leading)
            }
        }
        .buttonStyle(.card)
        .contextMenu {
            Button {
                repo.startPlayback(item: item)
            } label: {
                Label(L10n.playNow(repo.language), systemImage: "play.fill")
            }
            Button {
                repo.toggleFavorite(item)
            } label: {
                Label(
                    repo.isFavorite(item)
                        ? L10n.t("إزالة من المفضلة", "Remove Favorite", lang: repo.language)
                        : L10n.t("إضافة إلى المفضلة", "Add to Favorites", lang: repo.language),
                    systemImage: repo.isFavorite(item) ? "heart.slash" : "heart"
                )
            }
        }
    }

    @ViewBuilder
    private var posterSurface: some View {
        if let url = item.posterURL {
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else {
                    fallbackArtwork
                }
            }
        } else {
            fallbackArtwork
        }
    }

    private var fallbackArtwork: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(
                colors: [
                    Color(red: 0.13, green: 0.21, blue: 0.34),
                    Color(red: 0.05, green: 0.08, blue: 0.14)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: item.kind == .series ? "tv.inset.filled" : "film.stack")
                    .font(.largeTitle)
                    .foregroundStyle(repo.theme.accentColor)
                Text(item.title)
                    .font(.headline.bold())
                    .foregroundStyle(.white)
                    .lineLimit(3)
            }
            .padding(20)
            .padding(.bottom, 28)
        }
    }
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255.0
        let g = Double((int >> 8) & 0xFF) / 255.0
        let b = Double(int & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}
