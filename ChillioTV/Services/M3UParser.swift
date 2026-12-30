import Foundation

// MARK: - High-Performance M3U / M3U8 Playlist Parser

struct M3UParseResult {
    var items: [MediaItem]
    var discoveredEPGURL: String?
}

enum M3UParser {
    /// Downloads and parses an M3U/M3U8 playlist into unified Live Channels, Movies, and Series.
    static func fetchAndParse(from urlString: String, account: SourceAccount) async throws -> M3UParseResult {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed) else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url, timeoutInterval: 35)
        request.setValue("ChillioTV/1.0 (tvOS)", forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: request)
        let content = String(decoding: data, as: UTF8.self)
        return parse(content: content, account: account)
    }

    static func parse(content: String, account: SourceAccount) -> M3UParseResult {
        var discoveredEPG: String?
        var pendingAttributes: [String: String] = [:]
        var pendingTitle = ""
        var pendingGroupOverride: String?
        var pendingUserAgent: String?

        var liveAndMovies: [MediaItem] = []
        var seriesBuckets: [String: (item: MediaItem, episodesBySeason: [Int: [SeriesEpisode]])] = [:]
        var autoChannelNumber = 1

        let episodeRegex = try? NSRegularExpression(
            pattern: #"(?i)^(.*?)[\s._\-]+S(\d{1,2})[\s._\-]*E(\d{1,3})"#,
            options: []
        )

        content.enumerateLines { rawLine, _ in
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { return }

            if line.hasPrefix("#EXTM3U") {
                let headerAttrs = parseAttributes(in: line)
                discoveredEPG = headerAttrs["url-tvg"] ?? headerAttrs["x-tvg-url"]
                return
            }

            if line.hasPrefix("#EXTGRP:") {
                pendingGroupOverride = String(line.dropFirst("#EXTGRP:".count)).trimmingCharacters(in: .whitespaces)
                return
            }

            if line.lowercased().hasPrefix("#extvlcopt:http-user-agent=") {
                pendingUserAgent = String(line.dropFirst("#extvlcopt:http-user-agent=".count))
                return
            }

            if line.hasPrefix("#EXTINF:") {
                pendingAttributes = parseAttributes(in: line)
                if let commaIndex = line.lastIndex(of: ",") {
                    pendingTitle = String(line[line.index(after: commaIndex)...])
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                } else {
                    pendingTitle = pendingAttributes["tvg-name"] ?? "Untitled Stream"
                }
                return
            }

            guard !line.hasPrefix("#"), let streamURL = URL(string: line) else { return }

            let title = pendingTitle.isEmpty ? (pendingAttributes["tvg-name"] ?? "Stream") : pendingTitle
            let group = pendingGroupOverride ?? pendingAttributes["group-title"] ?? "General"
            let logo = pendingAttributes["tvg-logo"].flatMap(URL.init(string:))
            let tvgID = pendingAttributes["tvg-id"]
            let chNo = pendingAttributes["tvg-chno"].flatMap(Int.init)
            let catchupDays = pendingAttributes["catchup-days"].flatMap(Int.init)

            defer {
                pendingAttributes = [:]
                pendingTitle = ""
                pendingGroupOverride = nil
                pendingUserAgent = nil
            }

            // Detect Series Episode pattern (e.g. "Severance S01E03")
            let nsRange = NSRange(title.startIndex..<title.endIndex, in: title)
            if let match = episodeRegex?.firstMatch(in: title, range: nsRange),
               let showRange = Range(match.range(at: 1), in: title),
               let sRange = Range(match.range(at: 2), in: title),
               let eRange = Range(match.range(at: 3), in: title) {
                let showName = String(title[showRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                let seasonNum = Int(title[sRange]) ?? 1
                let epNum = Int(title[eRange]) ?? 1
                let bucketKey = showName.lowercased()

                let episode = SeriesEpisode(
                    id: "\(account.id)-\(bucketKey)-s\(seasonNum)e\(epNum)",
                    seasonNumber: seasonNum,
                    episodeNumber: epNum,
                    title: title,
                    overview: "",
                    stillURL: logo,
                    durationSeconds: nil,
                    airDate: nil,
                    rating: nil,
                    streamURL: streamURL,
                    containerExtension: streamURL.pathExtension
                )

                if var existing = seriesBuckets[bucketKey] {
                    existing.episodesBySeason[seasonNum, default: []].append(episode)
                    seriesBuckets[bucketKey] = existing
                } else {
                    let baseItem = MediaItem(
                        id: "m3u-series-\(account.id)-\(bucketKey.hashValue)",
                        primarySourceID: account.id,
                        kind: .series,
                        title: showName,
                        originalTitle: showName,
                        overview: "",
                        groupCategory: group,
                        genres: [group],
                        posterURL: logo,
                        backdropURL: nil,
                        logoURL: nil,
                        releaseYear: nil,
                        durationMinutes: nil,
                        ratingIMDb: nil,
                        ratingRottenTomatoes: nil,
                        ratingTMDB: nil,
                        tmdbID: nil,
                        imdbID: nil,
                        channelNumber: nil,
                        epgChannelID: nil,
                        catchupDays: nil,
                        xtreamStreamID: nil,
                        streams: []
                    )
                    seriesBuckets[bucketKey] = (baseItem, [seasonNum: [episode]])
                }
                return
            }

            // Classify Movie vs Live Channel
            let ext = streamURL.pathExtension.lowercased()
            let lowerGroup = group.lowercased()
            let isVOD = ["mp4", "mkv", "avi"].contains(ext)
                || lowerGroup.contains("movie")
                || lowerGroup.contains("vod")
                || lowerGroup.contains("أفلام")

            let kind: MediaKind = isVOD ? .movie : .liveChannel
            let (cleanTitle, year) = XtreamCodesClient.extractCleanTitleAndYear(from: title)
            let assignedChannelNumber: Int? = (kind == .liveChannel) ? (chNo ?? {
                defer { autoChannelNumber += 1 }
                return autoChannelNumber
            }()) : nil

            let stream = StreamCandidate(
                id: "\(account.id)-m3u-\(streamURL.absoluteString.hashValue)",
                sourceID: account.id,
                sourceName: account.name,
                title: title,
                url: streamURL,
                qualityBadge: XtreamCodesClient.detectQualityBadge(from: title, fallback: isVOD ? "HD" : "LIVE"),
                codecBadge: ext.isEmpty ? nil : ext.uppercased(),
                containerExtension: ext.isEmpty ? nil : ext,
                userAgent: pendingUserAgent
            )

            liveAndMovies.append(
                MediaItem(
                    id: "m3u-\(kind.rawValue)-\(account.id)-\(stream.id)",
                    primarySourceID: account.id,
                    kind: kind,
                    title: kind == .movie ? cleanTitle : title,
                    originalTitle: title,
                    overview: "",
                    groupCategory: group,
                    genres: [group],
                    posterURL: kind == .movie ? logo : nil,
                    backdropURL: nil,
                    logoURL: kind == .liveChannel ? logo : nil,
                    releaseYear: year,
                    durationMinutes: nil,
                    ratingIMDb: nil,
                    ratingRottenTomatoes: nil,
                    ratingTMDB: nil,
                    tmdbID: nil,
                    imdbID: nil,
                    channelNumber: assignedChannelNumber,
                    epgChannelID: tvgID ?? title,
                    catchupDays: catchupDays,
                    xtreamStreamID: nil,
                    streams: [stream]
                )
            )
        }

        let assembledSeries: [MediaItem] = seriesBuckets.values.map { entry in
            var item = entry.item
            item.seasons = entry.episodesBySeason.keys.sorted().map { seasonNum in
                let sortedEps = (entry.episodesBySeason[seasonNum] ?? []).sorted { $0.episodeNumber < $1.episodeNumber }
                return SeriesSeason(
                    seasonNumber: seasonNum,
                    name: "Season \(seasonNum)",
                    posterURL: item.posterURL,
                    episodes: sortedEps
                )
            }
            return item
        }

        return M3UParseResult(items: liveAndMovies + assembledSeries, discoveredEPGURL: discoveredEPG)
    }

    private static func parseAttributes(in line: String) -> [String: String] {
        var result: [String: String] = [:]
        guard let regex = try? NSRegularExpression(pattern: #"([a-zA-Z0-9_\-]+)="([^"]*)""#) else {
            return result
        }
        let nsRange = NSRange(line.startIndex..<line.endIndex, in: line)
        for match in regex.matches(in: line, range: nsRange) {
            if let kRange = Range(match.range(at: 1), in: line),
               let vRange = Range(match.range(at: 2), in: line) {
                result[String(line[kRange]).lowercased()] = String(line[vRange])
            }
        }
        return result
    }
}
