import Foundation

// MARK: - Bilingual Arabic (RTL) & English Localization Helper

enum L10n {
    static func t(_ ar: String, _ en: String, lang: AppLanguage) -> String {
        lang == .arabic ? ar : en
    }

    static func tabHome(_ l: AppLanguage) -> String { t("الرئيسية", "Home", lang: l) }
    static func tabLive(_ l: AppLanguage) -> String { t("البث المباشر", "Live TV", lang: l) }
    static func tabGuide(_ l: AppLanguage) -> String { t("دليل البرامج", "TV Guide", lang: l) }
    static func tabMovies(_ l: AppLanguage) -> String { t("الأفلام", "Movies", lang: l) }
    static func tabSeries(_ l: AppLanguage) -> String { t("المسلسلات", "Series", lang: l) }
    static func tabMultiView(_ l: AppLanguage) -> String { t("شاشات متعددة", "MultiView", lang: l) }
    static func tabSearch(_ l: AppLanguage) -> String { t("البحث الذكي", "Search", lang: l) }
    static func tabSources(_ l: AppLanguage) -> String { t("المصادر و QR", "Sources & QR", lang: l) }
    static func tabSettings(_ l: AppLanguage) -> String { t("الإعدادات", "Settings", lang: l) }

    static func whosWatching(_ l: AppLanguage) -> String { t("من يشاهد الآن؟", "Who's Watching?", lang: l) }
    static func continueWatching(_ l: AppLanguage) -> String { t("متابعة المشاهدة", "Continue Watching", lang: l) }
    static func trendingNow(_ l: AppLanguage) -> String { t("الأكثر رواجاً وتقييماً", "Trending & Top Rated", lang: l) }
    static func favoriteList(_ l: AppLanguage) -> String { t("قائمتي المفضلة", "My Favorites", lang: l) }
    static func liveChannels(_ l: AppLanguage) -> String { t("القنوات المباشرة", "Live Channels", lang: l) }
    static func playNow(_ l: AppLanguage) -> String { t("تشغيل الآن", "Play Now", lang: l) }
    static func switchProfile(_ l: AppLanguage) -> String { t("تبديل الملف الشخصي", "Switch Profile", lang: l) }
}
