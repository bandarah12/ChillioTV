import Foundation
import SwiftUI

// MARK: - Unified Library, Profiles, & Settings Repository

@MainActor
final class LibraryRepository: ObservableObject {
    // Accounts & Media
    @Published var accounts: [SourceAccount] = []
    @Published var allItems: [MediaItem] = []
    @Published var epgByChannel: [String: [EPGProgram]] = [:]
    @Published var isSyncing: Bool = false
    @Published var lastErrorMessage: String?

    // Household Profiles
    @Published var profiles: [UserProfile] = []
    @Published var activeProfile: UserProfile?

    // Appearance, Language & Player Preferences
    @Published var language: AppLanguage = .arabic {
        didSet { persistSettings() }
    }
    @Published var theme: ChillioThemeID = .blurish {
        didSet { persistSettings() }
    }
    @Published var playerEngine: PlayerEngineMode = .autoDual {
        didSet { persistSettings() }
    }
    @Published var subtitleAppearance: SubtitleAppearance = SubtitleAppearance() {
        didSet { persistSettings() }
    }
    @Published var posterRatingDisplay: PosterRatingDisplay = .allBadges {
        didSet { persistSettings() }
    }
    @Published var tmdbAPIKey: String = "" {
        didSet { persistSettings() }
    }
    @Published var openSubtitlesAPIKey: String = "" {
        didSet { persistSettings() }
    }

    // Active Playback Request
    struct PlaybackSession: Identifiable {
        let id = UUID()
        var item: MediaItem
        var selectedStream: StreamCandidate
        var episode: SeriesEpisode?
        var startPositionSeconds: Double = 0
    }
    @Published var activePlayback: PlaybackSession?
    @Published var multiViewChannels: [MediaItem] = []

    // Underlying Services
    let xtreamClient = XtreamCodesClient()
    let stremioClient = StremioAddonClient()
    let debridClient = RealDebridClient()
    let tmdbService = TMDBService()
    let subtitlesService = OpenSubtitlesService()
    let cloudSync = CloudSyncService()
    let pairingServer = CompanionPairingServer()

    private let storageKey = "chillio_tv_local_state_v1"

    struct PersistedState: Codable {
        var accounts: [SourceAccount]
        var profiles: [UserProfile]
        var language: AppLanguage
        var theme: ChillioThemeID
        var playerEngine: PlayerEngineMode
        var subtitleAppearance: SubtitleAppearance
        var posterRatingDisplay: PosterRatingDisplay
        var tmdbAPIKey: String
        var openSubtitlesAPIKey: String
    }

    init() {
        loadPersistedState()
        if profiles.isEmpty {
            profiles = Self.defaultProfiles()
        }
        if allItems.isEmpty {
            let demo = Self.makeBuiltInShowcaseCatalog()
            allItems = demo.items
            epgByChannel = demo.epg
        }

        pairingServer.onReceiveSubmission = { [weak self] submission in
            guard let self else { return }
            self.handleMobilePairedSubmission(submission)
        }
    }

    var isArabic: Bool {
        language == .arabic
    }

    // MARK: - Filtered & Smart Discovery Shelves

    var visibleItems: [MediaItem] {
        guard let profile = activeProfile else { return allItems }
        return allItems.filter { item in
            if (profile.isKidsProfile || profile.hideAdultContent) && item.isAdult {
                return false
            }
            if profile.hiddenCategories.contains(item.groupCategory) {
                return false
            }
            return true
        }
    }

    var liveChannels: [MediaItem] {
        visibleItems
            .filter { $0.kind == .liveChannel }
            .sorted { ($0.channelNumber ?? 9999) < ($1.channelNumber ?? 9999) }
    }

    var movies: [MediaItem] {
        visibleItems.filter { $0.kind == .movie }
    }

    var seriesList: [MediaItem] {
        visibleItems.filter { $0.kind == .series }
    }

    var favoriteItems: [MediaItem] {
        guard let favs = activeProfile?.favoriteIDs else { return [] }
        return visibleItems.filter { favs.contains($0.id) }
    }

    var continueWatchingItems: [(item: MediaItem, progress: WatchProgress)] {
        guard let history = activeProfile?.watchHistory else { return [] }
        let sorted = history.values
            .filter { $0.fractionCompleted > 0.03 && !$0.isWatched }
            .sorted { $0.updatedAt > $1.updatedAt }
        return sorted.compactMap { prog in
            guard let media = visibleItems.first(where: { $0.id == prog.mediaID }) else { return nil }
            return (media, prog)
        }
    }

    var trendingItems: [MediaItem] {
        visibleItems
            .filter { $0.kind != .liveChannel }
            .sorted { ($0.ratingIMDb ?? 0) > ($1.ratingIMDb ?? 0) }
    }

    func genreShelves(for kind: MediaKind? = nil) -> [(genre: String, items: [MediaItem])] {
        let base = visibleItems.filter { item in
            if let kind { return item.kind == kind }
            return item.kind != .liveChannel
        }
        var grouped: [String: [MediaItem]] = [:]
        for item in base {
            let tags = item.genres.isEmpty ? [item.groupCategory] : item.genres
            for tag in tags where !tag.isEmpty {
                grouped[tag, default: []].append(item)
            }
        }
        return grouped
            .map { (genre: $0.key, items: $0.value) }
            .filter { !$0.items.isEmpty }
            .sorted { $0.items.count > $1.items.count }
    }

    func currentProgram(for channel: MediaItem, at date: Date = Date()) -> EPGProgram? {
        guard let key = channel.epgChannelID, let schedule = epgByChannel[key] else { return nil }
        return schedule.first { $0.isCurrentlyAiring(at: date) }
    }

    func nextProgram(for channel: MediaItem, at date: Date = Date()) -> EPGProgram? {
        guard let key = channel.epgChannelID, let schedule = epgByChannel[key] else { return nil }
        return schedule.first { $0.startTime > date }
    }

    // MARK: - Profile Actions (Favorites, Watch Progress, PIN)

    func selectProfile(_ profile: UserProfile) {
        activeProfile = profile
        if multiViewChannels.isEmpty {
            multiViewChannels = Array(liveChannels.prefix(4))
        }
    }

    func addProfile(name: String, avatarSymbol: String, accentHex: String, pinCode: String?, isKids: Bool) {
        let cleanPIN = (pinCode?.trimmingCharacters(in: .whitespaces).isEmpty == false) ? pinCode : nil
        let newProfile = UserProfile(
            name: name,
            avatarSymbol: avatarSymbol,
            accentHex: accentHex,
            pinCode: cleanPIN,
            isKidsProfile: isKids,
            hideAdultContent: true
        )
        profiles.append(newProfile)
        persistSettings()
    }

    func isFavorite(_ item: MediaItem) -> Bool {
        activeProfile?.favoriteIDs.contains(item.id) ?? false
    }

    func toggleFavorite(_ item: MediaItem) {
        guard var profile = activeProfile,
              let idx = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        if profile.favoriteIDs.contains(item.id) {
            profile.favoriteIDs.remove(item.id)
        } else {
            profile.favoriteIDs.insert(item.id)
        }
        profiles[idx] = profile
        activeProfile = profile
        persistSettings()
    }

    func isWatched(_ item: MediaItem, episodeID: String? = nil) -> Bool {
        let key = episodeID.map { "\(item.id)::\($0)" } ?? item.id
        return activeProfile?.watchHistory[key]?.isWatched ?? false
    }

    func updateWatchProgress(
        for item: MediaItem,
        episode: SeriesEpisode?,
        positionSeconds: Double,
        durationSeconds: Double
    ) {
        guard var profile = activeProfile,
              let idx = profiles.firstIndex(where: { $0.id == profile.id }),
              durationSeconds > 5 else { return }

        let prog = WatchProgress(
            mediaID: item.id,
            episodeID: episode?.id,
            episodeLabel: episode.map { "S\($0.seasonNumber):E\($0.episodeNumber)" },
            positionSeconds: positionSeconds,
            durationSeconds: durationSeconds,
            updatedAt: Date()
        )
        profile.watchHistory[prog.id] = prog
        profiles[idx] = profile
        activeProfile = profile
        persistSettings()
    }

    // MARK: - Playback Triggers

    func startPlayback(item: MediaItem, stream: StreamCandidate? = nil, episode: SeriesEpisode? = nil) {
        if let episode {
            let epStream = StreamCandidate(
                id: episode.id,
                sourceID: item.primarySourceID,
                sourceName: "Series",
                title: episode.title,
                url: episode.streamURL,
                qualityBadge: "HD",
                codecBadge: episode.containerExtension?.uppercased(),
                containerExtension: episode.containerExtension
            )
            let savedPos = activeProfile?.watchHistory["\(item.id)::\(episode.id)"]?.positionSeconds ?? 0
            activePlayback = PlaybackSession(
                item: item,
                selectedStream: epStream,
                episode: episode,
                startPositionSeconds: savedPos
            )
            return
        }

        guard let chosen = stream ?? item.streams.first else { return }
        let savedPos = (item.kind == .liveChannel) ? 0 : (activeProfile?.watchHistory[item.id]?.positionSeconds ?? 0)
        activePlayback = PlaybackSession(
            item: item,
            selectedStream: chosen,
            episode: nil,
            startPositionSeconds: savedPos
        )
    }

    // MARK: - Source Synchronization & Unified Deduplication

    func addAccount(_ account: SourceAccount) {
        accounts.append(account)
        persistSettings()
        Task {
            await syncAllSources()
        }
    }

    func removeAccount(_ account: SourceAccount) {
        accounts.removeAll { $0.id == account.id }
        persistSettings()
        Task {
            await syncAllSources()
        }
    }

    func syncAllSources() async {
        let enabledAccounts = accounts.filter(\.isEnabled)
        guard !enabledAccounts.isEmpty else { return }

        isSyncing = true
        lastErrorMessage = nil
        var collected: [MediaItem] = []
        var mergedEPG: [String: [EPGProgram]] = epgByChannel

        for idx in accounts.indices where accounts[idx].isEnabled {
            let acc = accounts[idx]
            do {
                switch acc.type {
                case .xtreamCodes:
                    let items = try await xtreamClient.syncAllContent(for: acc)
                    collected.append(contentsOf: items)
                case .m3uPlaylist:
                    let parsed = try await M3UParser.fetchAndParse(from: acc.serverURL, account: acc)
                    collected.append(contentsOf: parsed.items)
                    let epgTarget = acc.epgURL.isEmpty ? (parsed.discoveredEPGURL ?? "") : acc.epgURL
                    if !epgTarget.isEmpty,
                       let schedule = try? await XMLTVParser.fetchAndParse(urlString: epgTarget) {
                        for (k, v) in schedule { mergedEPG[k] = v }
                    }
                case .stremioAddon:
                    let items = try await stremioClient.syncCatalogs(account: acc)
                    collected.append(contentsOf: items)
                case .realDebrid:
                    let items = try await debridClient.fetchCloudDownloads(account: acc)
                    collected.append(contentsOf: items)
                }

                if !acc.epgURL.isEmpty,
                   let schedule = try? await XMLTVParser.fetchAndParse(urlString: acc.epgURL) {
                    for (k, v) in schedule { mergedEPG[k] = v }
                }
                accounts[idx].lastSyncedAt = Date()
            } catch {
                lastErrorMessage = "\(acc.name): \(error.localizedDescription)"
            }
        }

        if !collected.isEmpty {
            allItems = Self.unifyAndDeduplicate(collected)
            epgByChannel = mergedEPG
        }
        isSyncing = false
        persistSettings()
        await cloudSync.pushToCloud(accounts: accounts, profiles: profiles)
    }

    func enrichIfNeeded(_ item: MediaItem) async -> MediaItem {
        var working = item

        // Load Xtream series episodes on demand if needed
        if working.kind == .series,
           working.seasons.isEmpty,
           let sid = working.xtreamStreamID,
           let account = accounts.first(where: { $0.id == working.primarySourceID && $0.type == .xtreamCodes }),
           let loadedSeasons = try? await xtreamClient.fetchSeriesSeasons(account: account, seriesID: sid) {
            working.seasons = loadedSeasons
        }

        // Resolve Stremio streams if item came from or matches an IMDb ID
        if let imdb = working.imdbID {
            for addonAcc in accounts where addonAcc.type == .stremioAddon && addonAcc.isEnabled {
                if let extraStreams = try? await stremioClient.resolveStreams(
                    account: addonAcc,
                    mediaKind: working.kind,
                    contentID: imdb
                ) {
                    let existingIDs = Set(working.streams.map(\.id))
                    for candidate in extraStreams where !existingIDs.contains(candidate.id) {
                        working.streams.append(candidate)
                    }
                }
            }
        }

        // Enrich metadata via TMDB if key is configured
        if !tmdbAPIKey.isEmpty {
            working = await tmdbService.enrich(item: working, apiKey: tmdbAPIKey, language: language)
        }

        if let index = allItems.firstIndex(where: { $0.id == working.id }) {
            allItems[index] = working
        }
        return working
    }

    /// Merges duplicate Movies/Series across multiple IPTV / Stremio / Debrid accounts into unified multi-version items.
    private static func unifyAndDeduplicate(_ rawItems: [MediaItem]) -> [MediaItem] {
        var liveList: [MediaItem] = []
        var unifiedMap: [String: MediaItem] = [:]
        var orderedKeys: [String] = []

        for item in rawItems {
            if item.kind == .liveChannel {
                liveList.append(item)
                continue
            }
            let key = item.normalizedDedupeKey
            if var existing = unifiedMap[key] {
                let knownURLs = Set(existing.streams.map(\.url))
                for s in item.streams where !knownURLs.contains(s.url) {
                    existing.streams.append(s)
                }
                if existing.posterURL == nil { existing.posterURL = item.posterURL }
                if existing.backdropURL == nil { existing.backdropURL = item.backdropURL }
                if existing.imdbID == nil { existing.imdbID = item.imdbID }
                if existing.tmdbID == nil { existing.tmdbID = item.tmdbID }
                unifiedMap[key] = existing
            } else {
                unifiedMap[key] = item
                orderedKeys.append(key)
            }
        }
        return liveList + orderedKeys.compactMap { unifiedMap[$0] }
    }

    private func handleMobilePairedSubmission(_ submission: PairedSourceSubmission) {
        if let tmdb = submission.tmdbKey, !tmdb.isEmpty {
            tmdbAPIKey = tmdb
        }
        if let osKey = submission.openSubtitlesKey, !osKey.isEmpty {
            openSubtitlesAPIKey = osKey
        }
        let sourceType = SourceType(rawValue: submission.type) ?? .xtreamCodes
        if !submission.serverURL.isEmpty || !(submission.apiToken ?? "").isEmpty {
            let acc = SourceAccount(
                name: submission.name,
                type: sourceType,
                serverURL: submission.serverURL,
                username: submission.username ?? "",
                password: submission.password ?? "",
                apiToken: submission.apiToken ?? "",
                epgURL: submission.epgURL ?? ""
            )
            addAccount(acc)
        }
    }

    // MARK: - Persistence

    private func persistSettings() {
        let state = PersistedState(
            accounts: accounts,
            profiles: profiles,
            language: language,
            theme: theme,
            playerEngine: playerEngine,
            subtitleAppearance: subtitleAppearance,
            posterRatingDisplay: posterRatingDisplay,
            tmdbAPIKey: tmdbAPIKey,
            openSubtitlesAPIKey: openSubtitlesAPIKey
        )
        if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    private func loadPersistedState() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(PersistedState.self, from: data) else {
            return
        }
        accounts = decoded.accounts
        profiles = decoded.profiles
        language = decoded.language
        theme = decoded.theme
        playerEngine = decoded.playerEngine
        subtitleAppearance = decoded.subtitleAppearance
        posterRatingDisplay = decoded.posterRatingDisplay
        tmdbAPIKey = decoded.tmdbAPIKey
        openSubtitlesAPIKey = decoded.openSubtitlesAPIKey
    }

    // MARK: - Built-in Default Profiles & Open Showcase Streams

    static func defaultProfiles() -> [UserProfile] {
        [
            UserProfile(
                name: "العائلة",
                avatarSymbol: "sparkles.tv.fill",
                accentHex: "#38BDF8",
                pinCode: nil,
                isKidsProfile: false
            ),
            UserProfile(
                name: "السينما VIP",
                avatarSymbol: "film.stack.fill",
                accentHex: "#F59E0B",
                pinCode: "1234",
                isKidsProfile: false
            ),
            UserProfile(
                name: "الأطفال",
                avatarSymbol: "face.smiling.inverse",
                accentHex: "#34D399",
                pinCode: nil,
                isKidsProfile: true
            )
        ]
    }

    static func makeBuiltInShowcaseCatalog() -> (items: [MediaItem], epg: [String: [EPGProgram]]) {
        let demoSourceID = UUID()
        let appleBipBopHLS = URL(string: "https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8")!
        let sintelHLS = URL(string: "https://bitdash-a.akamaihd.net/content/sintel/hls/playlist.m3u8")!
        let tearsMP4 = URL(string: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/TearsOfSteel.mp4")!
        let bunnyMP4 = URL(string: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/BigBuckBunny.mp4")!

        let live1 = MediaItem(
            id: "demo-live-1",
            primarySourceID: demoSourceID,
            kind: .liveChannel,
            title: "Chillio Sports 4K HDR",
            originalTitle: nil,
            overview: "البث الرياضي المباشر فائق الوضوح مع استوديو تحليلي مباشر.",
            groupCategory: "الرياضة المباشرة",
            genres: ["Sports"],
            posterURL: nil,
            backdropURL: nil,
            logoURL: nil,
            releaseYear: nil,
            durationMinutes: nil,
            ratingIMDb: nil,
            ratingRottenTomatoes: nil,
            ratingTMDB: nil,
            tmdbID: nil,
            imdbID: nil,
            channelNumber: 101,
            epgChannelID: "chillio.sports.1",
            catchupDays: 7,
            xtreamStreamID: 101,
            streams: [
                StreamCandidate(id: "s-live-1a", sourceID: demoSourceID, sourceName: "Primary Xtream", title: "Sports 4K HLS", url: sintelHLS, qualityBadge: "4K", codecBadge: "HDR", containerExtension: "m3u8"),
                StreamCandidate(id: "s-live-1b", sourceID: demoSourceID, sourceName: "Backup M3U", title: "Sports 1080p", url: appleBipBopHLS, qualityBadge: "1080p", codecBadge: "HEVC", containerExtension: "m3u8")
            ]
        )

        let live2 = MediaItem(
            id: "demo-live-2",
            primarySourceID: demoSourceID,
            kind: .liveChannel,
            title: "Chillio News Arabia HD",
            originalTitle: nil,
            overview: "تغطية إخبارية متواصلة على مدار الساعة.",
            groupCategory: "الأخبار",
            genres: ["News"],
            posterURL: nil,
            backdropURL: nil,
            logoURL: nil,
            releaseYear: nil,
            durationMinutes: nil,
            ratingIMDb: nil,
            ratingRottenTomatoes: nil,
            ratingTMDB: nil,
            tmdbID: nil,
            imdbID: nil,
            channelNumber: 102,
            epgChannelID: "chillio.news.2",
            catchupDays: 3,
            xtreamStreamID: 102,
            streams: [
                StreamCandidate(id: "s-live-2", sourceID: demoSourceID, sourceName: "Primary Xtream", title: "News HD", url: appleBipBopHLS, qualityBadge: "1080p", codecBadge: "HLS", containerExtension: "m3u8")
            ]
        )

        let live3 = MediaItem(
            id: "demo-live-3",
            primarySourceID: demoSourceID,
            kind: .liveChannel,
            title: "Chillio Documentary UHD",
            originalTitle: nil,
            overview: "أفلام وثائقية عن الطبيعة والفضاء والتكنولوجيا.",
            groupCategory: "وثائقي",
            genres: ["Documentary"],
            posterURL: nil,
            backdropURL: nil,
            logoURL: nil,
            releaseYear: nil,
            durationMinutes: nil,
            ratingIMDb: nil,
            ratingRottenTomatoes: nil,
            ratingTMDB: nil,
            tmdbID: nil,
            imdbID: nil,
            channelNumber: 103,
            epgChannelID: "chillio.doc.3",
            catchupDays: 5,
            xtreamStreamID: 103,
            streams: [
                StreamCandidate(id: "s-live-3", sourceID: demoSourceID, sourceName: "Primary Xtream", title: "Doc UHD", url: sintelHLS, qualityBadge: "4K", codecBadge: "HLS", containerExtension: "m3u8")
            ]
        )

        let live4 = MediaItem(
            id: "demo-live-4",
            primarySourceID: demoSourceID,
            kind: .liveChannel,
            title: "Chillio Kids Junior",
            originalTitle: nil,
            overview: "برامج رسوم متحركة وترفيه عائلي آمن للأطفال.",
            groupCategory: "أطفال",
            genres: ["Kids"],
            posterURL: nil,
            backdropURL: nil,
            logoURL: nil,
            releaseYear: nil,
            durationMinutes: nil,
            ratingIMDb: nil,
            ratingRottenTomatoes: nil,
            ratingTMDB: nil,
            tmdbID: nil,
            imdbID: nil,
            channelNumber: 104,
            epgChannelID: "chillio.kids.4",
            catchupDays: 2,
            xtreamStreamID: 104,
            streams: [
                StreamCandidate(id: "s-live-4", sourceID: demoSourceID, sourceName: "Primary Xtream", title: "Kids HD", url: bunnyMP4, qualityBadge: "HD", codecBadge: "MP4", containerExtension: "mp4")
            ]
        )

        let movie1 = MediaItem(
            id: "demo-movie-sintel",
            primarySourceID: demoSourceID,
            kind: .movie,
            title: "Sintel: The Dragon Quest",
            originalTitle: "Sintel",
            overview: "رحلة ملحمية في عالم خيالي تبحث فيها البطلة عن تنينها الصغير عبر الجبال الجليدية والمدن القديمة بتقنية 4K Dolby Vision.",
            groupCategory: "أفلام الخيال والمغامرة",
            genres: ["مغامرة", "فانتازيا", "أنيميشن"],
            posterURL: nil,
            backdropURL: nil,
            logoURL: nil,
            releaseYear: "2025",
            durationMinutes: 98,
            ratingIMDb: 8.6,
            ratingRottenTomatoes: 94,
            ratingTMDB: 8.4,
            tmdbID: 45745,
            imdbID: "tt1727587",
            channelNumber: nil,
            epgChannelID: nil,
            catchupDays: nil,
            xtreamStreamID: nil,
            streams: [
                StreamCandidate(id: "m-sintel-1", sourceID: demoSourceID, sourceName: "Xtream VIP", title: "4K Dolby Vision • Atmos", url: sintelHLS, qualityBadge: "4K", codecBadge: "HDR", containerExtension: "m3u8"),
                StreamCandidate(id: "m-sintel-2", sourceID: demoSourceID, sourceName: "Real-Debrid+", title: "1080p BluRay Remux", url: tearsMP4, qualityBadge: "1080p", codecBadge: "REMUX", containerExtension: "mp4")
            ],
            cast: [
                CastMember(id: "c1", name: "Halina Reijn", character: "Sintel", profileImageURL: nil),
                CastMember(id: "c2", name: "Thom Hoffman", character: "Shaman", profileImageURL: nil)
            ]
        )

        let movie2 = MediaItem(
            id: "demo-movie-tears",
            primarySourceID: demoSourceID,
            kind: .movie,
            title: "Tears of Steel: Amsterdam 2080",
            originalTitle: "Tears of Steel",
            overview: "فريق من العلماء والمقاتلين في أمستردام المستقبلية يحاولون إنقاذ الكوكب من روبوتات خارقة عبر إعادة بناء ذاكرة الماضي.",
            groupCategory: "خيال علمي",
            genres: ["خيال علمي", "أكشن"],
            posterURL: nil,
            backdropURL: nil,
            logoURL: nil,
            releaseYear: "2026",
            durationMinutes: 114,
            ratingIMDb: 8.2,
            ratingRottenTomatoes: 91,
            ratingTMDB: 8.1,
            tmdbID: 136631,
            imdbID: "tt2285752",
            channelNumber: nil,
            epgChannelID: nil,
            catchupDays: nil,
            xtreamStreamID: nil,
            streams: [
                StreamCandidate(id: "m-tears-1", sourceID: demoSourceID, sourceName: "Real-Debrid+", title: "4K UHD HEVC", url: tearsMP4, qualityBadge: "4K", codecBadge: "HEVC", containerExtension: "mp4")
            ],
            cast: [
                CastMember(id: "c3", name: "Derek de Lint", character: "Old Thom", profileImageURL: nil),
                CastMember(id: "c4", name: " Sergio Hasselbaink", character: "Barley", profileImageURL: nil)
            ]
        )

        let series1 = MediaItem(
            id: "demo-series-horizon",
            primarySourceID: demoSourceID,
            kind: .series,
            title: "Chronicles of the Horizon",
            originalTitle: "Chronicles of the Horizon",
            overview: "مسلسل تشويق وخيال علمي يتتبع طاقم محطة مدارية يكتشف إشارات مشفرة قادمة من مجرة بعيدة.",
            groupCategory: "مسلسلات حصرية",
            genres: ["دراما", "خيال علمي", "غموض"],
            posterURL: nil,
            backdropURL: nil,
            logoURL: nil,
            releaseYear: "2026",
            durationMinutes: 52,
            ratingIMDb: 8.9,
            ratingRottenTomatoes: 96,
            ratingTMDB: 8.8,
            tmdbID: nil,
            imdbID: nil,
            channelNumber: nil,
            epgChannelID: nil,
            catchupDays: nil,
            xtreamStreamID: nil,
            streams: [],
            seasons: [
                SeriesSeason(
                    seasonNumber: 1,
                    name: "الموسم 1",
                    posterURL: nil,
                    episodes: [
                        SeriesEpisode(id: "ep-101", seasonNumber: 1, episodeNumber: 1, title: "الإشارة الأولى", overview: "التقاط تردد غامض يغير مسار المهمة المدارية بالكامل.", stillURL: nil, durationSeconds: 3120, airDate: "2026-03-14", rating: 8.8, streamURL: sintelHLS, containerExtension: "m3u8"),
                        SeriesEpisode(id: "ep-102", seasonNumber: 1, episodeNumber: 2, title: "خلف حزام الصمت", overview: "انقطاع الاتصال بالأرض وبدء العد التنازلي للطوارئ.", stillURL: nil, durationSeconds: 2980, airDate: "2026-03-21", rating: 9.1, streamURL: tearsMP4, containerExtension: "mp4"),
                        SeriesEpisode(id: "ep-103", seasonNumber: 1, episodeNumber: 3, title: "نقطة العبور", overview: "اكتشاف سر المخطوطة الرقمية داخل المختبر المركزي.", stillURL: nil, durationSeconds: 3250, airDate: "2026-03-28", rating: 9.3, streamURL: bunnyMP4, containerExtension: "mp4")
                    ]
                )
            ]
        )

        // Generate 24h rolling EPG around current time
        let now = Date()
        let baseHour = Calendar.current.date(bySetting: .minute, value: 0, of: now) ?? now
        var epg: [String: [EPGProgram]] = [:]
        let sampleChannels = [
            ("chillio.sports.1", ["استوديو الدوري الأوروبي المباشر", "نهائي الكأس - بث مباشر 4K", "ملخص أهداف الأسبوع", "وثائقي أساطير الملاعب"]),
            ("chillio.news.2", ["نشرة الأخبار العالمية", "الاقتصاد والأسواق اليوم", "ملفات التكنولوجيا والذكاء الاصطناعي", "حوار المساء المباشر"]),
            ("chillio.doc.3", ["أسرار المحيطات العميقة", "رحلة إلى تلسكوب جيمس ويب", "عجائب الهندسة الحديثة", "الحياة البرية في أفريقيا"]),
            ("chillio.kids.4", ["مغامرات الأرنب الشجاع", "عالم العلوم الممتع", "قصص ما قبل النوم", "أبطال الفضاء الصغار"])
        ]

        for (chID, titles) in sampleChannels {
            var progs: [EPGProgram] = []
            for slot in -2..<8 {
                let start = baseHour.addingTimeInterval(Double(slot) * 3600)
                let end = start.addingTimeInterval(3600)
                let title = titles[((slot % titles.count) + titles.count) % titles.count]
                progs.append(
                    EPGProgram(
                        id: "\(chID)-\(slot)",
                        channelID: chID,
                        title: title,
                        description: "بث عالي الجودة مع دعم الإعادة الزمنية (Catch-up) والترجمة الفورية.",
                        category: "Live",
                        startTime: start,
                        endTime: end,
                        hasCatchup: slot < 0
                    )
                )
            }
            epg[chID] = progs
        }

        return ([live1, live2, live3, live4, movie1, movie2, series1], epg)
    }
}
