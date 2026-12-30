import SwiftUI

// MARK: - Home Smart Discovery Screen & Movies/Series Catalog Grid

struct HomeDiscoveryView: View {
    @EnvironmentObject private var repo: LibraryRepository
    @State private var selectedDetailItem: MediaItem?
    @State private var heroFeaturedIndex: Int = 0

    private var heroCandidates: [MediaItem] {
        let vod = repo.trendingItems
        return vod.isEmpty ? repo.visibleItems : Array(vod.prefix(5))
    }

    private var currentHero: MediaItem? {
        guard !heroCandidates.isEmpty else { return nil }
        return heroCandidates[heroFeaturedIndex % heroCandidates.count]
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AmbientThemeBackground(theme: repo.theme, backdropURL: currentHero?.backdropURL)

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 44) {
                        // 1. Cinematic Hero Billboard
                        if let hero = currentHero {
                            heroBillboard(for: hero)
                        }

                        // 2. Continue Watching Shelf
                        let resumeList = repo.continueWatchingItems
                        if !resumeList.isEmpty {
                            shelfSection(title: L10n.continueWatching(repo.language)) {
                                ForEach(resumeList, id: \.progress.id) { entry in
                                    PosterCardView(item: entry.item, progress: entry.progress) {
                                        if entry.item.kind == .series {
                                            selectedDetailItem = entry.item
                                        } else {
                                            repo.startPlayback(item: entry.item)
                                        }
                                    }
                                }
                            }
                        }

                        // 3. Favorite Channels & Titles
                        if !repo.favoriteItems.isEmpty {
                            shelfSection(title: L10n.favoriteList(repo.language)) {
                                ForEach(repo.favoriteItems) { item in
                                    PosterCardView(item: item) {
                                        openOrPlay(item)
                                    }
                                }
                            }
                        }

                        // 4. Quick Live TV Channels Strip
                        if !repo.liveChannels.isEmpty {
                            shelfSection(title: L10n.liveChannels(repo.language)) {
                                ForEach(repo.liveChannels.prefix(12)) { channel in
                                    liveQuickCard(channel)
                                }
                            }
                        }

                        // 5. Trending & Top Rated Shelf
                        if !repo.trendingItems.isEmpty {
                            shelfSection(title: L10n.trendingNow(repo.language)) {
                                ForEach(repo.trendingItems.prefix(15)) { item in
                                    PosterCardView(item: item) {
                                        selectedDetailItem = item
                                    }
                                }
                            }
                        }

                        // 6. Dynamic Smart Genre Rows
                        ForEach(repo.genreShelves().prefix(6), id: \.genre) { shelf in
                            shelfSection(title: shelf.genre) {
                                ForEach(shelf.items.prefix(14)) { item in
                                    PosterCardView(item: item) {
                                        selectedDetailItem = item
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 56)
                    .padding(.vertical, 36)
                }
            }
            .navigationDestination(item: $selectedDetailItem) { item in
                MediaDetailView(item: item)
            }
        }
    }

    private func heroBillboard(for hero: MediaItem) -> some View {
        ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: 32, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            repo.theme.accentColor.opacity(0.28),
                            Color(red: 0.06, green: 0.09, blue: 0.16),
                            Color.black.opacity(0.92)
                        ],
                        startPoint: .topTrailing,
                        endPoint: .bottomLeading
                    )
                )

            if let backdrop = hero.backdropURL {
                AsyncImage(url: backdrop) { phase in
                    if let img = phase.image {
                        img
                            .resizable()
                            .scaledToFill()
                            .overlay(
                                LinearGradient(
                                    colors: [.clear, .black.opacity(0.88)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    Text(hero.kind == .series
                         ? L10n.t("مسلسل مختار", "FEATURED SERIES", lang: repo.language)
                         : L10n.t("فيلم السهرة", "FEATURED MOVIE", lang: repo.language))
                        .font(.caption.weight(.black))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(repo.theme.accentColor, in: Capsule())

                    RatingBadgesRow(item: hero, displayMode: repo.posterRatingDisplay)

                    if let year = hero.releaseYear {
                        Text(year)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.8))
                    }
                }

                Text(hero.title)
                    .font(.system(size: 48, weight: .heavy))
                    .foregroundStyle(.white)
                    .lineLimit(2)

                if !hero.overview.isEmpty {
                    Text(hero.overview)
                        .font(.title3)
                        .foregroundStyle(.white.opacity(0.82))
                        .lineLimit(3)
                        .frame(maxWidth: 980, alignment: .leading)
                }

                HStack(spacing: 20) {
                    Button {
                        if hero.kind == .series, let firstEp = hero.seasons.first?.episodes.first {
                            repo.startPlayback(item: hero, episode: firstEp)
                        } else {
                            repo.startPlayback(item: hero)
                        }
                    } label: {
                        Label(L10n.playNow(repo.language), systemImage: "play.fill")
                            .font(.headline)
                            .padding(.horizontal, 14)
                    }

                    Button {
                        selectedDetailItem = hero
                    } label: {
                        Label(L10n.t("التفاصيل والنسخ", "Details & Versions", lang: repo.language), systemImage: "info.circle")
                    }

                    Button {
                        repo.toggleFavorite(hero)
                    } label: {
                        Image(systemName: repo.isFavorite(hero) ? "heart.fill" : "heart")
                    }

                    if heroCandidates.count > 1 {
                        Button {
                            withAnimation(.easeInOut(duration: 0.3)) {
                                heroFeaturedIndex = (heroFeaturedIndex + 1) % heroCandidates.count
                            }
                        } label: {
                            Image(systemName: "arrow.triangle.2.circlepath")
                        }
                    }
                }
                .padding(.top, 6)
            }
            .padding(44)
        }
        .frame(height: 470)
    }

    private func liveQuickCard(_ channel: MediaItem) -> some View {
        Button {
            repo.startPlayback(item: channel)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("LIVE")
                        .font(.caption2.weight(.black))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.red, in: Capsule())
                    Spacer()
                    if let ch = channel.channelNumber {
                        Text("#\(ch)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                Text(channel.title)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .lineLimit(1)

                if let nowProg = repo.currentProgram(for: channel) {
                    Text(nowProg.title)
                        .font(.caption)
                        .foregroundStyle(repo.theme.accentColor)
                        .lineLimit(1)
                    ProgressView(value: nowProg.progress())
                        .tint(repo.theme.accentColor)
                } else {
                    Text(channel.groupCategory)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(20)
            .frame(width: 340, height: 190)
            .background(repo.theme.cardSurfaceColor, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.card)
    }

    private func shelfSection<Content: View>(
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(title)
                .font(.title3.bold())
                .foregroundStyle(.white)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 28) {
                    content()
                }
                .padding(.vertical, 10)
            }
        }
    }

    private func openOrPlay(_ item: MediaItem) {
        if item.kind == .liveChannel {
            repo.startPlayback(item: item)
        } else {
            selectedDetailItem = item
        }
    }
}

// MARK: - Dedicated Movies or Series Grid Catalog

struct CatalogGridView: View {
    @EnvironmentObject private var repo: LibraryRepository
    let kind: MediaKind

    @State private var selectedGenre: String = "ALL"
    @State private var selectedDetailItem: MediaItem?

    private var itemsForKind: [MediaItem] {
        kind == .movie ? repo.movies : repo.seriesList
    }

    private var allGenres: [String] {
        let tags = Set(itemsForKind.flatMap { $0.genres.isEmpty ? [$0.groupCategory] : $0.genres })
        return ["ALL"] + tags.sorted()
    }

    private var filteredItems: [MediaItem] {
        guard selectedGenre != "ALL" else { return itemsForKind }
        return itemsForKind.filter {
            $0.genres.contains(selectedGenre) || $0.groupCategory == selectedGenre
        }
    }

    private let gridColumns = [
        GridItem(.adaptive(minimum: 260, maximum: 290), spacing: 32)
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                AmbientThemeBackground(theme: repo.theme, backdropURL: filteredItems.first?.backdropURL)

                ScrollView {
                    VStack(alignment: .leading, spacing: 30) {
                        // Genre Filter Chips
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 14) {
                                ForEach(allGenres, id: \.self) { genre in
                                    Button {
                                        selectedGenre = genre
                                    } label: {
                                        Text(genre == "ALL" ? L10n.t("الكل", "All", lang: repo.language) : genre)
                                            .font(.callout.weight(.semibold))
                                            .foregroundStyle(selectedGenre == genre ? .black : .white)
                                            .padding(.horizontal, 18)
                                            .padding(.vertical, 10)
                                            .background(
                                                selectedGenre == genre ? repo.theme.accentColor : repo.theme.cardSurfaceColor,
                                                in: Capsule()
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        LazyVGrid(columns: gridColumns, spacing: 40) {
                            ForEach(filteredItems) { item in
                                PosterCardView(item: item) {
                                    selectedDetailItem = item
                                }
                            }
                        }
                    }
                    .padding(52)
                }
            }
            .navigationDestination(item: $selectedDetailItem) { item in
                MediaDetailView(item: item)
            }
        }
    }
}
