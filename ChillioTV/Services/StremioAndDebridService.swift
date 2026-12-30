import Foundation

// MARK: - Stremio / ChillLink Add-on Client & Real-Debrid Cloud Service

actor StremioAddonClient {
    struct Manifest: Decodable {
        struct CatalogDescriptor: Decodable {
            let type: String
            let id: String
            let name: String?
        }
        let id: String
        let name: String
        let version: String?
        let catalogs: [CatalogDescriptor]?
    }

    private struct CatalogResponse: Decodable {
        let metas: [MetaPreview]?
    }

    private struct MetaPreview: Decodable {
        let id: String
        let type: String
        let name: String
        let poster: String?
        let background: String?
        let description: String?
        let releaseInfo: String?
        let imdbRating: String?
        let genres: [String]?
    }

    private struct StreamsResponse: Decodable {
        struct StreamEntry: Decodable {
            let name: String?
            let title: String?
            let url: String?
            let infoHash: String?
        }
        let streams: [StreamEntry]?
    }

    /// Normalizes `stremio://.../manifest.json` or bare addon URLs into clean HTTPS base URLs.
    static func normalizeBaseURL(_ raw: String) -> String {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.lowercased().hasPrefix("stremio://") {
            cleaned = "https://" + String(cleaned.dropFirst("stremio://".count))
        }
        if cleaned.lowercased().hasSuffix("/manifest.json") {
            cleaned = String(cleaned.dropLast("/manifest.json".count))
        }
        while cleaned.hasSuffix("/") {
            cleaned.removeLast()
        }
        return cleaned
    }

    func fetchManifest(from rawURL: String) async throws -> Manifest {
        let base = Self.normalizeBaseURL(rawURL)
        guard let url = URL(string: "\(base)/manifest.json") else {
            throw URLError(.badURL)
        }
        let (data, _) = try await URLSession.shared.data(from: url)
        return try JSONDecoder().decode(Manifest.self, from: data)
    }

    func syncCatalogs(account: SourceAccount) async throws -> [MediaItem] {
        let base = Self.normalizeBaseURL(account.serverURL)
        let manifest = try await fetchManifest(from: base)
        var aggregated: [MediaItem] = []

        for catalog in (manifest.catalogs ?? []).prefix(6) {
            guard ["movie", "series", "tv"].contains(catalog.type),
                  let url = URL(string: "\(base)/catalog/\(catalog.type)/\(catalog.id).json") else {
                continue
            }
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let decoded = try? JSONDecoder().decode(CatalogResponse.self, from: data) else {
                continue
            }

            for meta in decoded.metas ?? [] {
                let kind: MediaKind = meta.type == "series" ? .series : (meta.type == "tv" ? .liveChannel : .movie)
                let imdbID = meta.id.hasPrefix("tt") ? meta.id : nil
                aggregated.append(
                    MediaItem(
                        id: "stremio-\(account.id)-\(meta.id)",
                        primarySourceID: account.id,
                        kind: kind,
                        title: meta.name,
                        originalTitle: meta.name,
                        overview: meta.description ?? "",
                        groupCategory: catalog.name ?? manifest.name,
                        genres: meta.genres ?? [],
                        posterURL: meta.poster.flatMap(URL.init(string:)),
                        backdropURL: meta.background.flatMap(URL.init(string:)),
                        logoURL: nil,
                        releaseYear: meta.releaseInfo.map { String($0.prefix(4)) },
                        durationMinutes: nil,
                        ratingIMDb: meta.imdbRating.flatMap(Double.init),
                        ratingRottenTomatoes: nil,
                        ratingTMDB: nil,
                        tmdbID: nil,
                        imdbID: imdbID,
                        channelNumber: nil,
                        epgChannelID: nil,
                        catchupDays: nil,
                        xtreamStreamID: nil,
                        streams: []
                    )
                )
            }
        }
        return aggregated
    }

    func resolveStreams(
        account: SourceAccount,
        mediaKind: MediaKind,
        contentID: String
    ) async throws -> [StreamCandidate] {
        let base = Self.normalizeBaseURL(account.serverURL)
        let typeSegment = (mediaKind == .series) ? "series" : (mediaKind == .liveChannel ? "tv" : "movie")
        let encodedID = contentID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? contentID
        guard let url = URL(string: "\(base)/stream/\(typeSegment)/\(encodedID).json") else {
            return []
        }
        let (data, _) = try await URLSession.shared.data(from: url)
        let response = try JSONDecoder().decode(StreamsResponse.self, from: data)
        return (response.streams ?? []).enumerated().compactMap { idx, entry in
            let label = [entry.name, entry.title]
                .compactMap { $0?.replacingOccurrences(of: "\n", with: " • ") }
                .joined(separator: " — ")
            if let urlStr = entry.url, let directURL = URL(string: urlStr) {
                return StreamCandidate(
                    id: "\(account.id)-stremio-\(idx)",
                    sourceID: account.id,
                    sourceName: account.name,
                    title: label.isEmpty ? "Stremio Stream \(idx + 1)" : label,
                    url: directURL,
                    qualityBadge: XtreamCodesClient.detectQualityBadge(from: label, fallback: "ADDON"),
                    codecBadge: label.uppercased().contains("HDR") ? "HDR" : nil,
                    containerExtension: directURL.pathExtension,
                    infoHash: entry.infoHash
                )
            }
            return nil
        }
    }
}

// MARK: - Real-Debrid Cloud Service

actor RealDebridClient {
    private let baseAPI = "https://api.real-debrid.com/rest/1.0"

    struct UnrestrictedLink: Decodable {
        let id: String
        let filename: String
        let download: String
        let filesize: Int64?
    }

    struct DownloadEntry: Decodable {
        let id: String
        let filename: String
        let download: String
        let mimeType: String?
    }

    func unrestrict(link: String, apiToken: String) async throws -> URL {
        guard let url = URL(string: "\(baseAPI)/unrestrict/link") else {
            throw URLError(.badURL)
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer \(apiToken)", forHTTPHeaderField: "Authorization")
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let encoded = link.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? link
        req.httpBody = "link=\(encoded)".data(using: .utf8)

        let (data, _) = try await URLSession.shared.data(for: req)
        let decoded = try JSONDecoder().decode(UnrestrictedLink.self, from: data)
        guard let directURL = URL(string: decoded.download) else {
            throw URLError(.cannotParseResponse)
        }
        return directURL
    }

    func fetchCloudDownloads(account: SourceAccount) async throws -> [MediaItem] {
        guard !account.apiToken.isEmpty,
              let url = URL(string: "\(baseAPI)/downloads?limit=100") else {
            return []
        }
        var req = URLRequest(url: url)
        req.setValue("Bearer \(account.apiToken)", forHTTPHeaderField: "Authorization")
        let (data, _) = try await URLSession.shared.data(for: req)
        let items = try JSONDecoder().decode([DownloadEntry].self, from: data)

        return items.compactMap { entry in
            guard let streamURL = URL(string: entry.download) else { return nil }
            let (cleanTitle, year) = XtreamCodesClient.extractCleanTitleAndYear(from: entry.filename)
            let stream = StreamCandidate(
                id: "rd-\(entry.id)",
                sourceID: account.id,
                sourceName: "Real-Debrid",
                title: entry.filename,
                url: streamURL,
                qualityBadge: XtreamCodesClient.detectQualityBadge(from: entry.filename, fallback: "RD+"),
                codecBadge: "CLOUD",
                containerExtension: streamURL.pathExtension
            )
            return MediaItem(
                id: "rd-item-\(entry.id)",
                primarySourceID: account.id,
                kind: .movie,
                title: cleanTitle,
                originalTitle: entry.filename,
                overview: "Real-Debrid high-speed unrestricted cloud media.",
                groupCategory: "Real-Debrid Cloud",
                genres: ["Cloud"],
                posterURL: nil,
                backdropURL: nil,
                logoURL: nil,
                releaseYear: year,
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
                streams: [stream]
            )
        }
    }
}
