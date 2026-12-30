import Foundation
import SwiftUI

// MARK: - Themes, Subtitle Customization, & Player Preferences

enum ChillioThemeID: String, Codable, CaseIterable, Identifiable {
    case blurish = "blurish"
    case midnight = "midnight"
    case cinema = "cinema"

    var id: String { rawValue }

    func localizedTitle(isArabic: Bool) -> String {
        switch self {
        case .blurish:
            return isArabic ? "بلوريش (زجاجي ديناميكي)" : "Blurish (Dynamic Glass)"
        case .midnight:
            return isArabic ? "ميدنايت (أسود OLED نقي)" : "Midnight (Pure OLED Black)"
        case .cinema:
            return isArabic ? "سينما (داكن دافئ)" : "Cinema (Warm Slate)"
        }
    }

    var backgroundColor: Color {
        switch self {
        case .blurish: return Color(red: 0.05, green: 0.07, blue: 0.11)
        case .midnight: return Color.black
        case .cinema: return Color(red: 0.07, green: 0.07, blue: 0.08)
        }
    }

    var cardSurfaceColor: Color {
        switch self {
        case .blurish: return Color.white.opacity(0.10)
        case .midnight: return Color.white.opacity(0.07)
        case .cinema: return Color(red: 0.14, green: 0.14, blue: 0.16)
        }
    }

    var accentColor: Color {
        switch self {
        case .blurish: return Color(red: 0.22, green: 0.74, blue: 0.97) // Sky Cyan
        case .midnight: return Color(red: 0.04, green: 0.52, blue: 1.00) // Apple System Blue
        case .cinema: return Color(red: 0.96, green: 0.65, blue: 0.14)   // Cinema Amber
        }
    }

    var usesDynamicBackdropBlur: Bool {
        self == .blurish
    }
}

enum SubtitleVerticalPosition: String, Codable, CaseIterable, Identifiable {
    case lowest = "lowest"
    case low = "low"
    case standard = "standard"
    case raised = "raised"

    var id: String { rawValue }

    var bottomPaddingPoints: CGFloat {
        switch self {
        case .lowest: return 36
        case .low: return 68
        case .standard: return 104
        case .raised: return 156
        }
    }

    func title(isArabic: Bool) -> String {
        switch self {
        case .lowest: return isArabic ? "أدنى الشاشة" : "Lowest"
        case .low: return isArabic ? "منخفض" : "Low"
        case .standard: return isArabic ? "قياسي" : "Standard"
        case .raised: return isArabic ? "مرتفع" : "Raised"
        }
    }
}

enum SubtitleBackgroundMode: String, Codable, CaseIterable, Identifiable {
    case none = "none"
    case transparent = "transparent"
    case solid = "solid"

    var id: String { rawValue }

    func title(isArabic: Bool) -> String {
        switch self {
        case .none: return isArabic ? "بدون خلفية" : "None"
        case .transparent: return isArabic ? "شفافة" : "Transparent"
        case .solid: return isArabic ? "داكنة مصمتة" : "Solid"
        }
    }
}

struct SubtitleAppearance: Codable, Hashable {
    var verticalPosition: SubtitleVerticalPosition = .standard
    var backgroundMode: SubtitleBackgroundMode = .transparent
    var fontSize: CGFloat = 42
}

enum PlayerEngineMode: String, Codable, CaseIterable, Identifiable {
    case autoDual = "auto_dual"
    case avPlayerOnly = "avplayer"
    case ksPlayerPreferred = "ksplayer"

    var id: String { rawValue }

    func title(isArabic: Bool) -> String {
        switch self {
        case .autoDual:
            return isArabic ? "تلقائي مزدوج (AVPlayer + KSPlayer)" : "Auto Dual (AVPlayer + KSPlayer)"
        case .avPlayerOnly:
            return isArabic ? "محرك Apple AVPlayer فقط" : "Apple AVPlayer Only"
        case .ksPlayerPreferred:
            return isArabic ? "تفضيل KSPlayer (FFmpeg / Metal)" : "Prefer KSPlayer (FFmpeg / Metal)"
        }
    }
}

enum PosterRatingDisplay: String, Codable, CaseIterable, Identifiable {
    case allBadges = "all"
    case imdbOnly = "imdb"
    case hidden = "hidden"

    var id: String { rawValue }
}

enum AppLanguage: String, Codable, CaseIterable, Identifiable {
    case arabic = "ar"
    case english = "en"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .arabic: return "العربية"
        case .english: return "English"
        }
    }

    var layoutDirection: LayoutDirection {
        self == .arabic ? .rightToLeft : .leftToRight
    }
}
