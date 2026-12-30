import SwiftUI

// MARK: - Rich Movie & Series Detail Screen (Multi-Source Versions, Seasons/Episodes, Cast)

struct MediaDetailView: View {
    @EnvironmentObject private var repo: LibraryRepository
    @State var item: MediaItem
    @State private var selectedSeasonNumber: Int = 1
    @State private var isEnriching: Bool = false

    private var activeSeason: SeriesSeason? {
        item.seasons.first(where: { $0.seasonNumber == selectedSeasonNumber }) ?? item.seasons.first
    }

    var body: some View {
        ZStack {
            AmbientThemeBackground(theme: repo.theme, backdropURL: item.backdropURL ?? item.posterURL)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 40) {
                    // Header Hero Section
                    HStack(alignment: .top, spacing: 44) {
                        // Poster Thumbnail
                        posterColumn

                        // Metadata & Primary Actions
                        VStack(alignment: .leading, spacing: 18) {
                            HStack(spacing: 14) {
                                RatingBadgesRow(item: item, displayMode: .allBadges)

                                if let year = item.releaseYear {
                                    Text(year)
                                        .font(.callout.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                }
                                if let mins = item.durationMinutes {
                                    Text("• \(mins) min")
                                        .font(.callout)
                                        .foregroundStyle(.secondary)
                                }
                                if repo.isWatched(item) {
                                    Label(L10n.t("تمت المشاهدة", "Watched", lang: repo.language), systemImage: "checkmark.seal.fill")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.green)
                                }
                            }

                            Text(item.title)
                                .font(.system(size: 46, weight: .heavy))
                                .foregroundStyle(.white)

                            if !item.genres.isEmpty {
                                Text(item.genres.joined(separator: "  •  "))
                                    .font(.callout.weight(.medium))
                                    .foregroundStyle(repo.theme.accentColor)
                            }

                            Text(item.overview.isEmpty
                                 ? L10n.t("لا يوجد وصف متاح حالياً. أضف مفتاح TMDB في الإعدادات لجلب القصة والممثلين تلقائياً.", "No synopsis available yet. Add a TMDB key in Settings to enrich metadata automatically.", lang: repo.language)
                                 : item.overview)
                                .font(.title3)
                                .foregroundStyle(.white.opacity(0.84))
                                .frame(maxWidth: 1050, alignment: .leading)

                            // Primary Action Buttons
                            HStack(spacing: 18) {
                                if item.kind == .series {
                                    if let firstEp = activeSeason?.episodes.first {
                                        Button {
                                            repo.startPlayback(item: item, episode: firstEp)
                                        } label: {
                                            Label(
                                                L10n.t("تشغيل S\(firstEp.seasonNumber):E\(firstEp.episodeNumber)", "Play S\(firstEp.seasonNumber):E\(firstEp.episodeNumber)", lang: repo.language),
                                                systemImage: "play.fill"
                                            )
                                            .font(.headline)
                                        }
                                    }
                                } else {
                                    Button {
                                        repo.startPlayback(item: item)
                                    } label: {
                                        Label(L10n.playNow(repo.language), systemImage: "play.fill")
                                            .font(.headline)
                                    }
                                }

                                Button {
                                    repo.toggleFavorite(item)
                                } label: {
                                    Label(
                                        repo.isFavorite(item)
                                            ? L10n.t("في المفضلة", "Favorited", lang: repo.language)
                                            : L10n.t("أضف للمفضلة", "Add Favorite", lang: repo.language),
                                        systemImage: repo.isFavorite(item) ? "heart.fill" : "heart"
                                    )
                                }

                                if isEnriching {
                                    ProgressView()
                                }
                            }
                            .padding(.top, 8)
                        }
                    }

                    // Unified Stream Versions (Across Xtream, M3U, Stremio, Real-Debrid)
                    if !item.streams.isEmpty {
                        VStack(alignment: .leading, spacing: 16) {
                            Text(L10n.t("نسخ وجودات البث المتاحة (\(item.streams.count))", "Available Stream Versions (\(item.streams.count))", lang: repo.language))
                                .font(.title3.bold())

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 18) {
                                    ForEach(item.streams) { stream in
                                        Button {
                                            repo.startPlayback(item: item, stream: stream)
                                        } label: {
                                            HStack(spacing: 14) {
                                                Image(systemName: "play.tv.fill")
                                                    .font(.title3)
                                                    .foregroundStyle(repo.theme.accentColor)
                                                VStack(alignment: .leading, spacing: 4) {
                                                    Text(stream.title)
                                                        .font(.callout.weight(.semibold))
                                                        .lineLimit(1)
                                                    HStack(spacing: 8) {
                                                        Text(stream.sourceName)
                                                            .font(.caption2)
                                                            .foregroundStyle(.secondary)
                                                        Text(stream.qualityBadge)
                                                            .font(.caption2.weight(.black))
                                                            .foregroundStyle(.black)
                                                            .padding(.horizontal, 6)
                                                            .padding(.vertical, 2)
                                                            .background(repo.theme.accentColor, in: Capsule())
                                                        if let codec = stream.codecBadge {
                                                            Text(codec)
                                                                .font(.caption2.weight(.bold))
                                                                .padding(.horizontal, 6)
                                                                .padding(.vertical, 2)
                                                                .background(Color.white.opacity(0.15), in: Capsule())
                                                        }
                                                    }
                                                }
                                            }
                                            .padding(.horizontal, 22)
                                            .padding(.vertical, 16)
                                            .background(repo.theme.cardSurfaceColor, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                        }
                                        .buttonStyle(.card)
                                    }
                                }
                            }
                        }
                    }

                    // Seasons & Episodes Browser (For Series)
                    if item.kind == .series && !item.seasons.isEmpty {
                        seasonsAndEpisodesSection
                    }

                    // Cast & Crew Carousel
                    if !item.cast.isEmpty {
                        VStack(alignment: .leading, spacing: 16) {
                            Text(L10n.t("طاقم التمثيل", "Cast & Crew", lang: repo.language))
                                .font(.title3.bold())

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 24) {
                                    ForEach(item.cast) { member in
                                        VStack(spacing: 10) {
                                            Circle()
                                                .fill(repo.theme.cardSurfaceColor)
                                                .frame(width: 130, height: 130)
                                                .overlay {
                                                    if let imgURL = member.profileImageURL {
                                                        AsyncImage(url: imgURL) { phase in
                                                            if let img = phase.image {
                                                                img.resizable().scaledToFill()
                                                            } else {
                                                                Image(systemName: "person.fill").font(.largeTitle)
                                                            }
                                                        }
                                                        .clipShape(Circle())
                                                    } else {
                                                        Image(systemName: "person.fill")
                                                            .font(.largeTitle)
                                                            .foregroundStyle(.secondary)
                                                    }
                                                }
                                            Text(member.name)
                                                .font(.caption.weight(.semibold))
                                                .lineLimit(1)
                                            if !member.character.isEmpty {
                                                Text(member.character)
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                            }
                                        }
                                        .frame(width: 150)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(56)
            }
        }
        .task {
            isEnriching = true
            item = await repo.enrichIfNeeded(item)
            if let firstSeason = item.seasons.first {
                selectedSeasonNumber = firstSeason.seasonNumber
            }
            isEnriching = false
        }
    }

    private var posterColumn: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(repo.theme.cardSurfaceColor)
            if let url = item.posterURL {
                AsyncImage(url: url) { phase in
                    if let img = phase.image {
                        img.resizable().scaledToFill()
                    }
                }
            } else {
                Image(systemName: item.kind == .series ? "tv.inset.filled" : "film.stack.fill")
                    .font(.system(size: 72))
                    .foregroundStyle(repo.theme.accentColor)
            }
        }
        .frame(width: 310, height: 455)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var seasonsAndEpisodesSection: some View {
        VStack(alignment: .leading, spacing: 20) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(item.seasons) { season in
                        Button {
                            selectedSeasonNumber = season.seasonNumber
                        } label: {
                            Text(season.name)
                                .font(.callout.weight(.bold))
                                .foregroundStyle(selectedSeasonNumber == season.seasonNumber ? .black : .white)
                                .padding(.horizontal, 20)
                                .padding(.vertical, 10)
                                .background(
                                    selectedSeasonNumber == season.seasonNumber ? repo.theme.accentColor : repo.theme.cardSurfaceColor,
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if let season = activeSeason {
                LazyVStack(spacing: 16) {
                    ForEach(season.episodes) { ep in
                        Button {
                            repo.startPlayback(item: item, episode: ep)
                        } label: {
                            HStack(spacing: 22) {
                                Text("E\(ep.episodeNumber)")
                                    .font(.title3.monospacedDigit().bold())
                                    .foregroundStyle(repo.theme.accentColor)
                                    .frame(width: 64)

                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 10) {
                                        Text(ep.title)
                                            .font(.headline)
                                            .foregroundStyle(.white)
                                        if let year = ep.formattedAirYear {
                                            Text("(\(ep.airDate ?? year))")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        if repo.isWatched(item, episodeID: ep.id) {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundStyle(.green)
                                        }
                                    }
                                    if !ep.overview.isEmpty {
                                        Text(ep.overview)
                                            .font(.caption)
                                            .foregroundStyle(.white.opacity(0.75))
                                            .lineLimit(2)
                                    }
                                }

                                Spacer()

                                if let secs = ep.durationSeconds, secs > 0 {
                                    Text("\(secs / 60)m")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }

                                Image(systemName: "play.circle.fill")
                                    .font(.title)
                                    .foregroundStyle(repo.theme.accentColor)
                            }
                            .padding(22)
                            .background(repo.theme.cardSurfaceColor, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        }
                        .buttonStyle(.card)
                    }
                }
            }
        }
    }
}
