import Foundation

enum TranslationEngine: String, CaseIterable, Identifiable {
    case apple, deepl
    var id: String { rawValue }
    var label: String {
        switch self {
        case .apple: "Apple (sur le Mac, gratuit)"
        case .deepl: "DeepL (clé API gratuite)"
        }
    }
}

/// Clés @AppStorage partagées.
enum SettingsKey {
    static let engine = "translationEngine"
    static let fontSize = "lyricsFontSize"
    static let translationScale = "translationScale"
    static let showOriginal = "showOriginal"
    static let blurInactive = "blurInactiveLines"
    static let syncOffset = "syncOffset"
    static let albumBackground = "albumBackground"
    static let libraryFavorites = "libraryFavorites"
    static let settingsTab = "settingsTab"
    static let cacheLimitMB = "cacheLimitMB"
    static let cacheMaxAgeDays = "cacheMaxAgeDays"
    static let myStationURL = "myStationURL"
}

enum SettingsDefault {
    static let fontSize: Double = 24
    static let translationScale: Double = 0.85
    static let syncOffset: Double = 0
}

/// Lecture des réglages hors des vues (valeurs par défaut si jamais modifiés).
enum Preferences {
    private static var d: UserDefaults { .standard }

    static var syncOffset: Double { d.object(forKey: SettingsKey.syncOffset) as? Double ?? SettingsDefault.syncOffset }
    static var cacheLimitMB: Int {
        let v = d.integer(forKey: SettingsKey.cacheLimitMB)
        return v > 0 ? v : CacheManager.defaultLimitMB
    }
    static var cacheMaxAgeDays: Int {
        let v = d.object(forKey: SettingsKey.cacheMaxAgeDays) as? Int ?? CacheManager.defaultMaxAgeDays
        // Anciens choix (6 mois, 1 an, jamais) : ramenés au maximum, 3 mois.
        guard CacheManager.maxAgeChoices.contains(where: { $0.days == v }) else {
            d.set(CacheManager.defaultMaxAgeDays, forKey: SettingsKey.cacheMaxAgeDays)
            return CacheManager.defaultMaxAgeDays
        }
        return v
    }
}
