import Foundation
import SwiftUI

// MARK: - Source Account Types

enum SourceType: String, Codable, CaseIterable, Identifiable {
    case xtreamCodes = "xtream"
    case m3uPlaylist = "m3u"
    case stremioAddon = "stremio"
    case realDebrid = "real_debrid"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .xtreamCodes: return "Xtream Codes"
        case .m3uPlaylist: return "M3U / M3U8 Playlist"
        case .stremioAddon: return "Stremio / ChillLink Add-on"
        case .realDebrid: return "Real-Debrid Cloud"
        }
    }

    var iconName: String {
        switch self {
        case .xtreamCodes: return "server.rack"
        case .m3uPlaylist: return "list.bullet.rectangle.portrait"
        case .stremioAddon: return "puzzlepiece.extension.fill"
        case .realDebrid: return "icloud.and.arrow.down.fill"
        }
    }
}

struct SourceAccount: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var type: SourceType
    var serverURL: String
    var username: String = ""
    var password: String = ""
    var apiToken: String = ""
    var epgURL: String = ""
    var isEnabled: Bool = true
    var lastSyncedAt: Date?
    var expirationDate: Date?
    var maxConnections: Int?
}

// MARK: - Unified Media Models

enum MediaKind: String, Codable, CaseIterable, Hashable {
    case liveChannel = "live"
    case movie = "movie"
    case series = "series"
}

struct StreamCandidate: Identifiable, Codable, Hashable {
    var id: String
    var sourceID: UUID
    var sourceName: String
    var title: String
    var url: URL
    var qualityBadge: String // e.g., "4K", "1080p", "HD", "HLS", "TS"
    var codecBadge: String?  // e.g., "HEVC", "HDR", "AC3"
    var containerExtension: String?
    var userAgent: String?
    var infoHash: String?

    var requiresExtendedDecoder: Bool {
        let ext = (containerExtension ?? url.pathExtension).lowercased()
        if ["mkv", "ts", "avi", "flv", "webm"].contains(ext) {
            return true
        }
        let path = url.absoluteString.lowercased()
        return path.hasSuffix(".ts") || path.hasSuffix(".mkv")
    }
}

struct CastMember: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var character: String
    var profileImageURL: URL?
}

struct SeriesEpisode: Identifiable, Codable, Hashable {
    var id: String
    var seasonNumber: Int
    var episodeNumber: Int
    var title: String
    var overview: String
    var stillURL: URL?
    var durationSeconds: Int?
    var airDate: String?
    var rating: Double?
    var streamURL: URL
    var containerExtension: String?

    var formattedAirYear: String? {
        guard let airDate, airDate.count >= 4 else { return nil }
        return String(airDate.prefix(4))
    }
}

struct SeriesSeason: Identifiable, Codable, Hashable {
    var id: String { "season-\(seasonNumber)" }
    var seasonNumber: Int
    var name: String
    var posterURL: URL?
    var episodes: [SeriesEpisode]
}

struct MediaItem: Identifiable, Codable, Hashable {
    var id: String
    var primarySourceID: UUID
    var kind: MediaKind
    var title: String
    var originalTitle: String?
    var overview: String
    var groupCategory: String
    var genres: [String]
    var posterURL: URL?
    var backdropURL: URL?
    var logoURL: URL?
    var releaseYear: String?
    var durationMinutes: Int?
    var ratingIMDb: Double?
    var ratingRottenTomatoes: Int?
    var ratingTMDB: Double?
    var tmdbID: Int?
    var imdbID: String?
    var channelNumber: Int?
    var epgChannelID: String?
    var catchupDays: Int?
    var xtreamStreamID: Int?
    var isAdult: Bool = false
    var addedAt: Date?
    var streams: [StreamCandidate]
    var cast: [CastMember] = []
    var seasons: [SeriesSeason] = []
    var trailerYouTubeKey: String?

    var primaryStreamURL: URL? {
        streams.first?.url
    }

    var normalizedDedupeKey: String {
        if let imdbID, !imdbID.isEmpty { return "imdb:\(imdbID)" }
        if let tmdbID { return "tmdb:\(kind.rawValue):\(tmdbID)" }
        let cleaned = title
            .lowercased()
            .replacingOccurrences(of: #"\[.*?\]|\(.*?\)"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(kind.rawValue):\(cleaned):\(releaseYear ?? "")"
    }
}

// MARK: - Electronic Program Guide (EPG)

struct EPGProgram: Identifiable, Codable, Hashable {
    var id: String
    var channelID: String
    var title: String
    var description: String
    var category: String?
    var startTime: Date
    var endTime: Date
    var hasCatchup: Bool = false

    func isCurrentlyAiring(at date: Date = Date()) -> Bool {
        date >= startTime && date < endTime
    }

    func progress(at date: Date = Date()) -> Double {
        let total = endTime.timeIntervalSince(startTime)
        guard total > 0 else { return 0 }
        let elapsed = date.timeIntervalSince(startTime)
        return min(max(elapsed / total, 0), 1)
    }
}
