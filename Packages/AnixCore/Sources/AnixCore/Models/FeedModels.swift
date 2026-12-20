import Foundation

public enum FeedDateFilter: Int, CaseIterable, Identifiable, Codable, Sendable {
    case latest = 0
    case day = 1
    case week = 2
    case month = 3
    case year = 4
    case allTime = 5

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .latest: return "Последнее"
        case .day: return "24 часа"
        case .week: return "Неделя"
        case .month: return "Месяц"
        case .year: return "Год"
        case .allTime: return "Всё время"
        }
    }
}

public struct FeedChannel: Codable, Hashable, Identifiable, Sendable {
    public let id: Int
    public let title: String
    public let description: String
    public let avatar: String
    public let cover: String
    public let subscriberCount: Int
    public let isSubscribed: Bool
    public let isVerified: Bool
    public let isBlog: Bool
    public let blogProfileId: Int?
    public let articleCount: Int
    public let recentArticleCount: Int
    public let avatarAnimation: String
    public let coverAnimation: String
    public let channelBadgeUrl: String
    public let isNotificationsEnabled: Bool
    public let isMuted: Bool
    public let permission: Int
    public let isCommentingEnabled: Bool
    public let isArticleSuggestionEnabled: Bool
    public let isCreator: Bool
    public let isAdministratorOrHigher: Bool
    public let isDeleted: Bool

    public var canManageChannel: Bool {
        isCreator || isAdministratorOrHigher || permission >= 1
    }

    public var isChannelCreator: Bool {
        isCreator || permission == 2
    }

    public init(
        id: Int = 0,
        title: String = "",
        description: String = "",
        avatar: String = "",
        cover: String = "",
        subscriberCount: Int = 0,
        isSubscribed: Bool = false,
        isVerified: Bool = false,
        isBlog: Bool = false,
        blogProfileId: Int? = nil,
        articleCount: Int = 0,
        recentArticleCount: Int = 0,
        avatarAnimation: String = "",
        coverAnimation: String = "",
        channelBadgeUrl: String = "",
        isNotificationsEnabled: Bool = false,
        isMuted: Bool = false,
        permission: Int = 0,
        isCommentingEnabled: Bool = true,
        isArticleSuggestionEnabled: Bool = false,
        isCreator: Bool = false,
        isAdministratorOrHigher: Bool = false,
        isDeleted: Bool = false
    ) {
        self.id = id
        self.title = title
        self.description = description
        self.avatar = avatar
        self.cover = cover
        self.subscriberCount = subscriberCount
        self.isSubscribed = isSubscribed
        self.isVerified = isVerified
        self.isBlog = isBlog
        self.blogProfileId = blogProfileId
        self.articleCount = articleCount
        self.recentArticleCount = recentArticleCount
        self.avatarAnimation = avatarAnimation
        self.coverAnimation = coverAnimation
        self.channelBadgeUrl = channelBadgeUrl
        self.isNotificationsEnabled = isNotificationsEnabled
        self.isMuted = isMuted
        self.permission = permission
        self.isCommentingEnabled = isCommentingEnabled
        self.isArticleSuggestionEnabled = isArticleSuggestionEnabled
        self.isCreator = isCreator
        self.isAdministratorOrHigher = isAdministratorOrHigher
        self.isDeleted = isDeleted
    }

    public func updatingSubscription(_ subscribed: Bool) -> FeedChannel {
        let delta = subscribed == isSubscribed ? 0 : (subscribed ? 1 : -1)
        return FeedChannel(
            id: id,
            title: title,
            description: description,
            avatar: avatar,
            cover: cover,
            subscriberCount: max(0, subscriberCount + delta),
            isSubscribed: subscribed,
            isVerified: isVerified,
            isBlog: isBlog,
            blogProfileId: blogProfileId,
            articleCount: articleCount,
            recentArticleCount: recentArticleCount,
            avatarAnimation: avatarAnimation,
            coverAnimation: coverAnimation,
            channelBadgeUrl: channelBadgeUrl,
            isNotificationsEnabled: isNotificationsEnabled,
            isMuted: isMuted,
            permission: permission,
            isCommentingEnabled: isCommentingEnabled,
            isArticleSuggestionEnabled: isArticleSuggestionEnabled,
            isCreator: isCreator,
            isAdministratorOrHigher: isAdministratorOrHigher,
            isDeleted: isDeleted
        )
    }

    public func updatingNotifications(_ enabled: Bool) -> FeedChannel {
        FeedChannel(
            id: id,
            title: title,
            description: description,
            avatar: avatar,
            cover: cover,
            subscriberCount: subscriberCount,
            isSubscribed: isSubscribed,
            isVerified: isVerified,
            isBlog: isBlog,
            blogProfileId: blogProfileId,
            articleCount: articleCount,
            recentArticleCount: recentArticleCount,
            avatarAnimation: avatarAnimation,
            coverAnimation: coverAnimation,
            channelBadgeUrl: channelBadgeUrl,
            isNotificationsEnabled: enabled,
            isMuted: isMuted,
            permission: permission,
            isCommentingEnabled: isCommentingEnabled,
            isArticleSuggestionEnabled: isArticleSuggestionEnabled,
            isCreator: isCreator,
            isAdministratorOrHigher: isAdministratorOrHigher,
            isDeleted: isDeleted
        )
    }

    public func updatingMuted(_ muted: Bool) -> FeedChannel {
        FeedChannel(
            id: id,
            title: title,
            description: description,
            avatar: avatar,
            cover: cover,
            subscriberCount: subscriberCount,
            isSubscribed: isSubscribed,
            isVerified: isVerified,
            isBlog: isBlog,
            blogProfileId: blogProfileId,
            articleCount: articleCount,
            recentArticleCount: recentArticleCount,
            avatarAnimation: avatarAnimation,
            coverAnimation: coverAnimation,
            channelBadgeUrl: channelBadgeUrl,
            isNotificationsEnabled: isNotificationsEnabled,
            isMuted: muted,
            permission: permission,
            isCommentingEnabled: isCommentingEnabled,
            isArticleSuggestionEnabled: isArticleSuggestionEnabled,
            isCreator: isCreator,
            isAdministratorOrHigher: isAdministratorOrHigher,
            isDeleted: isDeleted
        )
    }

    enum CodingKeys: String, CodingKey {
        case id, title, description, avatar, cover, permission
        case subscriberCount = "subscriber_count"
        case isSubscribed = "is_subscribed"
        case isVerified = "is_verified"
        case isBlog = "is_blog"
        case blogProfileId = "blog_profile_id"
        case articleCount = "article_count"
        case recentArticleCount = "recent_article_count"
        case avatarAnimation = "avatar_animation"
        case coverAnimation = "cover_animation"
        case channelBadgeUrl = "channel_badge_url"
        case isNotificationsEnabled = "is_notifications_enabled"
        case isMuted = "is_muted"
        case isCommentingEnabled = "is_commenting_enabled"
        case isArticleSuggestionEnabled = "is_article_suggestion_enabled"
        case isCreator = "is_creator"
        case isAdministratorOrHigher = "is_administrator_or_higher"
        case isDeleted = "is_deleted"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = c.decodeLossyInt(forKey: .id)
        self.title = c.decodeLossyString(forKey: .title)
        self.description = c.decodeLossyString(forKey: .description)
        self.avatar = c.decodeLossyString(forKey: .avatar)
        self.cover = c.decodeLossyString(forKey: .cover)
        self.subscriberCount = c.decodeLossyInt(forKey: .subscriberCount)
        self.isSubscribed = c.decodeLossyBool(forKey: .isSubscribed)
        self.isVerified = c.decodeLossyBool(forKey: .isVerified)
        self.isBlog = c.decodeLossyBool(forKey: .isBlog)
        self.blogProfileId = c.decodeLossyOptionalInt(forKey: .blogProfileId)
        self.articleCount = c.decodeLossyInt(forKey: .articleCount)
        self.recentArticleCount = c.decodeLossyInt(forKey: .recentArticleCount)
        self.avatarAnimation = c.decodeLossyString(forKey: .avatarAnimation)
        self.coverAnimation = c.decodeLossyString(forKey: .coverAnimation)
        self.channelBadgeUrl = c.decodeLossyString(forKey: .channelBadgeUrl)
        self.isNotificationsEnabled = c.decodeLossyBool(forKey: .isNotificationsEnabled)
        self.isMuted = c.decodeLossyBool(forKey: .isMuted)
        self.permission = c.decodeLossyInt(forKey: .permission)
        self.isCommentingEnabled = c.decodeLossyBool(forKey: .isCommentingEnabled, default: true)
        self.isArticleSuggestionEnabled = c.decodeLossyBool(forKey: .isArticleSuggestionEnabled)
        self.isCreator = c.decodeLossyBool(forKey: .isCreator)
        self.isAdministratorOrHigher = c.decodeLossyBool(forKey: .isAdministratorOrHigher)
        self.isDeleted = c.decodeLossyBool(forKey: .isDeleted)
    }
}

public struct ChannelResponse: Codable, Sendable {
    public let code: Int
    public let channel: FeedChannel?
    public let suggestionCount: Int

    public init(code: Int = 0, channel: FeedChannel? = nil, suggestionCount: Int = 0) {
        self.code = code
        self.channel = channel
        self.suggestionCount = suggestionCount
    }

    enum CodingKeys: String, CodingKey {
        case code, channel
        case suggestionCount = "suggestion_count"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.code = c.decodeLossyInt(forKey: .code)
        self.channel = try? c.decodeIfPresent(FeedChannel.self, forKey: .channel)
        self.suggestionCount = c.decodeLossyInt(forKey: .suggestionCount)
    }
}

public struct FeedArticleBlock: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let type: String
    public let text: String
    public let imageURLs: [String]
    public let caption: String
    public let imageAspectRatio: Double?
    public let embedURL: String
    public let embedTitle: String
    public let embedImage: String
    public let embedService: String

    public init(
        id: String = UUID().uuidString,
        type: String = "paragraph",
        text: String = "",
        imageURLs: [String] = [],
        caption: String = "",
        imageAspectRatio: Double? = nil,
        embedURL: String = "",
        embedTitle: String = "",
        embedImage: String = "",
        embedService: String = ""
    ) {
        self.id = id
        self.type = type
        self.text = text
        self.imageURLs = imageURLs
        self.caption = caption
        self.imageAspectRatio = imageAspectRatio
        self.embedURL = embedURL
        self.embedTitle = embedTitle
        self.embedImage = embedImage
        self.embedService = embedService
    }

    private struct RawImageItem: Decodable {
        let url: String?
        let width: Double?
        let height: Double?
    }

    private struct RawBlockData: Decodable {
        let text: String?
        let caption: String?
        let items: [RawImageItem]?
        let stringItems: [String]?
        let url: String?
        let title: String?
        let image: String?
        let service: String?
        let siteName: String?

        enum CodingKeys: String, CodingKey {
            case text, caption, items, url, title, image, service
            case siteName = "site_name"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.text = try? c.decodeIfPresent(String.self, forKey: .text)
            self.caption = try? c.decodeIfPresent(String.self, forKey: .caption)
            self.items = try? c.decodeIfPresent([RawImageItem].self, forKey: .items)
            self.stringItems = try? c.decodeIfPresent([String].self, forKey: .items)
            self.url = try? c.decodeIfPresent(String.self, forKey: .url)
            self.title = try? c.decodeIfPresent(String.self, forKey: .title)
            self.image = try? c.decodeIfPresent(String.self, forKey: .image)
            self.service = try? c.decodeIfPresent(String.self, forKey: .service)
            self.siteName = try? c.decodeIfPresent(String.self, forKey: .siteName)
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, type, text, imageURLs, caption, data
        case imageAspectRatio, embedURL, embedTitle, embedImage, embedService
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = c.decodeLossyString(forKey: .id, default: UUID().uuidString)
        self.type = c.decodeLossyString(forKey: .type, default: "paragraph")

        if let data = try? c.decodeIfPresent(RawBlockData.self, forKey: .data) {
            if let listItems = data.stringItems, !listItems.isEmpty {
                self.text = listItems.map { "• \($0)" }.joined(separator: "\n")
                self.imageURLs = []
                self.imageAspectRatio = nil
            } else {
                self.text = data.text ?? ""
                let rawItems = data.items ?? []
                self.imageURLs = rawItems.compactMap { $0.url }.filter { !$0.isEmpty }
                if let first = rawItems.first, let w = first.width, let h = first.height, w > 0, h > 0 {
                    self.imageAspectRatio = w / h
                } else {
                    self.imageAspectRatio = nil
                }
            }
            self.caption = data.caption ?? ""
            self.embedURL = data.url ?? ""
            self.embedTitle = data.title ?? ""
            self.embedImage = data.image ?? ""
            self.embedService = (data.siteName?.isEmpty == false ? data.siteName : data.service) ?? ""
        } else {
            self.text = c.decodeLossyString(forKey: .text)
            self.imageURLs = (try? c.decode([String].self, forKey: .imageURLs)) ?? []
            self.caption = c.decodeLossyString(forKey: .caption)
            self.imageAspectRatio = try? c.decodeIfPresent(Double.self, forKey: .imageAspectRatio)
            self.embedURL = c.decodeLossyString(forKey: .embedURL)
            self.embedTitle = c.decodeLossyString(forKey: .embedTitle)
            self.embedImage = c.decodeLossyString(forKey: .embedImage)
            self.embedService = c.decodeLossyString(forKey: .embedService)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(type, forKey: .type)
        try c.encode(text, forKey: .text)
        try c.encode(imageURLs, forKey: .imageURLs)
        try c.encode(caption, forKey: .caption)
        try c.encodeIfPresent(imageAspectRatio, forKey: .imageAspectRatio)
        try c.encode(embedURL, forKey: .embedURL)
        try c.encode(embedTitle, forKey: .embedTitle)
        try c.encode(embedImage, forKey: .embedImage)
        try c.encode(embedService, forKey: .embedService)
    }
}

public struct FeedPopularComment: Codable, Hashable, Identifiable, Sendable {
    public let id: Int
    public let profile: CommentAuthor?
    public let message: String
    public let voteCount: Int
    public let timestamp: Int

    public init(
        id: Int = 0,
        profile: CommentAuthor? = nil,
        message: String = "",
        voteCount: Int = 0,
        timestamp: Int = 0
    ) {
        self.id = id
        self.profile = profile
        self.message = message
        self.voteCount = voteCount
        self.timestamp = timestamp
    }

    enum CodingKeys: String, CodingKey {
        case id, profile, message, timestamp
        case voteCount = "vote_count"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = c.decodeLossyInt(forKey: .id)
        self.profile = try? c.decodeIfPresent(CommentAuthor.self, forKey: .profile)
        self.message = c.decodeLossyString(forKey: .message)
        self.voteCount = c.decodeLossyInt(forKey: .voteCount)
        self.timestamp = c.decodeLossyInt(forKey: .timestamp)
    }
}

public struct FeedArticle: Codable, Hashable, Identifiable, Sendable {
    public let id: Int
    public let channel: FeedChannel?
    public let author: CommentAuthor?
    public let title: String
    public let summaryText: String
    public let previewImage: String
    public let blocks: [FeedArticleBlock]
    public let creationDate: Int
    public let commentCount: Int
    public let repostCount: Int
    public let voteCount: Int
    public let vote: Int
    public let isPinned: Bool
    public let isSigned: Bool
    public let popularComment: FeedPopularComment?

    public var voteType: CommentVoteType {
        CommentVoteType(rawValue: vote) ?? .none
    }

    public init(
        id: Int = 0,
        channel: FeedChannel? = nil,
        author: CommentAuthor? = nil,
        title: String = "",
        summaryText: String = "",
        previewImage: String = "",
        blocks: [FeedArticleBlock] = [],
        creationDate: Int = 0,
        commentCount: Int = 0,
        repostCount: Int = 0,
        voteCount: Int = 0,
        vote: Int = 0,
        isPinned: Bool = false,
        isSigned: Bool = false,
        popularComment: FeedPopularComment? = nil
    ) {
        self.id = id
        self.channel = channel
        self.author = author
        self.title = title
        self.summaryText = summaryText
        self.previewImage = previewImage
        self.blocks = blocks
        self.creationDate = creationDate
        self.commentCount = commentCount
        self.repostCount = repostCount
        self.voteCount = voteCount
        self.vote = vote
        self.isPinned = isPinned
        self.isSigned = isSigned
        self.popularComment = popularComment
    }

    public func applyingVote(_ newVote: CommentVoteType) -> FeedArticle {
        let oldDelta: Int
        switch voteType {
        case .none: oldDelta = 0
        case .dislike: oldDelta = -1
        case .like: oldDelta = 1
        }
        let newDelta: Int
        switch newVote {
        case .none: newDelta = 0
        case .dislike: newDelta = -1
        case .like: newDelta = 1
        }
        return FeedArticle(
            id: id,
            channel: channel,
            author: author,
            title: title,
            summaryText: summaryText,
            previewImage: previewImage,
            blocks: blocks,
            creationDate: creationDate,
            commentCount: commentCount,
            repostCount: repostCount,
            voteCount: voteCount + (newDelta - oldDelta),
            vote: newVote.rawValue,
            isPinned: isPinned,
            isSigned: isSigned,
            popularComment: popularComment
        )
    }

    public func updatingChannelSubscribed(_ subscribed: Bool) -> FeedArticle {
        FeedArticle(
            id: id,
            channel: channel?.updatingSubscription(subscribed),
            author: author,
            title: title,
            summaryText: summaryText,
            previewImage: previewImage,
            blocks: blocks,
            creationDate: creationDate,
            commentCount: commentCount,
            repostCount: repostCount,
            voteCount: voteCount,
            vote: vote,
            isPinned: isPinned,
            isSigned: isSigned,
            popularComment: popularComment
        )
    }

    public func updatingCommentCount(_ count: Int) -> FeedArticle {
        FeedArticle(
            id: id,
            channel: channel,
            author: author,
            title: title,
            summaryText: summaryText,
            previewImage: previewImage,
            blocks: blocks,
            creationDate: creationDate,
            commentCount: max(0, count),
            repostCount: repostCount,
            voteCount: voteCount,
            vote: vote,
            isPinned: isPinned,
            isSigned: isSigned,
            popularComment: popularComment
        )
    }

    public func updatingPinned(_ pinned: Bool) -> FeedArticle {
        FeedArticle(
            id: id,
            channel: channel,
            author: author,
            title: title,
            summaryText: summaryText,
            previewImage: previewImage,
            blocks: blocks,
            creationDate: creationDate,
            commentCount: commentCount,
            repostCount: repostCount,
            voteCount: voteCount,
            vote: vote,
            isPinned: pinned,
            isSigned: isSigned,
            popularComment: popularComment
        )
    }

    private struct RawPayload: Decodable {
        let blocks: [FeedArticleBlock]?
    }

    enum CodingKeys: String, CodingKey {
        case id, channel, author, title, summaryText, previewImage, blocks, payload, vote
        case creationDate = "creation_date"
        case commentCount = "comment_count"
        case repostCount = "repost_count"
        case voteCount = "vote_count"
        case isPinned = "is_pinned"
        case isSigned = "is_signed"
        case popularComment = "popular_comment"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = c.decodeLossyInt(forKey: .id)
        self.channel = try? c.decodeIfPresent(FeedChannel.self, forKey: .channel)
        self.author = try? c.decodeIfPresent(CommentAuthor.self, forKey: .author)
        self.creationDate = c.decodeLossyInt(forKey: .creationDate)
        self.commentCount = c.decodeLossyInt(forKey: .commentCount)
        self.repostCount = c.decodeLossyInt(forKey: .repostCount)
        self.voteCount = c.decodeLossyInt(forKey: .voteCount)
        self.vote = c.decodeLossyInt(forKey: .vote)
        self.isPinned = c.decodeLossyBool(forKey: .isPinned)
        self.isSigned = c.decodeLossyBool(forKey: .isSigned)
        self.popularComment = try? c.decodeIfPresent(FeedPopularComment.self, forKey: .popularComment)

        let decodedBlocks: [FeedArticleBlock]
        if let payload = try? c.decodeIfPresent(RawPayload.self, forKey: .payload), let payloadBlocks = payload.blocks {
            decodedBlocks = payloadBlocks
        } else {
            decodedBlocks = (try? c.decode([FeedArticleBlock].self, forKey: .blocks)) ?? []
        }
        self.blocks = decodedBlocks

        let explicitTitle = c.decodeLossyString(forKey: .title)
        if !explicitTitle.isEmpty {
            self.title = explicitTitle
        } else {
            self.title = decodedBlocks.first(where: { $0.type == "header" && !$0.text.isEmpty })?.text ?? ""
        }

        let explicitSummary = c.decodeLossyString(forKey: .summaryText)
        if !explicitSummary.isEmpty {
            self.summaryText = explicitSummary
        } else {
            self.summaryText = decodedBlocks.first(where: {
                ($0.type == "paragraph" || $0.type == "quote") && !$0.text.isEmpty
            })?.text ?? ""
        }

        let explicitImage = c.decodeLossyString(forKey: .previewImage)
        if !explicitImage.isEmpty {
            self.previewImage = explicitImage
        } else {
            self.previewImage = decodedBlocks.flatMap { $0.imageURLs }.first ?? ""
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeIfPresent(channel, forKey: .channel)
        try c.encodeIfPresent(author, forKey: .author)
        try c.encode(title, forKey: .title)
        try c.encode(summaryText, forKey: .summaryText)
        try c.encode(previewImage, forKey: .previewImage)
        try c.encode(blocks, forKey: .blocks)
        try c.encode(creationDate, forKey: .creationDate)
        try c.encode(commentCount, forKey: .commentCount)
        try c.encode(repostCount, forKey: .repostCount)
        try c.encode(voteCount, forKey: .voteCount)
        try c.encode(vote, forKey: .vote)
        try c.encode(isPinned, forKey: .isPinned)
        try c.encode(isSigned, forKey: .isSigned)
        try c.encodeIfPresent(popularComment, forKey: .popularComment)
    }
}

// MARK: - Channel & Article Management DTOs

public struct ChannelCreateEditRequest: Encodable, Sendable {
    public let title: String
    public let description: String
    public let isCommentingEnabled: Bool
    public let isArticleSuggestionEnabled: Bool
    public let isEpisodeChannelWidgetEnabled: Bool?
    public let episodeChannelWidgetSort: Int?
    public let episodeChannelWidgetPopularityPeriod: Int?
    public let episodeChannelWidgetArticleCount: Int?

    public init(
        title: String,
        description: String,
        isCommentingEnabled: Bool,
        isArticleSuggestionEnabled: Bool,
        isEpisodeChannelWidgetEnabled: Bool? = nil,
        episodeChannelWidgetSort: Int? = nil,
        episodeChannelWidgetPopularityPeriod: Int? = nil,
        episodeChannelWidgetArticleCount: Int? = nil
    ) {
        self.title = title
        self.description = description
        self.isCommentingEnabled = isCommentingEnabled
        self.isArticleSuggestionEnabled = isArticleSuggestionEnabled
        self.isEpisodeChannelWidgetEnabled = isEpisodeChannelWidgetEnabled
        self.episodeChannelWidgetSort = episodeChannelWidgetSort
        self.episodeChannelWidgetPopularityPeriod = episodeChannelWidgetPopularityPeriod
        self.episodeChannelWidgetArticleCount = episodeChannelWidgetArticleCount
    }

    enum CodingKeys: String, CodingKey {
        case title, description
        case isCommentingEnabled = "is_commenting_enabled"
        case isArticleSuggestionEnabled = "is_article_suggestion_enabled"
        case isEpisodeChannelWidgetEnabled = "is_episode_channel_widget_enabled"
        case episodeChannelWidgetSort = "episode_channel_widget_sort"
        case episodeChannelWidgetPopularityPeriod = "episode_channel_widget_popularity_period"
        case episodeChannelWidgetArticleCount = "episode_channel_widget_article_count"
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(title, forKey: .title)
        try c.encode(description, forKey: .description)
        try c.encode(isCommentingEnabled, forKey: .isCommentingEnabled)
        try c.encode(isArticleSuggestionEnabled, forKey: .isArticleSuggestionEnabled)
        try c.encode(isEpisodeChannelWidgetEnabled, forKey: .isEpisodeChannelWidgetEnabled)
        try c.encode(episodeChannelWidgetSort, forKey: .episodeChannelWidgetSort)
        try c.encode(episodeChannelWidgetPopularityPeriod, forKey: .episodeChannelWidgetPopularityPeriod)
        try c.encode(episodeChannelWidgetArticleCount, forKey: .episodeChannelWidgetArticleCount)
    }
}

public struct ChannelUploadResponse: Decodable, Sendable {
    public let code: Int
    public let url: String?

    enum CodingKeys: String, CodingKey {
        case code, url
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.code = c.decodeLossyInt(forKey: .code)
        self.url = try? c.decodeIfPresent(String.self, forKey: .url)
    }
}

public struct ChannelMember: Codable, Hashable, Identifiable, Sendable {
    public let id: Int
    public let login: String
    public let avatar: String
    public let isVerified: Bool
    public let isSponsor: Bool
    public let badgeImage: String?
    public let badgeName: String?
    public let isOnline: Bool
    public let permission: Int
    public let isBlocked: Bool
    public let isPermBlocked: Bool
    public let blockReason: String?
    public let blockExpireDate: Int?

    public init(
        id: Int = 0,
        login: String = "",
        avatar: String = "",
        isVerified: Bool = false,
        isSponsor: Bool = false,
        badgeImage: String? = nil,
        badgeName: String? = nil,
        isOnline: Bool = false,
        permission: Int = 0,
        isBlocked: Bool = false,
        isPermBlocked: Bool = false,
        blockReason: String? = nil,
        blockExpireDate: Int? = nil
    ) {
        self.id = id
        self.login = login
        self.avatar = avatar
        self.isVerified = isVerified
        self.isSponsor = isSponsor
        self.badgeImage = badgeImage
        self.badgeName = badgeName
        self.isOnline = isOnline
        self.permission = permission
        self.isBlocked = isBlocked
        self.isPermBlocked = isPermBlocked
        self.blockReason = blockReason
        self.blockExpireDate = blockExpireDate
    }

    private struct NestedBadge: Decodable {
        let name: String?
        let badgeUrl: String?
        let imageSmallUrl: String?
        let imageMediumUrl: String?
        let imageUrl: String?

        enum CodingKeys: String, CodingKey {
            case name
            case badgeUrl = "badge_url"
            case imageSmallUrl = "image_small_url"
            case imageMediumUrl = "image_medium_url"
            case imageUrl = "image_url"
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, login, avatar, permission, badge
        case isVerified = "is_verified"
        case isSponsor = "is_sponsor"
        case badgeImage = "badge_image"
        case badgeUrl = "badge_url"
        case badgeName = "badge_name"
        case isOnline = "is_online"
        case isBlocked = "is_blocked"
        case isPermBlocked = "is_perm_blocked"
        case blockReason = "block_reason"
        case blockExpireDate = "block_expire_date"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = c.decodeLossyInt(forKey: .id)
        self.login = c.decodeLossyString(forKey: .login)
        self.avatar = c.decodeLossyString(forKey: .avatar)
        self.isVerified = c.decodeLossyBool(forKey: .isVerified)
        self.isSponsor = c.decodeLossyBool(forKey: .isSponsor)
        self.isOnline = c.decodeLossyBool(forKey: .isOnline)
        self.permission = c.decodeLossyInt(forKey: .permission)
        self.isBlocked = c.decodeLossyBool(forKey: .isBlocked)
        self.isPermBlocked = c.decodeLossyBool(forKey: .isPermBlocked)
        let rawReason = c.decodeLossyString(forKey: .blockReason)
        self.blockReason = rawReason.isEmpty ? nil : rawReason
        self.blockExpireDate = c.decodeLossyOptionalInt(forKey: .blockExpireDate)

        let nested = try? c.decodeIfPresent(NestedBadge.self, forKey: .badge)
        let rawBadgeName = c.decodeLossyString(forKey: .badgeName)
        if !rawBadgeName.isEmpty {
            self.badgeName = rawBadgeName
        } else if let n = nested?.name, !n.isEmpty {
            self.badgeName = n
        } else {
            self.badgeName = nil
        }

        let candidates = [
            c.decodeLossyString(forKey: .badgeUrl),
            c.decodeLossyString(forKey: .badgeImage),
            nested?.imageSmallUrl ?? "",
            nested?.imageMediumUrl ?? "",
            nested?.badgeUrl ?? "",
            nested?.imageUrl ?? "",
        ]
        self.badgeImage = candidates.first(where: { !$0.isEmpty })
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(login, forKey: .login)
        try c.encode(avatar, forKey: .avatar)
        try c.encode(isVerified, forKey: .isVerified)
        try c.encode(isSponsor, forKey: .isSponsor)
        try c.encodeIfPresent(badgeImage, forKey: .badgeImage)
        try c.encodeIfPresent(badgeName, forKey: .badgeName)
        try c.encode(isOnline, forKey: .isOnline)
        try c.encode(permission, forKey: .permission)
        try c.encode(isBlocked, forKey: .isBlocked)
        try c.encode(isPermBlocked, forKey: .isPermBlocked)
        try c.encodeIfPresent(blockReason, forKey: .blockReason)
        try c.encodeIfPresent(blockExpireDate, forKey: .blockExpireDate)
    }
}

public struct ChannelBlockManageRequest: Encodable, Sendable {
    public let targetProfileId: Int
    public let isBlocked: Bool
    public let reason: String?
    public let expireDate: Int?
    public let isReasonShowingEnabled: Bool
    public let isPermBlocked: Bool

    public init(
        targetProfileId: Int,
        isBlocked: Bool,
        reason: String? = nil,
        expireDate: Int? = nil,
        isReasonShowingEnabled: Bool = false,
        isPermBlocked: Bool = false
    ) {
        self.targetProfileId = targetProfileId
        self.isBlocked = isBlocked
        self.reason = reason
        self.expireDate = expireDate
        self.isReasonShowingEnabled = isReasonShowingEnabled
        self.isPermBlocked = isPermBlocked
    }

    enum CodingKeys: String, CodingKey {
        case targetProfileId = "target_profile_id"
        case isBlocked = "is_blocked"
        case reason
        case expireDate = "expire_date"
        case isReasonShowingEnabled = "is_reason_showing_enabled"
        case isPermBlocked = "is_perm_blocked"
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(targetProfileId, forKey: .targetProfileId)
        try c.encode(isBlocked, forKey: .isBlocked)
        try c.encode(reason, forKey: .reason)
        try c.encode(expireDate, forKey: .expireDate)
        try c.encode(isReasonShowingEnabled, forKey: .isReasonShowingEnabled)
        try c.encode(isPermBlocked, forKey: .isPermBlocked)
    }
}

public struct ChannelPermissionManageRequest: Encodable, Sendable {
    public let targetProfileId: Int
    public let permission: Int

    public init(targetProfileId: Int, permission: Int) {
        self.targetProfileId = targetProfileId
        self.permission = permission
    }

    enum CodingKeys: String, CodingKey {
        case targetProfileId = "target_profile_id"
        case permission
    }
}

public struct EditorAvailableResponse: Decodable, Sendable {
    public let code: Int
    public let mediaUploadToken: String?

    enum CodingKeys: String, CodingKey {
        case code
        case mediaUploadToken = "media_upload_token"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.code = c.decodeLossyInt(forKey: .code)
        let raw = c.decodeLossyString(forKey: .mediaUploadToken)
        self.mediaUploadToken = raw.isEmpty ? nil : raw
    }
}

public struct ArticleUploadedImage: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let url: String
    public let hash: String
    public let width: Int
    public let height: Int

    public init(id: String, url: String, hash: String = "", width: Int = 0, height: Int = 0) {
        self.id = id
        self.url = url
        self.hash = hash
        self.width = width
        self.height = height
    }

    enum CodingKeys: String, CodingKey {
        case id, url, hash, width, height
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rawId = c.decodeLossyString(forKey: .id)
        self.id = rawId.isEmpty ? UUID().uuidString : rawId
        self.url = c.decodeLossyString(forKey: .url)
        self.hash = c.decodeLossyString(forKey: .hash)
        self.width = c.decodeLossyInt(forKey: .width)
        self.height = c.decodeLossyInt(forKey: .height)
    }
}

public struct ArticleUploadFileResponse: Decodable, Sendable {
    public let success: Int
    public let file: ArticleUploadedImage?

    enum CodingKeys: String, CodingKey {
        case success, file
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.success = c.decodeLossyInt(forKey: .success)
        self.file = try? c.decodeIfPresent(ArticleUploadedImage.self, forKey: .file)
    }
}

public enum ArticlePayloadBlockInput: Encodable, Sendable {
    case paragraph(id: String = UUID().uuidString.lowercased(), text: String)
    case header(id: String = UUID().uuidString.lowercased(), text: String, level: Int = 2)
    case quote(id: String = UUID().uuidString.lowercased(), text: String, caption: String = "")
    case media(id: String = UUID().uuidString.lowercased(), items: [ArticleUploadedImage])
    case delimiter(id: String = UUID().uuidString.lowercased())

    enum CodingKeys: String, CodingKey {
        case id, type, name, data
    }

    private struct ParagraphData: Encodable {
        let text: String
        let textLength: Int

        enum CodingKeys: String, CodingKey {
            case text
            case textLength = "text_length"
        }
    }

    private struct HeaderData: Encodable {
        let text: String
        let textLength: Int
        let level: Int

        enum CodingKeys: String, CodingKey {
            case text
            case textLength = "text_length"
            case level
        }
    }

    private struct QuoteData: Encodable {
        let text: String
        let caption: String
        let alignment: String
        let textLength: Int
        let captionLength: Int

        enum CodingKeys: String, CodingKey {
            case text, caption, alignment
            case textLength = "text_length"
            case captionLength = "caption_length"
        }
    }

    private struct MediaData: Encodable {
        let items: [ArticleUploadedImage]
        let itemCount: Int

        enum CodingKeys: String, CodingKey {
            case items
            case itemCount = "item_count"
        }
    }

    private struct EmptyData: Encodable {}

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .paragraph(let id, let text):
            try c.encode(id, forKey: .id)
            try c.encode("paragraph", forKey: .type)
            try c.encode("paragraph", forKey: .name)
            try c.encode(ParagraphData(text: text, textLength: text.count), forKey: .data)
        case .header(let id, let text, let level):
            try c.encode(id, forKey: .id)
            try c.encode("header", forKey: .type)
            try c.encode("header", forKey: .name)
            try c.encode(HeaderData(text: text, textLength: text.count, level: level), forKey: .data)
        case .quote(let id, let text, let caption):
            try c.encode(id, forKey: .id)
            try c.encode("quote", forKey: .type)
            try c.encode("quote", forKey: .name)
            try c.encode(
                QuoteData(
                    text: text,
                    caption: caption,
                    alignment: "left",
                    textLength: text.count,
                    captionLength: caption.count
                ),
                forKey: .data
            )
        case .media(let id, let items):
            try c.encode(id, forKey: .id)
            try c.encode("media", forKey: .type)
            try c.encode("media", forKey: .name)
            try c.encode(MediaData(items: items, itemCount: items.count), forKey: .data)
        case .delimiter(let id):
            try c.encode(id, forKey: .id)
            try c.encode("delimiter", forKey: .type)
            try c.encode("delimiter", forKey: .name)
            try c.encode(EmptyData(), forKey: .data)
        }
    }
}

public struct ArticlePayloadInput: Encodable, Sendable {
    public let time: Int64
    public let version: String
    public let blocks: [ArticlePayloadBlockInput]
    public let blockCount: Int

    public init(
        blocks: [ArticlePayloadBlockInput],
        time: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        version: String = "2.0.0"
    ) {
        self.time = time
        self.version = version
        self.blocks = blocks
        self.blockCount = blocks.count
    }

    enum CodingKeys: String, CodingKey {
        case time, version, blocks
        case blockCount = "block_count"
    }
}

public struct ArticleCreateEditRequest: Encodable, Sendable {
    public let isSigned: Bool
    public let repostArticleId: Int?
    public let payload: ArticlePayloadInput

    public init(
        isSigned: Bool,
        repostArticleId: Int? = nil,
        payload: ArticlePayloadInput
    ) {
        self.isSigned = isSigned
        self.repostArticleId = repostArticleId
        self.payload = payload
    }

    enum CodingKeys: String, CodingKey {
        case isSigned = "is_signed"
        case repostArticleId = "repost_article_id"
        case payload
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(isSigned, forKey: .isSigned)
        try c.encode(repostArticleId, forKey: .repostArticleId)
        try c.encode(payload, forKey: .payload)
    }
}

public struct ArticleSuggestionCreateEditRequest: Encodable, Sendable {
    public let isSigned: Bool
    public let payload: ArticlePayloadInput

    public init(isSigned: Bool, payload: ArticlePayloadInput) {
        self.isSigned = isSigned
        self.payload = payload
    }

    enum CodingKeys: String, CodingKey {
        case isSigned = "is_signed"
        case payload
    }
}

public struct ArticleMutationResponse: Decodable, Sendable {
    public let code: Int
    public let article: FeedArticle?

    enum CodingKeys: String, CodingKey {
        case code, article
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.code = c.decodeLossyInt(forKey: .code)
        self.article = try? c.decodeIfPresent(FeedArticle.self, forKey: .article)
    }
}
