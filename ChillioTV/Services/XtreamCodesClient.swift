import Foundation

// MARK: - Xtream Codes API Client (with Smart URL Auto-Repair)

enum XtreamError: LocalizedError {
    case invalidServerURL
    case authenticationFailed(String)
    case httpError(Int)

    var errorDescription: String? {
        switch self {
        case .invalidServerURL:
            return "Invalid Xtream Codes server URL."
        case .authenticationFailed(let reason):
            return "Xtream authentication failed: \(reason)"
        case .httpError(let code):
            return "Xtream server returned HTTP \(code)."
        }
    }
}

struct XtreamRepairedCredentials: Equatable {
    let baseURL: String
    let username: String
    let password: String
}

actor XtreamCodesClient {
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    // MARK: Smart URL Auto-Repair

    /// Automatically repairs pasted Xtream URLs, trims whitespace, adds missing scheme,
    /// and extracts username/password if the user pasted a full `get.php?username=...&password=...` M3U link.
    static func autoRepairCredentials(
        rawServer: String,
        rawUsername: String,
        rawPassword: String
    ) -> XtreamRepairedCredentials? {
        var cleaned = rawServer
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "")

        guard !cleaned.isEmpty else { return nil }
        if !cleaned.lowercased().hasPrefix("http://") && !cleaned.lowercased().hasPrefix("https://") {
            cleaned = "http://" + cleaned
        }

        guard let components = URLComponents(string: cleaned),
              let scheme = components.scheme,
              let host = components.host else {
            return nil
        }

        var extractedUser = rawUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        var extractedPass = rawPassword.trimmingCharacters(in: .whitespacesAndNewlines)

        if let queryItems = components.queryItems {
            if extractedUser.isEmpty,
               let qUser = queryItems.first(where: { $0.name.lowercased() == "username" })?.value {
                extractedUser = qUser
            }
            if extractedPass.isEmpty,
               let qPass = queryItems.first(where: { $0.name.lowercased() == "password" })?.value {
                extractedPass = qPass
            }
        }

        let portPart = components.port.map { ":\($0)" } ?? ""
        var basePath = components.path
        for suffix in ["/get.php", "/player_api.php", "/xmltv.php", "/panel_api.php"] {
            if basePath.lowercased().hasSuffix(suffix) {
                basePath = String(basePath.dropLast(suffix.count))
            }
        }
        while basePath.hasSuffix("/") {
            basePath.removeLast()
        }

        let normalizedBase = "\(scheme)://\(host)\(portPart)\(basePath)"
        return XtreamRepairedCredentials(
            baseURL: normalizedBase,
            username: extractedUser,
            password: extractedPass
        )
    }

    // MARK: Authentication & Account Info

    struct AuthResponse: Decodable {
        struct UserInfo: Decodable {
            let username: String?
            let status: String?
            let auth: FlexibleInt?
            let exp_date: String?
            let max_connections: String?
        }
        let user_info: UserInfo?
    }

    func authenticate(account: SourceAccount) async throws -> AuthResponse.UserInfo {
        let data = try await requestAPI(account: account, action: nil)
        let decoded = try JSONDecoder().decode(AuthResponse.self, from: data)
        guard let info = decoded.user_info, (info.auth?.value ?? 0) == 1 else {
            throw XtreamError.authenticationFailed(decoded.user_info?.status ?? "Unauthorized")
        }
        return info
    }

    // MARK: Live TV, VOD, & Series Fetching

    func syncAllContent(for account: SourceAccount) async throws -> [MediaItem] {
        guard let creds = Self.autoRepairCredentials(
            rawServer: account.serverURL,
            rawUsername: account.username,
            rawPassword: account.password
        ) else {
            throw XtreamError.invalidServerURL
        }

        async let liveCatsTask = fetchCategories(account: account, action: "get_live_categories")
        async let vodCatsTask = fetchCategories(account: account, action: "get_vod_categories")
        async let seriesCatsTask = fetchCategories(account: account, action: "get_series_categories")

        async let liveStreamsTask = fetchLiveStreams(account: account, creds: creds)
        async let vodStreamsTask = fetchVODStreams(account: account, creds: creds)
        async let seriesListTask = fetchSeriesList(account: account, creds: creds)

        let (liveCats, vodCats, seriesCats) = try await (liveCatsTask, vodCatsTask, seriesCatsTask)
        let (liveItems, vodItems, seriesItems) = try await (liveStreamsTask, vodStreamsTask, seriesListTask)

        let mappedLive = liveItems.map { item -> MediaItem in
            var copy = item
            if let catName = liveCats[item.groupCategory] {
                copy.groupCategory = catName
            }
            return copy
        }
        let mappedVOD = vodItems.map { item -> MediaItem in
            var copy = item
            if let catName = vodCats[item.groupCategory] {
                copy.groupCategory = catName
                copy.genres = [catName]
            }
            return copy
        }
        let mappedSeries = seriesItems.map { item -> MediaItem in
            var copy = item
            if let catName = seriesCats[item.groupCategory] {
                copy.groupCategory = catName
                if copy.genres.isEmpty { copy.genres = [catName] }
            }
            return copy
        }

        return mappedLive + mappedVOD + mappedSeries
    }

    // MARK: Series Episodes Loader

    struct XtreamSeriesInfoDTO: Decodable {
        struct EpisodeDTO: Decodable {
            let id: FlexibleString?
            let episode_num: FlexibleInt?
            let title: String?
            let container_extension: String?
            let season: FlexibleInt?
            let info: EpisodeMetaDTO?
        }
        struct EpisodeMetaDTO: Decodable {
            let movie_image: String?
            let plot: String?
            let releasedate: String?
            let rating: FlexibleDouble?
            let duration_secs: FlexibleInt?
        }
        let episodes: [String: [EpisodeDTO]]?
    }

    func fetchSeriesSeasons(account: SourceAccount, seriesID: Int) async throws -> [SeriesSeason] {
        guard let creds = Self.autoRepairCredentials(
            rawServer: account.serverURL,
            rawUsername: account.username,
            rawPassword: account.password
        ) else {
            throw XtreamError.invalidServerURL
        }

        let data = try await requestAPI(
            account: account,
            action: "get_series_info",
            extraQuery: [URLQueryItem(name: "series_id", value: String(seriesID))]
        )
        let dto = try JSONDecoder().decode(XtreamSeriesInfoDTO.self, from: data)
        guard let episodesBySeason = dto.episodes else { return [] }

        var seasons: [SeriesSeason] = []
        for (seasonKey, rawEpisodes) in episodesBySeason {
            let seasonNum = Int(seasonKey) ?? 1
            let mappedEpisodes: [SeriesEpisode] = rawEpisodes.compactMap { ep in
                guard let epID = ep.id?.value else { return nil }
                let ext = ep.container_extension ?? "mp4"
                guard let url = URL(string: "\(creds.baseURL)/series/\(creds.username)/\(creds.password)/\(epID).\(ext)") else {
                    return nil
                }
                let epNum = ep.episode_num?.value ?? 1
                return SeriesEpisode(
                    id: epID,
                    seasonNumber: seasonNum,
                    episodeNumber: epNum,
                    title: ep.title ?? "Episode \(epNum)",
                    overview: ep.info?.plot ?? "",
                    stillURL: ep.info?.movie_image.flatMap(URL.init(string:)),
                    durationSeconds: ep.info?.duration_secs?.value,
                    airDate: ep.info?.releasedate,
                    rating: ep.info?.rating?.value,
                    streamURL: url,
                    containerExtension: ext
                )
            }.sorted { $0.episodeNumber < $1.episodeNumber }

            seasons.append(
                SeriesSeason(
                    seasonNumber: seasonNum,
                    name: "Season \(seasonNum)",
                    posterURL: nil,
                    episodes: mappedEpisodes
                )
            )
        }
        return seasons.sorted { $0.seasonNumber < $1.seasonNumber }
    }

    // MARK: Short EPG & Timeshift Catch-up URL

    struct ShortEPGResponse: Decodable {
        struct Listing: Decodable {
            let id: FlexibleString?
            let title: String?
            let description: String?
            let start_timestamp: FlexibleInt?
            let stop_timestamp: FlexibleInt?
            let has_archive: FlexibleInt?
        }
        let epg_listings: [Listing]?
    }

    func fetchShortEPG(account: SourceAccount, streamID: Int, channelID: String) async throws -> [EPGProgram] {
        let data = try await requestAPI(
            account: account,
            action: "get_short_epg",
            extraQuery: [
                URLQueryItem(name: "stream_id", value: String(streamID)),
                URLQueryItem(name: "limit", value: "12")
            ]
        )
        let decoded = try JSONDecoder().decode(ShortEPGResponse.self, from: data)
        return (decoded.epg_listings ?? []).compactMap { item in
            guard let startSec = item.start_timestamp?.value,
                  let endSec = item.stop_timestamp?.value else {
                return nil
            }
            let title = Self.decodeBase64IfNeeded(item.title ?? "Program")
            let desc = Self.decodeBase64IfNeeded(item.description ?? "")
            return EPGProgram(
                id: item.id?.value ?? "\(channelID)-\(startSec)",
                channelID: channelID,
                title: title,
                description: desc,
                category: nil,
                startTime: Date(timeIntervalSince1970: TimeInterval(startSec)),
                endTime: Date(timeIntervalSince1970: TimeInterval(endSec)),
                hasCatchup: (item.has_archive?.value ?? 0) == 1
            )
        }
    }

    static func buildCatchupURL(
        account: SourceAccount,
        streamID: Int,
        start: Date,
        durationMinutes: Int
    ) -> URL? {
        guard let creds = autoRepairCredentials(
            rawServer: account.serverURL,
            rawUsername: account.username,
            rawPassword: account.password
        ) else { return nil }

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd:HH-mm"
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        let startToken = formatter.string(from: start)
        return URL(string: "\(creds.baseURL)/timeshift/\(creds.username)/\(creds.password)/\(durationMinutes)/\(startToken)/\(streamID).ts")
    }

    // MARK: Private Helpers

    private struct CategoryDTO: Decodable {
        let category_id: String
        let category_name: String
    }

    private struct LiveStreamDTO: Decodable {
        let num: FlexibleInt?
        let name: String?
        let stream_id: FlexibleInt?
        let stream_icon: String?
        let epg_channel_id: String?
        let category_id: String?
        let tv_archive: FlexibleInt?
        let tv_archive_duration: FlexibleInt?
        let is_adult: FlexibleString?
    }

    private struct VODStreamDTO: Decodable {
        let stream_id: FlexibleInt?
        let name: String?
        let stream_icon: String?
        let rating: FlexibleDouble?
        let category_id: String?
        let container_extension: String?
        let tmdb: FlexibleInt?
        let is_adult: FlexibleString?
    }

    private struct SeriesDTO: Decodable {
        let series_id: FlexibleInt?
        let name: String?
        let cover: String?
        let plot: String?
        let genre: String?
        let releaseDate: String?
        let rating: FlexibleDouble?
        let category_id: String?
        let backdrop_path: [String]?
        let youtube_trailer: String?
        let tmdb: FlexibleInt?
    }

    private func fetchCategories(account: SourceAccount, action: String) async throws -> [String: String] {
        let data = try await requestAPI(account: account, action: action)
        let list = (try? JSONDecoder().decode([CategoryDTO].self, from: data)) ?? []
        return Dictionary(uniqueKeysWithValues: list.map { ($0.category_id, $0.category_name) })
    }

    private func fetchLiveStreams(account: SourceAccount, creds: XtreamRepairedCredentials) async throws -> [MediaItem] {
        let data = try await requestAPI(account: account, action: "get_live_streams")
        let list = try JSONDecoder().decode([LiveStreamDTO].self, from: data)
        return list.compactMap { dto in
            guard let sid = dto.stream_id?.value,
                  let hlsURL = URL(string: "\(creds.baseURL)/live/\(creds.username)/\(creds.password)/\(sid).m3u8"),
                  let tsURL = URL(string: "\(creds.baseURL)/live/\(creds.username)/\(creds.password)/\(sid).ts") else {
                return nil
            }
            let name = dto.name ?? "Channel \(sid)"
            let candidates = [
                StreamCandidate(
                    id: "\(account.id)-live-hls-\(sid)",
                    sourceID: account.id,
                    sourceName: account.name,
                    title: "\(name) (HLS)",
                    url: hlsURL,
                    qualityBadge: Self.detectQualityBadge(from: name, fallback: "HLS"),
                    codecBadge: nil,
                    containerExtension: "m3u8"
                ),
                StreamCandidate(
                    id: "\(account.id)-live-ts-\(sid)",
                    sourceID: account.id,
                    sourceName: account.name,
                    title: "\(name) (MPEG-TS)",
                    url: tsURL,
                    qualityBadge: Self.detectQualityBadge(from: name, fallback: "TS"),
                    codecBadge: "MPEG-TS",
                    containerExtension: "ts"
                )
            ]
            return MediaItem(
                id: "xtream-live-\(account.id)-\(sid)",
                primarySourceID: account.id,
                kind: .liveChannel,
                title: name,
                originalTitle: nil,
                overview: "",
                groupCategory: dto.category_id ?? "Live TV",
                genres: ["Live"],
                posterURL: dto.stream_icon.flatMap(URL.init(string:)),
                backdropURL: nil,
                logoURL: dto.stream_icon.flatMap(URL.init(string:)),
                releaseYear: nil,
                durationMinutes: nil,
                ratingIMDb: nil,
                ratingRottenTomatoes: nil,
                ratingTMDB: nil,
                tmdbID: nil,
                imdbID: nil,
                channelNumber: dto.num?.value,
                epgChannelID: dto.epg_channel_id ?? "xtream-\(sid)",
                catchupDays: (dto.tv_archive?.value == 1) ? (dto.tv_archive_duration?.value ?? 3) : nil,
                xtreamStreamID: sid,
                isAdult: dto.is_adult?.value == "1",
                addedAt: nil,
                streams: candidates
            )
        }
    }

    private func fetchVODStreams(account: SourceAccount, creds: XtreamRepairedCredentials) async throws -> [MediaItem] {
        let data = try await requestAPI(account: account, action: "get_vod_streams")
        let list = try JSONDecoder().decode([VODStreamDTO].self, from: data)
        return list.compactMap { dto in
            guard let sid = dto.stream_id?.value else { return nil }
            let ext = dto.container_extension ?? "mp4"
            guard let url = URL(string: "\(creds.baseURL)/movie/\(creds.username)/\(creds.password)/\(sid).\(ext)") else {
                return nil
            }
            let rawTitle = dto.name ?? "Movie \(sid)"
            let (cleanTitle, year) = Self.extractCleanTitleAndYear(from: rawTitle)
            let candidate = StreamCandidate(
                id: "\(account.id)-vod-\(sid)",
                sourceID: account.id,
                sourceName: account.name,
                title: rawTitle,
                url: url,
                qualityBadge: Self.detectQualityBadge(from: rawTitle, fallback: "HD"),
                codecBadge: ext.uppercased(),
                containerExtension: ext
            )
            return MediaItem(
                id: "xtream-vod-\(account.id)-\(sid)",
                primarySourceID: account.id,
                kind: .movie,
                title: cleanTitle,
                originalTitle: rawTitle,
                overview: "",
                groupCategory: dto.category_id ?? "Movies",
                genres: [],
                posterURL: dto.stream_icon.flatMap(URL.init(string:)),
                backdropURL: nil,
                logoURL: nil,
                releaseYear: year,
                durationMinutes: nil,
                ratingIMDb: dto.rating?.value,
                ratingRottenTomatoes: nil,
                ratingTMDB: dto.rating?.value,
                tmdbID: dto.tmdb?.value,
                imdbID: nil,
                channelNumber: nil,
                epgChannelID: nil,
                catchupDays: nil,
                xtreamStreamID: sid,
                isAdult: dto.is_adult?.value == "1",
                addedAt: nil,
                streams: [candidate]
            )
        }
    }

    private func fetchSeriesList(account: SourceAccount, creds: XtreamRepairedCredentials) async throws -> [MediaItem] {
        let data = try await requestAPI(account: account, action: "get_series")
        let list = try JSONDecoder().decode([SeriesDTO].self, from: data)
        return list.compactMap { dto in
            guard let sid = dto.series_id?.value else { return nil }
            let rawTitle = dto.name ?? "Series \(sid)"
            let (cleanTitle, parsedYear) = Self.extractCleanTitleAndYear(from: rawTitle)
            let year = parsedYear ?? dto.releaseDate.map { String($0.prefix(4)) }
            let genres = (dto.genre ?? "")
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            return MediaItem(
                id: "xtream-series-\(account.id)-\(sid)",
                primarySourceID: account.id,
                kind: .series,
                title: cleanTitle,
                originalTitle: rawTitle,
                overview: dto.plot ?? "",
                groupCategory: dto.category_id ?? "Series",
                genres: genres,
                posterURL: dto.cover.flatMap(URL.init(string:)),
                backdropURL: dto.backdrop_path?.first.flatMap(URL.init(string:)),
                logoURL: nil,
                releaseYear: year,
                durationMinutes: nil,
                ratingIMDb: dto.rating?.value,
                ratingRottenTomatoes: nil,
                ratingTMDB: dto.rating?.value,
                tmdbID: dto.tmdb?.value,
                imdbID: nil,
                channelNumber: nil,
                epgChannelID: nil,
                catchupDays: nil,
                xtreamStreamID: sid,
                isAdult: false,
                addedAt: nil,
                streams: [],
                trailerYouTubeKey: dto.youtube_trailer
            )
        }
    }

    private func requestAPI(
        account: SourceAccount,
        action: String?,
        extraQuery: [URLQueryItem] = []
    ) async throws -> Data {
        guard let creds = Self.autoRepairCredentials(
            rawServer: account.serverURL,
            rawUsername: account.username,
            rawPassword: account.password
        ), var components = URLComponents(string: "\(creds.baseURL)/player_api.php") else {
            throw XtreamError.invalidServerURL
        }

        var queryItems = [
            URLQueryItem(name: "username", value: creds.username),
            URLQueryItem(name: "password", value: creds.password)
        ]
        if let action {
            queryItems.append(URLQueryItem(name: "action", value: action))
        }
        queryItems.append(contentsOf: extraQuery)
        components.queryItems = queryItems

        guard let url = components.url else { throw XtreamError.invalidServerURL }
        var req = URLRequest(url: url, timeoutInterval: 25)
        req.setValue("ChillioTV/1.0 (tvOS; Apple TV)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw XtreamError.httpError(http.statusCode)
        }
        return data
    }

    static func decodeBase64IfNeeded(_ value: String) -> String {
        guard let data = Data(base64Encoded: value),
              let decoded = String(data: data, encoding: .utf8),
              !decoded.isEmpty else {
            return value
        }
        return decoded
    }

    static func detectQualityBadge(from text: String, fallback: String) -> String {
        let upper = text.uppercased()
        if upper.contains("4K") || upper.contains("UHD") || upper.contains("2160") { return "4K" }
        if upper.contains("FHD") || upper.contains("1080") { return "1080p" }
        if upper.contains("HD") || upper.contains("720") { return "HD" }
        return fallback
    }

    static func extractCleanTitleAndYear(from raw: String) -> (String, String?) {
        let yearRegex = try? NSRegularExpression(pattern: #"\b(19\d{2}|20\d{2})\b"#)
        let nsRange = NSRange(raw.startIndex..<raw.endIndex, in: raw)
        var year: String?
        if let match = yearRegex?.firstMatch(in: raw, range: nsRange),
           let range = Range(match.range(at: 1), in: raw) {
            year = String(raw[range])
        }
        let cleaned = raw
            .replacingOccurrences(of: #"^(?:[A-Z]{2,3}\s*[:|\-]\s*)"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\((19\d{2}|20\d{2})\)|\[(19\d{2}|20\d{2})\]"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (cleaned.isEmpty ? raw : cleaned, year)
    }
}

// MARK: - Flexible JSON Primitives (Xtream servers mix String & Number fields)

struct FlexibleInt: Decodable {
    let value: Int
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let intVal = try? container.decode(Int.self) {
            value = intVal
        } else if let strVal = try? container.decode(String.self), let parsed = Int(strVal) {
            value = parsed
        } else {
            value = 0
        }
    }
}

struct FlexibleDouble: Decodable {
    let value: Double
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let dbl = try? container.decode(Double.self) {
            value = dbl
        } else if let str = try? container.decode(String.self), let parsed = Double(str) {
            value = parsed
        } else {
            value = 0
        }
    }
}

struct FlexibleString: Decodable {
    let value: String
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let str = try? container.decode(String.self) {
            value = str
        } else if let num = try? container.decode(Int.self) {
            value = String(num)
        } else {
            value = ""
        }
    }
}
