import Foundation

// MARK: - TMDB Metadata, Ratings & Smart Discovery Service

actor TMDBService {
    private let baseAPI = "https://api.themoviedb.org/3"
    private let posterBase = "https://image.tmdb.org/t/p/w500"
    private let backdropBase = "https://image.tmdb.org/t/p/original"
    private let profileBase = "https://image.tmdb.org/t/p/w300"

    private struct SearchResponse: Decodable {
        struct Result: Decodable {
            let id: Int
            let title: String?
            let name: String?
            let overview: String?
            let poster_path: String?
            let backdrop_path: String?
            let vote_average: Double?
            let release_date: String?
            let first_air_date: String?
        }
        let results: [Result]?
    }

    private struct DetailResponse: Decodable {
        struct Genre: Decodable { let name: String }
        struct Credits: Decodable {
            struct CastDTO: Decodable {
                let id: Int
                let name: String
                let character: String?
                let profile_path: String?
            }
            let cast: [CastDTO]?
        }
        struct Videos: Decodable {
            struct VideoDTO: Decodable {
                let key: String
                let site: String
                let type: String
            }
            let results: [VideoDTO]?
        }
        let id: Int
        let imdb_id: String?
        let runtime: Int?
        let overview: String?
        let poster_path: String?
        let backdrop_path: String?
        let vote_average: Double?
        let genres: [Genre]?
        let credits: Credits?
        let videos: Videos?
    }

    func enrich(item: MediaItem, apiKey: String, language: AppLanguage) async -> MediaItem {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty, item.kind != .liveChannel else { return item }

        let langCode = language == .arabic ? "ar-SA" : "en-US"
        let mediaPath = item.kind == .series ? "tv" : "movie"
        var resolvedID = item.tmdbID

        if resolvedID == nil {
            resolvedID = await searchTMDBID(
                title: item.title,
                year: item.releaseYear,
                mediaPath: mediaPath,
                apiKey: trimmedKey,
                langCode: langCode
            )
        }

        guard let tmdbID = resolvedID,
              var comps = URLComponents(string: "\(baseAPI)/\(mediaPath)/\(tmdbID)") else {
            return item
        }

        comps.queryItems = [
            URLQueryItem(name: "api_key", value: trimmedKey),
            URLQueryItem(name: "language", value: langCode),
            URLQueryItem(name: "append_to_response", value: "credits,videos")
        ]

        guard let url = comps.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let detail = try? JSONDecoder().decode(DetailResponse.self, from: data) else {
            return item
        }

        var enriched = item
        enriched.tmdbID = detail.id
        if let imdb = detail.imdb_id, !imdb.isEmpty {
            enriched.imdbID = imdb
        }
        if let overview = detail.overview, !overview.isEmpty {
            enriched.overview = overview
        }
        if let poster = detail.poster_path {
            enriched.posterURL = URL(string: "\(posterBase)\(poster)")
        }
        if let backdrop = detail.backdrop_path {
            enriched.backdropURL = URL(string: "\(backdropBase)\(backdrop)")
        }
        if let runtime = detail.runtime, runtime > 0 {
            enriched.durationMinutes = runtime
        }
        if let score = detail.vote_average, score > 0 {
            enriched.ratingTMDB = (score * 10).rounded() / 10.0
            if enriched.ratingIMDb == nil {
                enriched.ratingIMDb = enriched.ratingTMDB
            }
            if enriched.ratingRottenTomatoes == nil {
                enriched.ratingRottenTomatoes = min(99, max(40, Int((score * 10.0).rounded())))
            }
        }
        if let genres = detail.genres, !genres.isEmpty {
            enriched.genres = genres.map(\.name)
        }
        if let castList = detail.credits?.cast {
            enriched.cast = castList.prefix(12).map { member in
                CastMember(
                    id: String(member.id),
                    name: member.name,
                    character: member.character ?? "",
                    profileImageURL: member.profile_path.flatMap { URL(string: "\(profileBase)\($0)") }
                )
            }
        }
        if let trailer = detail.videos?.results?.first(where: { $0.site.lowercased() == "youtube" && $0.type.lowercased() == "trailer" }) {
            enriched.trailerYouTubeKey = trailer.key
        }
        return enriched
    }

    private func searchTMDBID(
        title: String,
        year: String?,
        mediaPath: String,
        apiKey: String,
        langCode: String
    ) async -> Int? {
        guard var comps = URLComponents(string: "\(baseAPI)/search/\(mediaPath)") else {
            return nil
        }
        var items = [
            URLQueryItem(name: "api_key", value: apiKey),
            URLQueryItem(name: "query", value: title),
            URLQueryItem(name: "language", value: langCode)
        ]
        if let year, !year.isEmpty {
            let yearKey = mediaPath == "tv" ? "first_air_date_year" : "year"
            items.append(URLQueryItem(name: yearKey, value: year))
        }
        comps.queryItems = items
        guard let url = comps.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let decoded = try? JSONDecoder().decode(SearchResponse.self, from: data) else {
            return nil
        }
        return decoded.results?.first?.id
    }
}
