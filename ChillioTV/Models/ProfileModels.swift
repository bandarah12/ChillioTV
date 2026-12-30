import Foundation
import SwiftUI

// MARK: - Household Profiles & Watch Progress

struct WatchProgress: Codable, Hashable, Identifiable {
    var id: String { episodeID.map { "\(mediaID)::\($0)" } ?? mediaID }
    var mediaID: String
    var episodeID: String?
    var episodeLabel: String?
    var positionSeconds: Double
    var durationSeconds: Double
    var updatedAt: Date

    var fractionCompleted: Double {
        guard durationSeconds > 0 else { return 0 }
        return min(max(positionSeconds / durationSeconds, 0), 1)
    }

    var isWatched: Bool {
        fractionCompleted >= 0.90
    }
}

struct ProgramReminder: Codable, Hashable, Identifiable {
    var id: String
    var channelID: String
    var channelName: String
    var programTitle: String
    var startTime: Date
}

struct UserProfile: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var avatarSymbol: String
    var accentHex: String
    var pinCode: String? // Optional 4-digit PIN for profile & parental lock
    var isKidsProfile: Bool = false
    var hideAdultContent: Bool = true
    var hiddenCategories: Set<String> = []
    var favoriteIDs: Set<String> = []
    var watchHistory: [String: WatchProgress] = [:]
    var reminders: [ProgramReminder] = []
    var preferredAudioLanguage: String = "ar"
    var preferredSubtitleLanguage: String = "ar"

    var isLocked: Bool {
        guard let pinCode else { return false }
        return !pinCode.isEmpty
    }
}
