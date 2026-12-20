import Foundation

public struct NotificationCountResponse: Codable, Sendable {
    public let code: Int
    public let count: Int

    public init(code: Int = 0, count: Int = 0) {
        self.code = code
        self.count = count
    }

    enum CodingKeys: String, CodingKey {
        case code, count
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.code = c.decodeLossyInt(forKey: .code)
        self.count = c.decodeLossyInt(forKey: .count)
    }
}

public enum NotificationFilterKind: String, CaseIterable, Identifiable, Sendable {
    case all
    case episodes
    case comments
    case related
    case friends
    case articles

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "Все"
        case .episodes: return "Эпизоды"
        case .comments: return "Ответы"
        case .related: return "Релизы"
        case .friends: return "Дружба"
        case .articles: return "Записи"
        }
    }
}

public struct AppNotificationItem: Codable, Hashable, Identifiable, Sendable {
    public let id: Int
    public let type: String
    public let timestamp: Int
    public let isNew: Bool
    public let title: String
    public let message: String
    public let imageURL: String
    public let releaseId: Int?
    public let commentId: Int?
    public let profileId: Int?
    public let isSpoiler: Bool

    public init(
        id: Int = 0,
        type: String = "",
        timestamp: Int = 0,
        isNew: Bool = false,
        title: String = "",
        message: String = "",
        imageURL: String = "",
        releaseId: Int? = nil,
        commentId: Int? = nil,
        profileId: Int? = nil,
        isSpoiler: Bool = false
    ) {
        self.id = id
        self.type = type
        self.timestamp = timestamp
        self.isNew = isNew
        self.title = title
        self.message = message
        self.imageURL = imageURL
        self.releaseId = releaseId
        self.commentId = commentId
        self.profileId = profileId
        self.isSpoiler = isSpoiler
    }

    private struct CompactRelease: Decodable {
        let id: Int
        let titleRu: String
        let image: String

        enum CodingKeys: String, CodingKey {
            case id
            case titleRu = "title_ru"
            case image
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.id = c.decodeLossyInt(forKey: .id)
            self.titleRu = c.decodeLossyString(forKey: .titleRu)
            self.image = c.decodeLossyString(forKey: .image)
        }
    }

    private struct CompactEpisode: Decodable {
        let name: String
        let position: Int
        let release: CompactRelease?
        let sourceName: String

        enum CodingKeys: String, CodingKey {
            case name, position, release, source
        }

        private struct CompactSource: Decodable {
            let name: String
            let type: CompactType?
            struct CompactType: Decodable {
                let name: String
            }
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.name = c.decodeLossyString(forKey: .name)
            self.position = c.decodeLossyInt(forKey: .position)
            self.release = try? c.decodeIfPresent(CompactRelease.self, forKey: .release)
            if let src = try? c.decodeIfPresent(CompactSource.self, forKey: .source) {
                self.sourceName = src.type?.name.isEmpty == false ? (src.type?.name ?? src.name) : src.name
            } else {
                self.sourceName = ""
            }
        }
    }

    private struct CompactComment: Decodable {
        let id: Int
        let message: String
        let isSpoiler: Bool
        let profile: CommentAuthor?
        let release: CompactRelease?

        enum CodingKeys: String, CodingKey {
            case id, message, profile, release
            case isSpoiler = "is_spoiler"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.id = c.decodeLossyInt(forKey: .id)
            self.message = c.decodeLossyString(forKey: .message)
            self.isSpoiler = c.decodeLossyBool(forKey: .isSpoiler)
            self.profile = try? c.decodeIfPresent(CommentAuthor.self, forKey: .profile)
            self.release = try? c.decodeIfPresent(CompactRelease.self, forKey: .release)
        }
    }

    private struct CompactArticle: Decodable {
        let id: Int
        let title: String
        let channel: CompactChannel?

        struct CompactChannel: Decodable {
            let title: String
            let avatar: String
            enum CodingKeys: String, CodingKey { case title, avatar }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                self.title = c.decodeLossyString(forKey: .title)
                self.avatar = c.decodeLossyString(forKey: .avatar)
            }
        }

        enum CodingKeys: String, CodingKey { case id, title, channel }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.id = c.decodeLossyInt(forKey: .id)
            self.title = c.decodeLossyString(forKey: .title)
            self.channel = try? c.decodeIfPresent(CompactChannel.self, forKey: .channel)
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, type, timestamp, status
        case isNew = "is_new"
        case title, message, imageURL
        case releaseId = "release_id"
        case commentId = "comment_id"
        case profileId = "profile_id"
        case isSpoiler = "is_spoiler"
        case episode, comment
        case parentComment = "parent_comment"
        case release
        case byProfile = "by_profile"
        case profile
        case article
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = c.decodeLossyInt(forKey: .id)
        let rawType = c.decodeLossyString(forKey: .type)
        self.type = rawType
        self.timestamp = c.decodeLossyInt(forKey: .timestamp)
        self.isNew = c.decodeLossyBool(forKey: .isNew)

        if let episode = try? c.decodeIfPresent(CompactEpisode.self, forKey: .episode) {
            let rel = episode.release
            let epLabel = episode.name.isEmpty ? "\(episode.position) серия" : episode.name
            self.title = rel?.titleRu.isEmpty == false ? (rel?.titleRu ?? "Новая серия") : "Новая серия"
            if !episode.sourceName.isEmpty {
                self.message = "Вышла \(epLabel) · \(episode.sourceName)"
            } else {
                self.message = "Вышла \(epLabel)"
            }
            self.imageURL = rel?.image ?? ""
            self.releaseId = rel?.id
            self.commentId = nil
            self.profileId = nil
            self.isSpoiler = false
            return
        }

        if let comment = try? c.decodeIfPresent(CompactComment.self, forKey: .comment) {
            let authorName = comment.profile?.login.isEmpty == false ? (comment.profile?.login ?? "Пользователь") : "Пользователь"
            let relTitle = comment.release?.titleRu ?? ""
            self.title = relTitle.isEmpty ? "\(authorName) ответил(а)" : "\(authorName) · \(relTitle)"
            self.message = comment.message
            self.imageURL = comment.profile?.avatar.isEmpty == false ? (comment.profile?.avatar ?? "") : (comment.release?.image ?? "")
            self.releaseId = comment.release?.id
            self.commentId = comment.id
            self.profileId = comment.profile?.id
            self.isSpoiler = comment.isSpoiler
            return
        }

        if let byProfile = try? c.decodeIfPresent(CommentAuthor.self, forKey: .byProfile) {
            let statusRaw = c.decodeLossyString(forKey: .status)
            self.title = byProfile.login.isEmpty ? "Заявка в друзья" : byProfile.login
            if statusRaw.lowercased().contains("confirm") || statusRaw.lowercased().contains("accept") {
                self.message = "Принял(а) вашу заявку в друзья"
            } else {
                self.message = "Хочет добавить вас в друзья"
            }
            self.imageURL = byProfile.avatar
            self.releaseId = nil
            self.commentId = nil
            self.profileId = byProfile.id
            self.isSpoiler = false
            return
        }

        if let article = try? c.decodeIfPresent(CompactArticle.self, forKey: .article) {
            self.title = article.channel?.title.isEmpty == false ? (article.channel?.title ?? "Новая запись") : "Новая запись"
            self.message = article.title.isEmpty ? "Опубликована новая запись" : article.title
            self.imageURL = article.channel?.avatar ?? ""
            self.releaseId = nil
            self.commentId = nil
            self.profileId = nil
            self.isSpoiler = false
            return
        }

        if let release = try? c.decodeIfPresent(CompactRelease.self, forKey: .release) {
            self.title = release.titleRu.isEmpty ? "Связанный релиз" : release.titleRu
            self.message = rawType == "relatedRelease" ? "Вышел связанный релиз" : "Обновление релиза"
            self.imageURL = release.image
            self.releaseId = release.id
            self.commentId = nil
            self.profileId = nil
            self.isSpoiler = false
            return
        }

        self.title = c.decodeLossyString(forKey: .title, default: "Уведомление")
        self.message = c.decodeLossyString(forKey: .message)
        self.imageURL = c.decodeLossyString(forKey: .imageURL)
        self.releaseId = c.decodeLossyOptionalInt(forKey: .releaseId)
        self.commentId = c.decodeLossyOptionalInt(forKey: .commentId)
        self.profileId = c.decodeLossyOptionalInt(forKey: .profileId)
        self.isSpoiler = c.decodeLossyBool(forKey: .isSpoiler)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(type, forKey: .type)
        try c.encode(timestamp, forKey: .timestamp)
        try c.encode(isNew, forKey: .isNew)
        try c.encode(title, forKey: .title)
        try c.encode(message, forKey: .message)
        try c.encode(imageURL, forKey: .imageURL)
        try c.encodeIfPresent(releaseId, forKey: .releaseId)
        try c.encodeIfPresent(commentId, forKey: .commentId)
        try c.encodeIfPresent(profileId, forKey: .profileId)
        try c.encode(isSpoiler, forKey: .isSpoiler)
    }
}
