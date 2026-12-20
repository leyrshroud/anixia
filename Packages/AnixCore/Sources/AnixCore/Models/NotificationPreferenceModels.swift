import Foundation

/// Server-side notification switches toggled by `GET /profile/preference/notification/{type}/edit`.
public enum NotificationToggle: String, CaseIterable, Sendable, Identifiable {
    case episode = "episode"
    case firstEpisode = "episode/first"
    case selectedReleases = "selected/releases"
    case relatedRelease = "related/release"
    case article = "article"
    case comment = "comment"
    case myCollectionComment = "my/collection/comment"
    case myArticleComment = "my/article/comment"
    case reportProcess = "report/process"

    public var id: String { rawValue }
}

/// Bookmark lists whose releases produce new-episode notifications.
/// Raw values follow the API order (`FAVORITE_STATUS` first, then the list statuses 1…5).
public enum NotificationListStatus: Int, CaseIterable, Codable, Sendable, Identifiable {
    case favorite = 0
    case watching = 1
    case plans = 2
    case completed = 3
    case holdOn = 4
    case dropped = 5

    public var id: Int { rawValue }

    public var apiName: String {
        switch self {
        case .favorite: return "FAVORITE_STATUS"
        case .watching: return "STATUS_WATCHING"
        case .plans: return "STATUS_PLAN"
        case .completed: return "STATUS_COMPLETED"
        case .holdOn: return "STATUS_HOLD_ON"
        case .dropped: return "STATUS_DROPPED"
        }
    }

    public var title: String {
        switch self {
        case .favorite: return "Избранное"
        case .watching: return "Смотрю"
        case .plans: return "В планах"
        case .completed: return "Просмотрено"
        case .holdOn: return "Отложено"
        case .dropped: return "Брошено"
        }
    }

    public init?(apiName: String) {
        let upper = apiName.uppercased()
        guard let match = Self.allCases.first(where: { $0.apiName == upper }) else { return nil }
        self = match
    }
}

/// `GET /profile/preference/notification/my`.
public struct NotificationPreferences: Decodable, Equatable, Sendable {
    public var listStatuses: [NotificationListStatus]
    public var voiceovers: [Voiceover]
    public var isEpisodeEnabled: Bool
    public var isFirstEpisodeOnly: Bool
    public var isSelectedReleasesEnabled: Bool
    public var isRelatedReleaseEnabled: Bool
    public var isArticleEnabled: Bool
    public var isCommentEnabled: Bool
    public var isMyCollectionCommentEnabled: Bool
    public var isMyArticleCommentEnabled: Bool
    public var isReportProcessEnabled: Bool

    public init(
        listStatuses: [NotificationListStatus] = [],
        voiceovers: [Voiceover] = [],
        isEpisodeEnabled: Bool = true,
        isFirstEpisodeOnly: Bool = false,
        isSelectedReleasesEnabled: Bool = false,
        isRelatedReleaseEnabled: Bool = true,
        isArticleEnabled: Bool = true,
        isCommentEnabled: Bool = true,
        isMyCollectionCommentEnabled: Bool = true,
        isMyArticleCommentEnabled: Bool = true,
        isReportProcessEnabled: Bool = true
    ) {
        self.listStatuses = listStatuses
        self.voiceovers = voiceovers
        self.isEpisodeEnabled = isEpisodeEnabled
        self.isFirstEpisodeOnly = isFirstEpisodeOnly
        self.isSelectedReleasesEnabled = isSelectedReleasesEnabled
        self.isRelatedReleaseEnabled = isRelatedReleaseEnabled
        self.isArticleEnabled = isArticleEnabled
        self.isCommentEnabled = isCommentEnabled
        self.isMyCollectionCommentEnabled = isMyCollectionCommentEnabled
        self.isMyArticleCommentEnabled = isMyArticleCommentEnabled
        self.isReportProcessEnabled = isReportProcessEnabled
    }

    public func isOn(_ toggle: NotificationToggle) -> Bool {
        switch toggle {
        case .episode: return isEpisodeEnabled
        case .firstEpisode: return isFirstEpisodeOnly
        case .selectedReleases: return isSelectedReleasesEnabled
        case .relatedRelease: return isRelatedReleaseEnabled
        case .article: return isArticleEnabled
        case .comment: return isCommentEnabled
        case .myCollectionComment: return isMyCollectionCommentEnabled
        case .myArticleComment: return isMyArticleCommentEnabled
        case .reportProcess: return isReportProcessEnabled
        }
    }

    public mutating func set(_ toggle: NotificationToggle, _ value: Bool) {
        switch toggle {
        case .episode: isEpisodeEnabled = value
        case .firstEpisode: isFirstEpisodeOnly = value
        case .selectedReleases: isSelectedReleasesEnabled = value
        case .relatedRelease: isRelatedReleaseEnabled = value
        case .article: isArticleEnabled = value
        case .comment: isCommentEnabled = value
        case .myCollectionComment: isMyCollectionCommentEnabled = value
        case .myArticleComment: isMyArticleCommentEnabled = value
        case .reportProcess: isReportProcessEnabled = value
        }
    }

    enum CodingKeys: String, CodingKey {
        case statusesCamel = "profileStatusNotificationPreferences"
        case statusesSnake = "profile_status_notification_preferences"
        case typesCamel = "profileTypeNotificationPreferences"
        case typesSnake = "profile_type_notification_preferences"
        case isReleaseTypeEnabled = "is_release_type_notifications_enabled"
        case isEpisodeEnabled = "is_episode_notifications_enabled"
        case isFirstEpisodeOnly = "is_first_episode_notification_enabled"
        case isRelatedReleaseEnabled = "is_related_release_notifications_enabled"
        case isReportProcessEnabled = "is_report_process_notifications_enabled"
        case isCommentEnabled = "is_comment_notifications_enabled"
        case isMyCollectionCommentEnabled = "is_my_collection_comment_notifications_enabled"
        case isArticleEnabled = "is_article_notifications_enabled"
        case isMyArticleCommentEnabled = "is_my_article_comment_notifications_enabled"
    }

    private struct StatusEntry: Decodable {
        let status: NotificationListStatus?

        enum CodingKeys: String, CodingKey { case status }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            if let name = try? c.decode(String.self, forKey: .status) {
                status = NotificationListStatus(apiName: name)
                    ?? Int(name).flatMap(NotificationListStatus.init(rawValue:))
            } else if let raw = try? c.decode(Int.self, forKey: .status) {
                status = NotificationListStatus(rawValue: raw)
            } else {
                status = nil
            }
        }
    }

    private struct TypeEntry: Decodable {
        let type: Voiceover?

        enum CodingKeys: String, CodingKey { case type }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            type = try? c.decode(Voiceover.self, forKey: .type)
        }
    }

    /// Decodes each element on its own so one malformed entry does not drop the whole list.
    private struct Lossy<Element: Decodable>: Decodable {
        let value: Element?
        init(from decoder: Decoder) throws {
            value = try? Element(from: decoder)
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)

        let statusEntries = (try? c.decode([Lossy<StatusEntry>].self, forKey: .statusesCamel))
            ?? (try? c.decode([Lossy<StatusEntry>].self, forKey: .statusesSnake))
            ?? []
        var seen = Set<NotificationListStatus>()
        listStatuses = statusEntries
            .compactMap { $0.value?.status }
            .filter { seen.insert($0).inserted }
            .sorted { $0.rawValue < $1.rawValue }

        let typeEntries = (try? c.decode([Lossy<TypeEntry>].self, forKey: .typesCamel))
            ?? (try? c.decode([Lossy<TypeEntry>].self, forKey: .typesSnake))
            ?? []
        var seenTypes = Set<Int>()
        voiceovers = typeEntries
            .compactMap { $0.value?.type }
            .filter { seenTypes.insert($0.id).inserted }

        isSelectedReleasesEnabled = c.decodeLossyBool(forKey: .isReleaseTypeEnabled, default: false)
        isEpisodeEnabled = c.decodeLossyBool(forKey: .isEpisodeEnabled, default: true)
        isFirstEpisodeOnly = c.decodeLossyBool(forKey: .isFirstEpisodeOnly, default: false)
        isRelatedReleaseEnabled = c.decodeLossyBool(forKey: .isRelatedReleaseEnabled, default: true)
        isReportProcessEnabled = c.decodeLossyBool(forKey: .isReportProcessEnabled, default: true)
        isCommentEnabled = c.decodeLossyBool(forKey: .isCommentEnabled, default: true)
        isMyCollectionCommentEnabled = c.decodeLossyBool(forKey: .isMyCollectionCommentEnabled, default: true)
        isArticleEnabled = c.decodeLossyBool(forKey: .isArticleEnabled, default: true)
        isMyArticleCommentEnabled = c.decodeLossyBool(forKey: .isMyArticleCommentEnabled, default: true)
    }
}

/// `POST /export/bookmarks` → `{ code, releases }`.
public struct BookmarkExportResponse: Decodable, Sendable {
    public let code: Int
    public let releases: [Release]

    enum CodingKeys: String, CodingKey { case code, releases }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = (try? c.decode(Int.self, forKey: .code)) ?? 0
        releases = (try? c.decode([Release].self, forKey: .releases)) ?? []
    }
}
