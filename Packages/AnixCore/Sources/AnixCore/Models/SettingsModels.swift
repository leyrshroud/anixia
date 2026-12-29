import Foundation

public enum AppThemeMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case dark
    case amoled
    case light
    case system

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .dark: return "Тёмная"
        case .amoled: return "AMOLED"
        case .light: return "Светлая"
        case .system: return "Системная"
        }
    }
}

public enum AccentPreset: String, CaseIterable, Codable, Sendable, Identifiable {
    case anixDefault
    case crimson
    case violet
    case ocean
    case emerald
    case amber

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .anixDefault: return "Anixia"
        case .crimson: return "Алый"
        case .violet: return "Лаванда"
        case .ocean: return "Океан"
        case .emerald: return "Изумруд"
        case .amber: return "Янтарь"
        }
    }
}

public enum PreferredQuality: Int, CaseIterable, Codable, Sendable, Identifiable {
    case highest = -1
    case lowest = -2
    case auto = 0
    case q2160 = 2160
    case q1440 = 1440
    case q1080 = 1080
    case q720 = 720
    case q480 = 480
    case q360 = 360

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .highest: return "Максимальное"
        case .lowest: return "Минимальное"
        case .auto: return "Авто"
        case .q2160: return "2160p"
        case .q1440: return "1440p"
        case .q1080: return "1080p"
        case .q720: return "720p"
        case .q480: return "480p"
        case .q360: return "360p"
        }
    }

    public var subtitle: String? {
        switch self {
        case .highest: return "Лучшее из доступного у источника"
        case .lowest: return "Экономит трафик"
        case .auto: return "Подстраивается под скорость сети"
        default: return nil
        }
    }

    /// Fixed resolutions, highest first.
    public static var resolutions: [PreferredQuality] { [.q2160, .q1440, .q1080, .q720, .q480, .q360] }
}

public struct PlayerSettings: Codable, Equatable, Sendable {
    /// The jump length is picked for each episode.
    public static let automaticRewind = -1
    /// Choices for `rewindSeconds`; `0` hides the button.
    public static let rewindPresets: [Int] = [automaticRewind, 0, 30, 45, 60, 75, 80, 85, 90, 100, 120, 150, 180]

    public var preferredQuality: PreferredQuality
    public var autoPlayNext: Bool
    public var autoSkipOpening: Bool
    public var autoSkipEnding: Bool
    public var skipForwardSeconds: Int
    public var playbackSpeed: Double
    public var rememberSelection: Bool
    /// Jump over an opening or an ending without marks: seconds, `automaticRewind` or `0`.
    public var rewindSeconds: Int
    public var startInLandscape: Bool
    /// «Улучшение»: sharpens the picture on the fly (Anime4K).
    public var videoEnhancement: Bool

    public init(
        preferredQuality: PreferredQuality = .q720,
        autoPlayNext: Bool = true,
        autoSkipOpening: Bool = false,
        autoSkipEnding: Bool = false,
        skipForwardSeconds: Int = 10,
        playbackSpeed: Double = 1.0,
        rememberSelection: Bool = true,
        rewindSeconds: Int = PlayerSettings.automaticRewind,
        startInLandscape: Bool = false,
        videoEnhancement: Bool = false
    ) {
        self.preferredQuality = preferredQuality
        self.autoPlayNext = autoPlayNext
        self.autoSkipOpening = autoSkipOpening
        self.autoSkipEnding = autoSkipEnding
        self.skipForwardSeconds = skipForwardSeconds
        self.playbackSpeed = playbackSpeed
        self.rememberSelection = rememberSelection
        self.rewindSeconds = rewindSeconds
        self.startInLandscape = startInLandscape
        self.videoEnhancement = videoEnhancement
    }

    enum CodingKeys: String, CodingKey {
        case preferredQuality, autoPlayNext, autoSkipOpening, skipForwardSeconds
        case playbackSpeed, rememberSelection, rewindSeconds, startInLandscape
        case autoSkipEnding, videoEnhancement
    }

    private enum LegacyKeys: String, CodingKey {
        case openingSkipSeconds
    }

    /// Up to 11.2 the jump had a fixed length, 85 seconds unless changed.
    private static func rewindSeconds(legacy: Int) -> Int {
        legacy == 85 ? automaticRewind : normalizedRewind(legacy)
    }

    private static func normalizedRewind(_ seconds: Int) -> Int {
        seconds > 0 ? min(max(seconds, 30), 180) : max(seconds, automaticRewind)
    }

    /// Every field falls back to its default, so adding new settings never resets the old ones.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = PlayerSettings()
        preferredQuality = (try? c.decode(PreferredQuality.self, forKey: .preferredQuality)) ?? d.preferredQuality
        autoPlayNext = (try? c.decode(Bool.self, forKey: .autoPlayNext)) ?? d.autoPlayNext
        autoSkipOpening = (try? c.decode(Bool.self, forKey: .autoSkipOpening)) ?? d.autoSkipOpening
        skipForwardSeconds = (try? c.decode(Int.self, forKey: .skipForwardSeconds)) ?? d.skipForwardSeconds
        playbackSpeed = (try? c.decode(Double.self, forKey: .playbackSpeed)) ?? d.playbackSpeed
        rememberSelection = (try? c.decode(Bool.self, forKey: .rememberSelection)) ?? d.rememberSelection
        if let seconds = try? c.decode(Int.self, forKey: .rewindSeconds) {
            rewindSeconds = Self.normalizedRewind(seconds)
        } else if let old = try? decoder.container(keyedBy: LegacyKeys.self),
                  let seconds = try? old.decode(Int.self, forKey: .openingSkipSeconds) {
            rewindSeconds = Self.rewindSeconds(legacy: seconds)
        } else {
            rewindSeconds = d.rewindSeconds
        }
        startInLandscape = (try? c.decode(Bool.self, forKey: .startInLandscape)) ?? d.startInLandscape
        autoSkipEnding = (try? c.decode(Bool.self, forKey: .autoSkipEnding)) ?? d.autoSkipEnding
        videoEnhancement = (try? c.decode(Bool.self, forKey: .videoEnhancement)) ?? d.videoEnhancement
    }
}

public enum WatchTimeFormat: String, CaseIterable, Codable, Sendable, Identifiable {
    case daysAndHours
    case hours

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .daysAndHours: return "Дни и часы"
        case .hours: return "Только часы"
        }
    }
}

/// «Вид отображения релизов»: how release lists are laid out
/// on Home, «Моя вкладка», bookmarks, profile lists, collections and search.
public enum ReleaseViewType: Int, CaseIterable, Codable, Sendable, Identifiable {
    /// «Списком»: rows with a poster, title, episodes · rating and a description.
    case list = 0
    /// «Карточками»: 3-column poster grid.
    case cards = 1

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .list: return "Списком"
        case .cards: return "Карточками"
        }
    }
}

/// «Внешний вид»: start tabs, header plaque, profile stats format, dock style, list layout.
public struct AppearanceSettings: Codable, Equatable, Sendable {
    /// `HomeTabPreset.rawValue`; `nil` — reopen the last tab.
    public var homeDefaultTab: String?
    /// Bookmarks tab raw value; `nil` — reopen the last tab.
    public var bookmarksDefaultTab: String?
    public var showContinueWatching: Bool
    public var watchTimeFormat: WatchTimeFormat
    public var compactDock: Bool
    public var releaseViewType: ReleaseViewType
    /// Anixia's own layout: a search field in the header, the profile avatar takes the
    /// search button's place in the dock. Off by default (the Anixart layout).
    public var searchInHeader: Bool

    public init(
        homeDefaultTab: String? = nil,
        bookmarksDefaultTab: String? = nil,
        showContinueWatching: Bool = true,
        watchTimeFormat: WatchTimeFormat = .daysAndHours,
        compactDock: Bool = false,
        releaseViewType: ReleaseViewType = .cards,
        searchInHeader: Bool = false
    ) {
        self.homeDefaultTab = homeDefaultTab
        self.bookmarksDefaultTab = bookmarksDefaultTab
        self.showContinueWatching = showContinueWatching
        self.watchTimeFormat = watchTimeFormat
        self.compactDock = compactDock
        self.releaseViewType = releaseViewType
        self.searchInHeader = searchInHeader
    }

    enum CodingKeys: String, CodingKey {
        case homeDefaultTab, bookmarksDefaultTab, showContinueWatching, watchTimeFormat, compactDock
        case releaseViewType, searchInHeader
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        homeDefaultTab = try? c.decodeIfPresent(String.self, forKey: .homeDefaultTab)
        bookmarksDefaultTab = try? c.decodeIfPresent(String.self, forKey: .bookmarksDefaultTab)
        showContinueWatching = (try? c.decode(Bool.self, forKey: .showContinueWatching)) ?? true
        watchTimeFormat = (try? c.decode(WatchTimeFormat.self, forKey: .watchTimeFormat)) ?? .daysAndHours
        compactDock = (try? c.decode(Bool.self, forKey: .compactDock)) ?? false
        releaseViewType = (try? c.decode(ReleaseViewType.self, forKey: .releaseViewType)) ?? .cards
        searchInHeader = (try? c.decode(Bool.self, forKey: .searchInHeader)) ?? false
    }
}

public struct WatchProgress: Codable, Equatable, Identifiable, Sendable {
    public var id: Int { releaseId }
    public let releaseId: Int
    public let releaseTitle: String
    public let releaseImage: String
    public let voiceoverId: Int
    public let voiceoverName: String
    public let sourceId: Int
    public let sourceName: String
    public let episodePosition: Int
    public let episodeName: String
    public let seconds: Double
    public let duration: Double
    public let updatedAt: TimeInterval

    public init(
        releaseId: Int,
        releaseTitle: String,
        releaseImage: String,
        voiceoverId: Int,
        voiceoverName: String,
        sourceId: Int,
        sourceName: String,
        episodePosition: Int,
        episodeName: String,
        seconds: Double,
        duration: Double,
        updatedAt: TimeInterval = Date().timeIntervalSince1970
    ) {
        self.releaseId = releaseId
        self.releaseTitle = releaseTitle
        self.releaseImage = releaseImage
        self.voiceoverId = voiceoverId
        self.voiceoverName = voiceoverName
        self.sourceId = sourceId
        self.sourceName = sourceName
        self.episodePosition = episodePosition
        self.episodeName = episodeName
        self.seconds = seconds
        self.duration = duration
        self.updatedAt = updatedAt
    }

    public var fractionCompleted: Double {
        guard duration > 0 else { return 0 }
        return min(max(seconds / duration, 0), 1)
    }
}

public struct EpisodeSelection: Codable, Equatable, Sendable {
    public let voiceoverId: Int
    public let sourceId: Int

    public init(voiceoverId: Int, sourceId: Int) {
        self.voiceoverId = voiceoverId
        self.sourceId = sourceId
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    public static let defaultAPIBaseURL = "https://api-s.anixsekai.com"
    public static let apiMirrorPresets: [String] = [
        "https://api-s.anixsekai.com",
        "https://api.anixsekai.com",
    ]

    public var theme: AppThemeMode
    public var accent: AccentPreset
    public var apiBaseURL: String
    public var player: PlayerSettings
    public var appearance: AppearanceSettings
    public var listsAsGrid: Bool
    public var searchHistory: [String]
    public var customMyTabFilter: FilterRequest?
    public var customMyTabTitle: String?

    public init(
        theme: AppThemeMode = .dark,
        accent: AccentPreset = .anixDefault,
        apiBaseURL: String = AppSettings.defaultAPIBaseURL,
        player: PlayerSettings = PlayerSettings(),
        appearance: AppearanceSettings = AppearanceSettings(),
        listsAsGrid: Bool = true,
        searchHistory: [String] = [],
        customMyTabFilter: FilterRequest? = nil,
        customMyTabTitle: String? = nil
    ) {
        self.theme = theme
        self.accent = accent
        self.apiBaseURL = apiBaseURL
        self.player = player
        self.appearance = appearance
        self.listsAsGrid = listsAsGrid
        self.searchHistory = searchHistory
        self.customMyTabFilter = customMyTabFilter
        self.customMyTabTitle = customMyTabTitle
    }

    enum CodingKeys: String, CodingKey {
        case theme, accent, apiBaseURL, player, appearance, listsAsGrid, searchHistory, customMyTabFilter, customMyTabTitle
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.theme = (try? c.decode(AppThemeMode.self, forKey: .theme)) ?? .dark
        self.accent = (try? c.decode(AccentPreset.self, forKey: .accent)) ?? .anixDefault
        self.apiBaseURL = (try? c.decode(String.self, forKey: .apiBaseURL)) ?? AppSettings.defaultAPIBaseURL
        self.player = (try? c.decode(PlayerSettings.self, forKey: .player)) ?? PlayerSettings()
        self.appearance = (try? c.decode(AppearanceSettings.self, forKey: .appearance)) ?? AppearanceSettings()
        self.listsAsGrid = (try? c.decode(Bool.self, forKey: .listsAsGrid)) ?? true
        self.searchHistory = (try? c.decode([String].self, forKey: .searchHistory)) ?? []
        self.customMyTabFilter = try? c.decodeIfPresent(FilterRequest.self, forKey: .customMyTabFilter)
        self.customMyTabTitle = try? c.decodeIfPresent(String.self, forKey: .customMyTabTitle)
    }
}
