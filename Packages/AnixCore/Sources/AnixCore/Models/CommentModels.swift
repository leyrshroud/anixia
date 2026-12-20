import Foundation

public enum CommentVoteType: Int, Codable, Hashable, Sendable {
    case none = 0
    case dislike = 1
    case like = 2
}

public enum CommentSortType: Int, CaseIterable, Identifiable, Codable, Sendable {
    case newest = 1
    case oldest = 2
    case popular = 3

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .newest: return "Сначала новые"
        case .oldest: return "Сначала старые"
        case .popular: return "Сначала популярные"
        }
    }

    public var shortTitle: String {
        switch self {
        case .newest: return "Новые"
        case .oldest: return "Старые"
        case .popular: return "Популярные"
        }
    }
}

public struct CommentAuthor: Codable, Hashable, Identifiable, Sendable {
    public let id: Int
    public let login: String
    public let avatar: String
    public let isVerified: Bool
    public let isSponsor: Bool
    public let banReason: String?
    public let isBanned: Bool
    public let privilegeLevel: Int
    public let badgeName: String?
    public let badgeImage: String?
    public let badgeType: Int
    public let friendCount: Int
    public let isOnline: Bool

    public init(
        id: Int = 0,
        login: String = "",
        avatar: String = "",
        isVerified: Bool = false,
        isSponsor: Bool = false,
        banReason: String? = nil,
        isBanned: Bool = false,
        privilegeLevel: Int = 0,
        badgeName: String? = nil,
        badgeImage: String? = nil,
        badgeType: Int = 0,
        friendCount: Int = 0,
        isOnline: Bool = false
    ) {
        self.id = id
        self.login = login
        self.avatar = avatar
        self.isVerified = isVerified
        self.isSponsor = isSponsor
        self.banReason = banReason
        self.isBanned = isBanned
        self.privilegeLevel = privilegeLevel
        self.badgeName = badgeName
        self.badgeImage = badgeImage
        self.badgeType = badgeType
        self.friendCount = friendCount
        self.isOnline = isOnline
    }

    private struct NestedBadge: Decodable {
        let name: String?
        let type: Int?
        let badgeUrl: String?
        let imageSmallUrl: String?
        let imageMediumUrl: String?
        let imageUrl: String?
        let image: String?

        enum CodingKeys: String, CodingKey {
            case name
            case type
            case badgeUrl = "badge_url"
            case imageSmallUrl = "image_small_url"
            case imageMediumUrl = "image_medium_url"
            case imageUrl = "image_url"
            case image
        }
    }

    private static func isLottieURL(_ url: String) -> Bool {
        let lower = url.lowercased()
        let stripped = lower.split(separator: "?").first.map(String.init) ?? lower
        return stripped.hasSuffix(".json") || stripped.hasSuffix(".lottie")
    }

    enum CodingKeys: String, CodingKey {
        case id
        case login
        case avatar
        case isVerified = "is_verified"
        case isSponsor = "is_sponsor"
        case banReason = "ban_reason"
        case isBanned = "is_banned"
        case privilegeLevel = "privilege_level"
        case badgeName = "badge_name"
        case badgeImage = "badge_image"
        case badgeUrl = "badge_url"
        case badgeType = "badge_type"
        case badge
        case friendCount = "friend_count"
        case isOnline = "is_online"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = c.decodeLossyInt(forKey: .id)
        self.login = c.decodeLossyString(forKey: .login)
        self.avatar = c.decodeLossyString(forKey: .avatar)
        self.isVerified = c.decodeLossyBool(forKey: .isVerified)
        self.isSponsor = c.decodeLossyBool(forKey: .isSponsor)
        self.banReason = try? c.decodeIfPresent(String.self, forKey: .banReason)
        self.isBanned = c.decodeLossyBool(forKey: .isBanned)
        self.privilegeLevel = c.decodeLossyInt(forKey: .privilegeLevel)
        self.friendCount = c.decodeLossyInt(forKey: .friendCount)
        self.isOnline = c.decodeLossyBool(forKey: .isOnline)
        let flatName = try? c.decodeIfPresent(String.self, forKey: .badgeName)
        let flatBadgeUrl = try? c.decodeIfPresent(String.self, forKey: .badgeUrl)
        let flatImage = try? c.decodeIfPresent(String.self, forKey: .badgeImage)
        let flatBadgeType = c.decodeLossyInt(forKey: .badgeType)
        let nested = try? c.decodeIfPresent(NestedBadge.self, forKey: .badge)
        self.badgeName = (flatName?.isEmpty == false ? flatName : nil) ?? nested?.name
        self.badgeType = flatBadgeType != 0 ? flatBadgeType : (nested?.type ?? 0)
        let candidates = [
            flatBadgeUrl,
            flatImage,
            nested?.imageSmallUrl,
            nested?.imageMediumUrl,
            nested?.imageUrl,
            nested?.badgeUrl,
            nested?.image
        ].compactMap { value -> String? in
            guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
                return nil
            }
            return trimmed
        }
        self.badgeImage = candidates.first(where: { !Self.isLottieURL($0) }) ?? candidates.first
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(login, forKey: .login)
        try c.encode(avatar, forKey: .avatar)
        try c.encode(isVerified, forKey: .isVerified)
        try c.encode(isSponsor, forKey: .isSponsor)
        try c.encodeIfPresent(banReason, forKey: .banReason)
        try c.encode(isBanned, forKey: .isBanned)
        try c.encode(privilegeLevel, forKey: .privilegeLevel)
        try c.encodeIfPresent(badgeName, forKey: .badgeName)
        try c.encodeIfPresent(badgeImage, forKey: .badgeImage)
        try c.encodeIfPresent(badgeImage, forKey: .badgeUrl)
        try c.encode(badgeType, forKey: .badgeType)
        try c.encode(friendCount, forKey: .friendCount)
        try c.encode(isOnline, forKey: .isOnline)
    }
}

public struct ReleaseComment: Codable, Hashable, Identifiable, Sendable {
    public let id: Int
    public let message: String
    public let timestamp: Int
    public let type: Int
    public let vote: Int
    public let profile: CommentAuthor
    public let parentCommentId: Int?
    public let voteCount: Int
    public let likesCount: Int
    public let isSpoiler: Bool
    public let isEdited: Bool
    public let isDeleted: Bool
    public let isReply: Bool
    public let replyCount: Int
    public let canLike: Bool
    public let postedAtEpisode: Int
    public let release: Release?

    public init(
        id: Int = 0,
        message: String = "",
        timestamp: Int = 0,
        type: Int = 0,
        vote: Int = 0,
        profile: CommentAuthor = CommentAuthor(),
        parentCommentId: Int? = nil,
        voteCount: Int = 0,
        likesCount: Int = 0,
        isSpoiler: Bool = false,
        isEdited: Bool = false,
        isDeleted: Bool = false,
        isReply: Bool = false,
        replyCount: Int = 0,
        canLike: Bool = true,
        postedAtEpisode: Int = 0,
        release: Release? = nil
    ) {
        self.id = id
        self.message = message
        self.timestamp = timestamp
        self.type = type
        self.vote = vote
        self.profile = profile
        self.parentCommentId = parentCommentId
        self.voteCount = voteCount
        self.likesCount = likesCount
        self.isSpoiler = isSpoiler
        self.isEdited = isEdited
        self.isDeleted = isDeleted
        self.isReply = isReply
        self.replyCount = replyCount
        self.canLike = canLike
        self.postedAtEpisode = postedAtEpisode
        self.release = release
    }

    public var voteType: CommentVoteType {
        CommentVoteType(rawValue: vote) ?? .none
    }

    enum CodingKeys: String, CodingKey {
        case id
        case message
        case timestamp
        case type
        case vote
        case profile
        case parentCommentId = "parent_comment_id"
        case voteCount = "vote_count"
        case likesCount = "likes_count"
        case isSpoiler = "is_spoiler"
        case isEdited = "is_edited"
        case isDeleted = "is_deleted"
        case isReply = "is_reply"
        case replyCount = "reply_count"
        case canLike = "can_like"
        case postedAtEpisode = "posted_at_episode"
        case release
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = c.decodeLossyInt(forKey: .id)
        self.message = c.decodeLossyString(forKey: .message)
        self.timestamp = c.decodeLossyInt(forKey: .timestamp)
        self.type = c.decodeLossyInt(forKey: .type)
        self.vote = c.decodeLossyInt(forKey: .vote)
        self.profile = (try? c.decode(CommentAuthor.self, forKey: .profile)) ?? CommentAuthor()
        self.parentCommentId = c.decodeLossyOptionalInt(forKey: .parentCommentId)
        self.voteCount = c.decodeLossyInt(forKey: .voteCount)
        self.likesCount = c.decodeLossyInt(forKey: .likesCount)
        self.isSpoiler = c.decodeLossyBool(forKey: .isSpoiler)
        self.isEdited = c.decodeLossyBool(forKey: .isEdited)
        self.isDeleted = c.decodeLossyBool(forKey: .isDeleted)
        self.isReply = c.decodeLossyBool(forKey: .isReply)
        self.replyCount = c.decodeLossyInt(forKey: .replyCount)
        self.canLike = c.decodeLossyBool(forKey: .canLike, default: true)
        self.postedAtEpisode = c.decodeLossyInt(forKey: .postedAtEpisode)
        self.release = try? c.decodeIfPresent(Release.self, forKey: .release)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(message, forKey: .message)
        try c.encode(timestamp, forKey: .timestamp)
        try c.encode(type, forKey: .type)
        try c.encode(vote, forKey: .vote)
        try c.encode(profile, forKey: .profile)
        try c.encodeIfPresent(parentCommentId, forKey: .parentCommentId)
        try c.encode(voteCount, forKey: .voteCount)
        try c.encode(likesCount, forKey: .likesCount)
        try c.encode(isSpoiler, forKey: .isSpoiler)
        try c.encode(isEdited, forKey: .isEdited)
        try c.encode(isDeleted, forKey: .isDeleted)
        try c.encode(isReply, forKey: .isReply)
        try c.encode(replyCount, forKey: .replyCount)
        try c.encode(canLike, forKey: .canLike)
        try c.encode(postedAtEpisode, forKey: .postedAtEpisode)
        try c.encodeIfPresent(release, forKey: .release)
    }

    public func applyingVote(_ nextVote: CommentVoteType) -> ReleaseComment {
        let old = voteType
        var delta = 0
        if old == .like { delta -= 1 }
        if old == .dislike { delta += 1 }
        if nextVote == .like { delta += 1 }
        if nextVote == .dislike { delta -= 1 }
        let likesDelta = (nextVote == .like ? 1 : 0) - (old == .like ? 1 : 0)
        return ReleaseComment(
            id: id,
            message: message,
            timestamp: timestamp,
            type: type,
            vote: nextVote.rawValue,
            profile: profile,
            parentCommentId: parentCommentId,
            voteCount: voteCount + delta,
            likesCount: max(0, likesCount + likesDelta),
            isSpoiler: isSpoiler,
            isEdited: isEdited,
            isDeleted: isDeleted,
            isReply: isReply,
            replyCount: replyCount,
            canLike: canLike,
            postedAtEpisode: postedAtEpisode,
            release: release
        )
    }
}

public struct CommentAddRequest: Encodable, Sendable {
    public let message: String
    public let spoiler: Bool
    public let parentCommentId: Int?
    public let replyToProfileId: Int?

    public init(
        message: String,
        spoiler: Bool = false,
        parentCommentId: Int? = nil,
        replyToProfileId: Int? = nil
    ) {
        self.message = message
        self.spoiler = spoiler
        self.parentCommentId = parentCommentId
        self.replyToProfileId = replyToProfileId
    }

    // The server expects camelCase keys in this body.
    enum CodingKeys: String, CodingKey {
        case message
        case spoiler
        case parentCommentId
        case replyToProfileId
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(message, forKey: .message)
        try c.encode(spoiler, forKey: .spoiler)
        try c.encode(parentCommentId, forKey: .parentCommentId)
        try c.encode(replyToProfileId, forKey: .replyToProfileId)
    }
}

public struct CommentEditRequest: Encodable, Sendable {
    public let message: String
    public let spoiler: Bool

    public init(message: String, spoiler: Bool = false) {
        self.message = message
        self.spoiler = spoiler
    }
}

public struct CommentResponse: Codable, Sendable {
    public let code: Int
    public let comment: ReleaseComment?

    public init(code: Int = 0, comment: ReleaseComment? = nil) {
        self.code = code
        self.comment = comment
    }

    enum CodingKeys: String, CodingKey {
        case code, comment
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.code = c.decodeLossyInt(forKey: .code)
        self.comment = try? c.decodeIfPresent(ReleaseComment.self, forKey: .comment)
    }
}

public struct DiscoverCommentsResponse: Codable, Sendable {
    public let code: Int
    public let content: [ReleaseComment]

    public init(code: Int = 0, content: [ReleaseComment] = []) {
        self.code = code
        self.content = content
    }

    enum CodingKeys: String, CodingKey {
        case code, content
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.code = c.decodeLossyInt(forKey: .code)
        self.content = (try? c.decode([ReleaseComment].self, forKey: .content)) ?? []
    }
}
