import Foundation

public struct ProfileToken: Codable, Equatable, Sendable {
    public let id: Int
    public let token: String

    public init(id: Int, token: String) {
        self.id = id
        self.token = token
    }
}

/// How a badge was awarded (the badge's `award` object).
public struct ProfileBadgeAward: Codable, Hashable, Sendable {
    /// `CLAIM_CODE`, `EPISODE_WATCHED`, `MANUAL`, `PROFILE_LIST_STATUS` (server may add new ones).
    public let trigger: String
    public let episodeName: String?
    public let profileListStatus: Int?
    public let releaseId: Int?
    public let releaseImage: String?
    public let releaseTitle: String?

    public init(
        trigger: String = "",
        episodeName: String? = nil,
        profileListStatus: Int? = nil,
        releaseId: Int? = nil,
        releaseImage: String? = nil,
        releaseTitle: String? = nil
    ) {
        self.trigger = trigger
        self.episodeName = episodeName
        self.profileListStatus = profileListStatus
        self.releaseId = releaseId
        self.releaseImage = releaseImage
        self.releaseTitle = releaseTitle
    }

    enum CodingKeys: String, CodingKey {
        case trigger
        case episodeName = "episode_name"
        case profileListStatus = "profile_list_status"
        case releaseId = "release_id"
        case releaseImage = "release_image"
        case releaseTitle = "release_title"
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return value
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.trigger = c.decodeLossyString(forKey: .trigger).uppercased()
        self.episodeName = Self.nonEmpty((try? c.decodeIfPresent(String.self, forKey: .episodeName)) ?? nil)
        self.profileListStatus = c.decodeLossyOptionalInt(forKey: .profileListStatus)
        let rid = c.decodeLossyOptionalInt(forKey: .releaseId)
        self.releaseId = (rid ?? 0) > 0 ? rid : nil
        self.releaseImage = Self.nonEmpty((try? c.decodeIfPresent(String.self, forKey: .releaseImage)) ?? nil)
        self.releaseTitle = Self.nonEmpty((try? c.decodeIfPresent(String.self, forKey: .releaseTitle)) ?? nil)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(trigger, forKey: .trigger)
        try c.encodeIfPresent(episodeName, forKey: .episodeName)
        try c.encodeIfPresent(profileListStatus, forKey: .profileListStatus)
        try c.encodeIfPresent(releaseId, forKey: .releaseId)
        try c.encodeIfPresent(releaseImage, forKey: .releaseImage)
        try c.encodeIfPresent(releaseTitle, forKey: .releaseTitle)
    }
}

public struct ProfileBadge: Codable, Hashable, Identifiable, Sendable {
    public let id: Int
    public let name: String
    public let type: Int
    public let imageUrl: String
    public let lottieUrl: String?
    public let rarity: String?
    public let isShowcased: Bool
    public let isSelected: Bool
    public let description: String?
    /// Unix seconds when the profile received the badge (0 if unknown).
    public let timestamp: Int
    public let categoryId: Int?
    public let categoryTitle: String?
    public let award: ProfileBadgeAward?
    /// `false` means the badge can no longer be obtained; `nil` means the server did not say.
    public let isAvailable: Bool?
    public let isOwned: Bool
    /// Share of users owning the badge, in percent (e.g. `4.64`).
    public let ownershipPercentage: Double?

    public init(
        id: Int = 0,
        name: String = "",
        type: Int = 0,
        imageUrl: String = "",
        lottieUrl: String? = nil,
        rarity: String? = nil,
        isShowcased: Bool = false,
        isSelected: Bool = false,
        description: String? = nil,
        timestamp: Int = 0,
        categoryId: Int? = nil,
        categoryTitle: String? = nil,
        award: ProfileBadgeAward? = nil,
        isAvailable: Bool? = nil,
        isOwned: Bool = true,
        ownershipPercentage: Double? = nil
    ) {
        self.id = id
        self.name = name
        self.type = type
        self.imageUrl = imageUrl
        self.lottieUrl = lottieUrl
        self.rarity = rarity
        self.isShowcased = isShowcased
        self.isSelected = isSelected
        self.description = description
        self.timestamp = timestamp
        self.categoryId = categoryId
        self.categoryTitle = categoryTitle
        self.award = award
        self.isAvailable = isAvailable
        self.isOwned = isOwned
        self.ownershipPercentage = ownershipPercentage
    }

    /// Copy with a different showcase flag (used after pin / unpin).
    public func withShowcased(_ value: Bool) -> ProfileBadge {
        ProfileBadge(
            id: id, name: name, type: type, imageUrl: imageUrl, lottieUrl: lottieUrl,
            rarity: rarity, isShowcased: value, isSelected: isSelected,
            description: description, timestamp: timestamp, categoryId: categoryId,
            categoryTitle: categoryTitle, award: award, isAvailable: isAvailable,
            isOwned: isOwned, ownershipPercentage: ownershipPercentage
        )
    }

    enum CodingKeys: String, CodingKey {
        case id, name, type, rarity, description, timestamp, category, award
        case imageUrl = "image_url"
        case badgeUrl = "badge_url"
        case imageMediumUrl = "image_medium_url"
        case imageSmallUrl = "image_small_url"
        case isShowcased = "is_showcased"
        case isSelected = "is_selected"
        case isAvailable = "is_available"
        case isOwned = "is_owned"
        case ownershipPercentage = "ownership_percentage"
    }

    private struct Category: Codable {
        let id: Int?
        let title: String?
    }

    private static func isLottieURL(_ url: String) -> Bool {
        let lower = url.lowercased()
        let stripped = lower.split(separator: "?").first.map(String.init) ?? lower
        return stripped.hasSuffix(".json") || stripped.hasSuffix(".lottie")
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = c.decodeLossyInt(forKey: .id)
        self.name = c.decodeLossyString(forKey: .name)
        self.type = c.decodeLossyInt(forKey: .type)
        self.rarity = (try? c.decodeIfPresent(String.self, forKey: .rarity)) ?? nil
        self.isShowcased = c.decodeLossyBool(forKey: .isShowcased)
        self.isSelected = c.decodeLossyBool(forKey: .isSelected)

        let rawDescription = (try? c.decodeIfPresent(String.self, forKey: .description)) ?? nil
        let trimmedDescription = rawDescription?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.description = trimmedDescription.isEmpty ? nil : trimmedDescription
        self.timestamp = c.decodeLossyInt(forKey: .timestamp)

        let category = (try? c.decodeIfPresent(Category.self, forKey: .category)) ?? nil
        self.categoryId = category?.id
        let title = category?.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.categoryTitle = title.isEmpty ? nil : title

        self.award = (try? c.decodeIfPresent(ProfileBadgeAward.self, forKey: .award)) ?? nil
        if c.contains(.isAvailable), (try? c.decodeNil(forKey: .isAvailable)) == false {
            self.isAvailable = c.decodeLossyBool(forKey: .isAvailable, default: true)
        } else {
            self.isAvailable = nil
        }
        self.isOwned = c.decodeLossyBool(forKey: .isOwned, default: true)
        if c.contains(.ownershipPercentage), (try? c.decodeNil(forKey: .ownershipPercentage)) == false {
            let pct = c.decodeLossyDouble(forKey: .ownershipPercentage, default: -1)
            self.ownershipPercentage = pct >= 0 ? pct : nil
        } else {
            self.ownershipPercentage = nil
        }

        let candidates = [
            c.decodeLossyString(forKey: .imageMediumUrl),
            c.decodeLossyString(forKey: .imageSmallUrl),
            c.decodeLossyString(forKey: .imageUrl),
            c.decodeLossyString(forKey: .badgeUrl),
        ].filter { !$0.isEmpty }

        self.imageUrl = candidates.first(where: { !Self.isLottieURL($0) }) ?? ""
        self.lottieUrl = candidates.first(where: { Self.isLottieURL($0) })
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(type, forKey: .type)
        try c.encode(imageUrl, forKey: .imageUrl)
        try c.encodeIfPresent(lottieUrl, forKey: .badgeUrl)
        try c.encodeIfPresent(rarity, forKey: .rarity)
        try c.encode(isShowcased, forKey: .isShowcased)
        try c.encode(isSelected, forKey: .isSelected)
        try c.encodeIfPresent(description, forKey: .description)
        try c.encode(timestamp, forKey: .timestamp)
        if categoryId != nil || categoryTitle != nil {
            try c.encode(Category(id: categoryId, title: categoryTitle), forKey: .category)
        }
        try c.encodeIfPresent(award, forKey: .award)
        try c.encodeIfPresent(isAvailable, forKey: .isAvailable)
        try c.encode(isOwned, forKey: .isOwned)
        try c.encodeIfPresent(ownershipPercentage, forKey: .ownershipPercentage)
    }
}

public struct ProfileBadgeSection: Codable, Hashable, Identifiable, Sendable {
    public let id: Int
    public let title: String
    public let count: Int
    public let content: [ProfileBadge]

    public init(id: Int = 0, title: String = "", count: Int = 0, content: [ProfileBadge] = []) {
        self.id = id
        self.title = title
        self.count = count
        self.content = content
    }

    enum CodingKeys: String, CodingKey {
        case id, title, count, content
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = c.decodeLossyInt(forKey: .id)
        self.title = c.decodeLossyString(forKey: .title).trimmingCharacters(in: .whitespacesAndNewlines)
        self.content = (try? c.decode([ProfileBadge].self, forKey: .content)) ?? []
        self.count = max(c.decodeLossyInt(forKey: .count, default: self.content.count), self.content.count)
    }

    /// The server sends an empty title for the catch-all category, shown as «Прочие».
    public var displayTitle: String {
        title.isEmpty ? "Прочие" : title
    }

    /// Badges the section preview did not include and that must be paged in.
    public var hiddenCount: Int {
        max(0, count - content.count)
    }
}

public struct ProfileBadgeListResponse: Codable, Sendable {
    public let code: Int
    public let showcased: [ProfileBadge]
    public let recent: [ProfileBadge]
    public let sections: [ProfileBadgeSection]
    public let totalCount: Int

    public init(
        code: Int = 0,
        showcased: [ProfileBadge] = [],
        recent: [ProfileBadge] = [],
        sections: [ProfileBadgeSection] = [],
        totalCount: Int = 0
    ) {
        self.code = code
        self.showcased = showcased
        self.recent = recent
        self.sections = sections
        self.totalCount = totalCount
    }

    enum CodingKeys: String, CodingKey {
        case code, showcased, recent, sections
        case totalCount = "total_count"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.code = c.decodeLossyInt(forKey: .code)
        self.showcased = (try? c.decode([ProfileBadge].self, forKey: .showcased)) ?? []
        self.recent = (try? c.decode([ProfileBadge].self, forKey: .recent)) ?? []
        self.sections = (try? c.decode([ProfileBadgeSection].self, forKey: .sections)) ?? []
        let summed = self.sections.reduce(0) { $0 + $1.count }
        self.totalCount = c.decodeLossyInt(forKey: .totalCount, default: summed)
    }
}

public struct ProfileLoginHistoryItem: Codable, Hashable, Identifiable, Sendable {
    public let id: Int
    public let newLogin: String
    public let timestamp: Int

    public init(id: Int = 0, newLogin: String = "", timestamp: Int = 0) {
        self.id = id
        self.newLogin = newLogin
        self.timestamp = timestamp
    }

    enum CodingKeys: String, CodingKey {
        case id, timestamp
        case newLogin
        case newLoginSnake = "new_login"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = c.decodeLossyInt(forKey: .id)
        self.timestamp = c.decodeLossyInt(forKey: .timestamp)
        let camel = c.decodeLossyString(forKey: .newLogin)
        self.newLogin = camel.isEmpty ? c.decodeLossyString(forKey: .newLoginSnake) : camel
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(newLogin, forKey: .newLogin)
        try c.encode(timestamp, forKey: .timestamp)
    }
}

public struct AvailableProfileTheme: Codable, Hashable, Identifiable, Sendable {
    /// «Без темы».
    static let noneId = 2

    public let id: Int
    public let name: String

    public init(id: Int = 0, name: String = "") {
        self.id = id
        self.name = name
    }

    enum CodingKeys: String, CodingKey {
        case id, name
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = c.decodeLossyInt(forKey: .id)
        self.name = c.decodeLossyString(forKey: .name)
    }
}

/// Look of the profile showcase. The server sends the same fields inside the profile itself.
public struct ProfileTheme: Decodable, Hashable, Sendable {
    public let enabled: Bool
    public let backgroundUrl: String?
    public let backgroundMode: String?
    public let gradientStartColor: String?
    public let gradientEndColor: String?
    public let gradientAngle: String?
    public let backgroundAlpha: Double?
    public let iconResName: String?
    public let iconUrl: String?
    public let iconColor: String?
    public let iconAlpha: Double?
    public let iconDensity: String?
    public let iconSize: String?
    public let animationEnabled: Bool
    public let animationSpeed: String?

    init(profile: Profile) {
        enabled = profile.themeEnabled
        backgroundUrl = profile.themeBackgroundUrl
        backgroundMode = profile.themeBackgroundMode
        gradientStartColor = profile.themeGradientStartColor
        gradientEndColor = profile.themeGradientEndColor
        gradientAngle = profile.themeGradientAngle
        backgroundAlpha = profile.themeBackgroundAlpha
        iconResName = profile.themeIconResName
        iconUrl = profile.themeIconUrl
        iconColor = profile.themeIconColor
        iconAlpha = profile.themeIconAlpha
        iconDensity = profile.themeIconDensity
        iconSize = profile.themeIconSize
        animationEnabled = profile.themeAnimationEnabled
        animationSpeed = profile.themeAnimationSpeed
    }

    enum CodingKeys: String, CodingKey {
        case enabled = "theme_enabled"
        case backgroundUrl = "theme_background_url"
        case backgroundMode = "theme_background_mode"
        case gradientStartColor = "theme_gradient_start_color"
        case gradientEndColor = "theme_gradient_end_color"
        case gradientAngle = "theme_gradient_angle"
        case backgroundAlpha = "theme_background_alpha"
        case iconResName = "theme_icon_res_name"
        case iconUrl = "theme_icon_url"
        case iconColor = "theme_icon_color"
        case iconAlpha = "theme_icon_alpha"
        case iconDensity = "theme_icon_density"
        case iconSize = "theme_icon_size"
        case animationEnabled = "theme_animation_enabled"
        case animationSpeed = "theme_animation_speed"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // A theme sent without the flag is an enabled one, as in the original app.
        self.enabled = c.decodeLossyBool(forKey: .enabled, default: true)
        self.backgroundUrl = try? c.decodeIfPresent(String.self, forKey: .backgroundUrl)
        self.backgroundMode = try? c.decodeIfPresent(String.self, forKey: .backgroundMode)
        self.gradientStartColor = try? c.decodeIfPresent(String.self, forKey: .gradientStartColor)
        self.gradientEndColor = try? c.decodeIfPresent(String.self, forKey: .gradientEndColor)
        self.gradientAngle = try? c.decodeIfPresent(String.self, forKey: .gradientAngle)
        self.backgroundAlpha = try? c.decodeIfPresent(Double.self, forKey: .backgroundAlpha)
        self.iconResName = try? c.decodeIfPresent(String.self, forKey: .iconResName)
        self.iconUrl = try? c.decodeIfPresent(String.self, forKey: .iconUrl)
        self.iconColor = try? c.decodeIfPresent(String.self, forKey: .iconColor)
        self.iconAlpha = try? c.decodeIfPresent(Double.self, forKey: .iconAlpha)
        self.iconDensity = try? c.decodeIfPresent(String.self, forKey: .iconDensity)
        self.iconSize = try? c.decodeIfPresent(String.self, forKey: .iconSize)
        self.animationEnabled = c.decodeLossyBool(forKey: .animationEnabled)
        self.animationSpeed = try? c.decodeIfPresent(String.self, forKey: .animationSpeed)
    }
}

extension ProfileTheme {
    /// «Без темы».
    public static let none = ProfileTheme(profile: Profile(id: 0, login: ""))

    /// There is something to draw: a colour, a picture or an icon.
    public var isVisible: Bool {
        enabled && [gradientStartColor, gradientEndColor, backgroundUrl, iconUrl, iconResName]
            .contains { !($0 ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
}

public struct SelectThemeResponse: Decodable, Sendable {
    public let theme: ProfileTheme?

    enum CodingKeys: String, CodingKey {
        case theme
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.theme = try? c.decodeIfPresent(ProfileTheme.self, forKey: .theme)
    }
}

/// The showcase theme chosen a moment ago. The profile may keep coming with the old look for a while,
/// and the reply to the choice may come without any look at all, so neither is trusted blindly.
public struct ProfileThemeChange: Sendable {
    public let profileId: Int
    /// `nil` when the reply had nothing to draw: only the server profile knows the new look.
    public let theme: ProfileTheme?
    /// Looks shown before the choice: getting one of them means the server has not caught up yet.
    private let outdated: Set<ProfileTheme>
    private let date: Date

    private static let lifetime: TimeInterval = 300

    public init(
        chosenId: Int,
        reply: ProfileTheme?,
        shown profile: Profile,
        after recent: ProfileThemeChange? = nil,
        date: Date = Date()
    ) {
        let theme: ProfileTheme? = chosenId == AvailableProfileTheme.noneId
            ? ProfileTheme.none
            : (reply?.isVisible == true ? reply : nil)
        var outdated: Set<ProfileTheme> = [profile.theme]
        if let recent, recent.profileId == profile.id {
            outdated.formUnion(recent.outdated)
            if let superseded = recent.theme { outdated.insert(superseded) }
        }
        if let theme { outdated.remove(theme) }
        self.profileId = profile.id
        self.theme = theme
        self.outdated = outdated
        self.date = date
    }

    /// The server still answers with a look from before the choice.
    public func isPending(for profile: Profile, now: Date = Date()) -> Bool {
        profile.id == profileId && outdated.contains(profile.theme) && now.timeIntervalSince(date) <= Self.lifetime
    }

    /// The profile as it should be shown while the change is pending.
    public func applied(to profile: Profile) -> Profile {
        guard profile.id == profileId, let theme else { return profile }
        return profile.updatingTheme(theme)
    }
}

public struct FriendStatusResponse: Codable, Sendable {
    public let code: Int
    public let friendStatus: Int?

    public init(code: Int = 0, friendStatus: Int? = nil) {
        self.code = code
        self.friendStatus = friendStatus
    }

    enum CodingKeys: String, CodingKey {
        case code
        case friendStatus = "friend_status"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.code = c.decodeLossyInt(forKey: .code)
        self.friendStatus = c.decodeLossyOptionalInt(forKey: .friendStatus)
    }
}

/// Badge edit response: `{ code, badge }`.
public struct ProfileBadgeEditResponse: Decodable, Sendable {
    public let code: Int
    public let badge: ProfileBadge?

    enum CodingKeys: String, CodingKey { case code, badge }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        badge = try? c.decodeIfPresent(ProfileBadge.self, forKey: .badge)
    }
}

public struct ProfileSocialResponse: Codable, Sendable {
    public let code: Int
    public let vkPage: String
    public let tgPage: String
    public let instPage: String
    public let ttPage: String
    public let discordPage: String

    public init(
        code: Int = 0,
        vkPage: String = "",
        tgPage: String = "",
        instPage: String = "",
        ttPage: String = "",
        discordPage: String = ""
    ) {
        self.code = code
        self.vkPage = vkPage
        self.tgPage = tgPage
        self.instPage = instPage
        self.ttPage = ttPage
        self.discordPage = discordPage
    }

    enum CodingKeys: String, CodingKey {
        case code
        case vkPage = "vk_page"
        case tgPage = "tg_page"
        case instPage = "inst_page"
        case ttPage = "tt_page"
        case discordPage = "discord_page"
        case vkPageCamel = "vkPage"
        case tgPageCamel = "tgPage"
        case instPageCamel = "instPage"
        case ttPageCamel = "ttPage"
        case discordPageCamel = "discordPage"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.code = c.decodeLossyInt(forKey: .code)
        let vk = c.decodeLossyString(forKey: .vkPage)
        let tg = c.decodeLossyString(forKey: .tgPage)
        let inst = c.decodeLossyString(forKey: .instPage)
        let tt = c.decodeLossyString(forKey: .ttPage)
        let discord = c.decodeLossyString(forKey: .discordPage)
        self.vkPage = vk.isEmpty ? c.decodeLossyString(forKey: .vkPageCamel) : vk
        self.tgPage = tg.isEmpty ? c.decodeLossyString(forKey: .tgPageCamel) : tg
        self.instPage = inst.isEmpty ? c.decodeLossyString(forKey: .instPageCamel) : inst
        self.ttPage = tt.isEmpty ? c.decodeLossyString(forKey: .ttPageCamel) : tt
        self.discordPage = discord.isEmpty ? c.decodeLossyString(forKey: .discordPageCamel) : discord
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(code, forKey: .code)
        try c.encode(vkPage, forKey: .vkPage)
        try c.encode(tgPage, forKey: .tgPage)
        try c.encode(instPage, forKey: .instPage)
        try c.encode(ttPage, forKey: .ttPage)
        try c.encode(discordPage, forKey: .discordPage)
    }
}

public struct ProfilePreferences: Codable, Sendable {
    public let code: Int
    public let status: String
    public let avatar: String
    public let badge: ProfileBadge?
    public let emailHint: String?
    public let availableThemes: [AvailableProfileTheme]
    public let selectedThemeId: Int
    public let privacyStats: Int
    public let privacyCounts: Int
    public let privacySocial: Int
    public let privacyFriendRequests: Int
    public let isVkBound: Bool
    public let isGoogleBound: Bool
    public let isTelegramBound: Bool
    public let isYandexBound: Bool
    public let isIncognito: Bool
    public let isChangeAvatarBanned: Bool
    public let isChangeLoginBanned: Bool
    public let vkPage: String
    public let tgPage: String
    public let instPage: String
    public let ttPage: String
    public let discordPage: String
    /// «Скрывать виджеты каналов»: hide channel blocks on the episode picker (account-wide).
    public let episodeChannelWidgetsHidden: Bool

    public init(
        code: Int = 0,
        status: String = "",
        avatar: String = "",
        badge: ProfileBadge? = nil,
        emailHint: String? = nil,
        availableThemes: [AvailableProfileTheme] = [],
        selectedThemeId: Int = 0,
        privacyStats: Int = 0,
        privacyCounts: Int = 0,
        privacySocial: Int = 0,
        privacyFriendRequests: Int = 0,
        isVkBound: Bool = false,
        isGoogleBound: Bool = false,
        isTelegramBound: Bool = false,
        isYandexBound: Bool = false,
        isIncognito: Bool = false,
        isChangeAvatarBanned: Bool = false,
        isChangeLoginBanned: Bool = false,
        vkPage: String = "",
        tgPage: String = "",
        instPage: String = "",
        ttPage: String = "",
        discordPage: String = "",
        episodeChannelWidgetsHidden: Bool = false
    ) {
        self.code = code
        self.status = status
        self.avatar = avatar
        self.badge = badge
        self.emailHint = emailHint
        self.availableThemes = availableThemes
        self.selectedThemeId = selectedThemeId
        self.privacyStats = privacyStats
        self.privacyCounts = privacyCounts
        self.privacySocial = privacySocial
        self.privacyFriendRequests = privacyFriendRequests
        self.isVkBound = isVkBound
        self.isGoogleBound = isGoogleBound
        self.isTelegramBound = isTelegramBound
        self.isYandexBound = isYandexBound
        self.isIncognito = isIncognito
        self.isChangeAvatarBanned = isChangeAvatarBanned
        self.isChangeLoginBanned = isChangeLoginBanned
        self.vkPage = vkPage
        self.tgPage = tgPage
        self.instPage = instPage
        self.ttPage = ttPage
        self.discordPage = discordPage
        self.episodeChannelWidgetsHidden = episodeChannelWidgetsHidden
    }

    enum CodingKeys: String, CodingKey {
        case code, status, avatar, badge
        case episodeChannelWidgetsHidden = "episode_channel_widgets_hidden"
        case episodeChannelWidgetsHiddenCamel = "episodeChannelWidgetsHidden"
        case emailHint = "email_hint"
        case availableThemes = "available_themes"
        case selectedThemeId = "selected_theme_id"
        case privacyStats = "privacy_stats"
        case privacyCounts = "privacy_counts"
        case privacySocial = "privacy_social"
        case privacyFriendRequests = "privacy_friend_requests"
        case isVkBound = "is_vk_bound"
        case isGoogleBound = "is_google_bound"
        case isTelegramBound = "is_telegram_bound"
        case isYandexBound = "is_yandex_bound"
        case isIncognito = "is_incognito"
        case isChangeAvatarBanned = "is_change_avatar_banned"
        case isChangeLoginBanned = "is_change_login_banned"
        case vkPage
        case tgPage
        case instPage
        case ttPage
        case discordPage
        case vkPageSnake = "vk_page"
        case tgPageSnake = "tg_page"
        case instPageSnake = "inst_page"
        case ttPageSnake = "tt_page"
        case discordPageSnake = "discord_page"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.code = c.decodeLossyInt(forKey: .code)
        self.status = c.decodeLossyString(forKey: .status)
        self.avatar = c.decodeLossyString(forKey: .avatar)
        self.badge = try? c.decodeIfPresent(ProfileBadge.self, forKey: .badge)
        self.episodeChannelWidgetsHidden = c.contains(.episodeChannelWidgetsHidden)
            ? c.decodeLossyBool(forKey: .episodeChannelWidgetsHidden)
            : c.decodeLossyBool(forKey: .episodeChannelWidgetsHiddenCamel)
        self.emailHint = try? c.decodeIfPresent(String.self, forKey: .emailHint)
        self.availableThemes = (try? c.decode([AvailableProfileTheme].self, forKey: .availableThemes)) ?? []
        self.selectedThemeId = c.decodeLossyInt(forKey: .selectedThemeId)
        self.privacyStats = c.decodeLossyInt(forKey: .privacyStats)
        self.privacyCounts = c.decodeLossyInt(forKey: .privacyCounts)
        self.privacySocial = c.decodeLossyInt(forKey: .privacySocial)
        self.privacyFriendRequests = c.decodeLossyInt(forKey: .privacyFriendRequests)
        self.isVkBound = c.decodeLossyBool(forKey: .isVkBound)
        self.isGoogleBound = c.decodeLossyBool(forKey: .isGoogleBound)
        self.isTelegramBound = c.decodeLossyBool(forKey: .isTelegramBound)
        self.isYandexBound = c.decodeLossyBool(forKey: .isYandexBound)
        self.isIncognito = c.decodeLossyBool(forKey: .isIncognito)
        self.isChangeAvatarBanned = c.decodeLossyBool(forKey: .isChangeAvatarBanned)
        self.isChangeLoginBanned = c.decodeLossyBool(forKey: .isChangeLoginBanned)
        let vk = c.decodeLossyString(forKey: .vkPage)
        let tg = c.decodeLossyString(forKey: .tgPage)
        let inst = c.decodeLossyString(forKey: .instPage)
        let tt = c.decodeLossyString(forKey: .ttPage)
        let discord = c.decodeLossyString(forKey: .discordPage)
        self.vkPage = vk.isEmpty ? c.decodeLossyString(forKey: .vkPageSnake) : vk
        self.tgPage = tg.isEmpty ? c.decodeLossyString(forKey: .tgPageSnake) : tg
        self.instPage = inst.isEmpty ? c.decodeLossyString(forKey: .instPageSnake) : inst
        self.ttPage = tt.isEmpty ? c.decodeLossyString(forKey: .ttPageSnake) : tt
        self.discordPage = discord.isEmpty ? c.decodeLossyString(forKey: .discordPageSnake) : discord
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(code, forKey: .code)
        try c.encode(status, forKey: .status)
        try c.encode(avatar, forKey: .avatar)
        try c.encodeIfPresent(badge, forKey: .badge)
        try c.encodeIfPresent(emailHint, forKey: .emailHint)
        try c.encode(availableThemes, forKey: .availableThemes)
        try c.encode(selectedThemeId, forKey: .selectedThemeId)
        try c.encode(privacyStats, forKey: .privacyStats)
        try c.encode(privacyCounts, forKey: .privacyCounts)
        try c.encode(privacySocial, forKey: .privacySocial)
        try c.encode(privacyFriendRequests, forKey: .privacyFriendRequests)
        try c.encode(isVkBound, forKey: .isVkBound)
        try c.encode(isGoogleBound, forKey: .isGoogleBound)
        try c.encode(isTelegramBound, forKey: .isTelegramBound)
        try c.encode(isYandexBound, forKey: .isYandexBound)
        try c.encode(isIncognito, forKey: .isIncognito)
        try c.encode(isChangeAvatarBanned, forKey: .isChangeAvatarBanned)
        try c.encode(isChangeLoginBanned, forKey: .isChangeLoginBanned)
        try c.encode(vkPage, forKey: .vkPage)
        try c.encode(tgPage, forKey: .tgPage)
        try c.encode(instPage, forKey: .instPage)
        try c.encode(ttPage, forKey: .ttPage)
        try c.encode(discordPage, forKey: .discordPage)
        try c.encode(episodeChannelWidgetsHidden, forKey: .episodeChannelWidgetsHidden)
    }
}

public struct ProfileRole: Codable, Hashable, Identifiable, Sendable {
    public let id: Int
    public let name: String
    public let color: String

    public init(id: Int = 0, name: String = "", color: String = "") {
        self.id = id
        self.name = name
        self.color = color
    }

    enum CodingKeys: String, CodingKey {
        case id, name, color
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = c.decodeLossyInt(forKey: .id)
        self.name = c.decodeLossyString(forKey: .name)
        self.color = c.decodeLossyString(forKey: .color)
    }
}

public struct ProfilePreferredType: Codable, Hashable, Identifiable, Sendable {
    public var id: String { name }
    public let name: String
    public let percentage: Int

    public init(name: String = "", percentage: Int = 0) {
        self.name = name
        self.percentage = percentage
    }

    enum CodingKeys: String, CodingKey {
        case name, percentage
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.name = c.decodeLossyString(forKey: .name)
        let pctDouble = c.decodeLossyDouble(forKey: .percentage)
        self.percentage = Int.lossyExact(pctDouble.rounded()) ?? 0
    }
}

public struct ProfileWatchDynamics: Codable, Hashable, Identifiable, Sendable {
    public let id: Int
    public let timestamp: Int
    public let day: Int
    public let count: Int

    public init(id: Int = 0, timestamp: Int = 0, day: Int = 0, count: Int = 0) {
        self.id = id
        self.timestamp = timestamp
        self.day = day
        self.count = count
    }

    enum CodingKeys: String, CodingKey {
        case id, timestamp, day, count
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = c.decodeLossyInt(forKey: .id)
        self.timestamp = c.decodeLossyInt(forKey: .timestamp)
        self.day = c.decodeLossyInt(forKey: .day)
        self.count = c.decodeLossyInt(forKey: .count)
    }
}

public struct Profile: Codable, Identifiable, Hashable, Sendable {
    public let id: Int
    public let login: String
    public let avatar: String
    public let avatarAnimation: String
    public let cover: String
    public let coverAnimation: String
    public let status: String
    public let isOnline: Bool
    public let isVerified: Bool
    public let isSponsor: Bool
    public let isBanned: Bool
    public let isPermBanned: Bool
    public let banReason: String?
    public let banExpires: Int
    public let privilegeLevel: Int
    public let watchingCount: Int
    public let planCount: Int
    public let completedCount: Int
    public let holdOnCount: Int
    public let droppedCount: Int
    public let favoriteCount: Int
    public let commentCount: Int
    public let collectionCount: Int
    public let videoCount: Int
    public let friendCount: Int
    public let watchedEpisodeCount: Int
    public let watchedTime: Int
    public let ratingScore: Int
    public let registerDate: Int
    public let lastActivityTime: Int
    public let history: [Release]
    public let votes: [Release]
    public let badge: ProfileBadge?
    public let badgeCount: Int
    public let badgesPreview: [ProfileBadge]
    public let roles: [ProfileRole]
    public let friendsPreview: [CommentAuthor]
    public let collectionsPreview: [AnimeCollection]
    public let commentsPreview: [ReleaseComment]
    public let releaseVideosPreview: [ReleaseVideoItem]
    public let watchDynamics: [ProfileWatchDynamics]
    public let preferredGenres: [ProfilePreferredType]
    public let preferredAudiences: [ProfilePreferredType]
    public let preferredThemes: [ProfilePreferredType]
    public let pinnedSectionId: Int
    public let friendStatus: Int?
    public let isPrivate: Bool
    public let isStatsHidden: Bool
    public let isCountsHidden: Bool
    public let isSocialHidden: Bool
    public let isFriendRequestsDisallowed: Bool
    public let isIncognito: Bool
    public let isBlocked: Bool
    public let isMeBlocked: Bool
    public let isVkBound: Bool
    public let isGoogleBound: Bool
    public let isTelegramBound: Bool
    public let isYandexBound: Bool
    public private(set) var themeEnabled: Bool
    public private(set) var themeBackgroundUrl: String?
    public private(set) var themeBackgroundMode: String?
    public private(set) var themeGradientStartColor: String?
    public private(set) var themeGradientEndColor: String?
    public private(set) var themeGradientAngle: String?
    public private(set) var themeBackgroundAlpha: Double?
    public private(set) var themeIconResName: String?
    public private(set) var themeIconUrl: String?
    public private(set) var themeIconColor: String?
    public private(set) var themeIconAlpha: Double?
    public private(set) var themeIconDensity: String?
    public private(set) var themeIconSize: String?
    public private(set) var themeAnimationEnabled: Bool
    public private(set) var themeAnimationSpeed: String?
    public let vkPage: String
    public let tgPage: String
    public let instPage: String
    public let ttPage: String
    public let discordPage: String

    public var totalListCount: Int {
        watchingCount + planCount + completedCount + holdOnCount + droppedCount
    }

    public var resolvedCoverURL: String {
        cover.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var resolvedCoverAnimationURL: String {
        coverAnimation.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var resolvedAvatarAnimationURL: String {
        avatarAnimation.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var hasSocialContacts: Bool {
        ![vkPage, tgPage, instPage, ttPage, discordPage]
            .allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    public var hasVisualShowcaseTheme: Bool {
        themeEnabled
    }

    public func updatingFriendStatus(_ newStatus: Int?) -> Profile {
        let delta: Int = {
            if friendStatus == 2 && newStatus != 2 { return -1 }
            if friendStatus != 2 && newStatus == 2 { return 1 }
            return 0
        }()
        return Profile(
            id: id,
            login: login,
            avatar: avatar,
            avatarAnimation: avatarAnimation,
            cover: cover,
            coverAnimation: coverAnimation,
            status: status,
            isOnline: isOnline,
            isVerified: isVerified,
            isSponsor: isSponsor,
            isBanned: isBanned,
            isPermBanned: isPermBanned,
            banReason: banReason,
            banExpires: banExpires,
            privilegeLevel: privilegeLevel,
            watchingCount: watchingCount,
            planCount: planCount,
            completedCount: completedCount,
            holdOnCount: holdOnCount,
            droppedCount: droppedCount,
            favoriteCount: favoriteCount,
            commentCount: commentCount,
            collectionCount: collectionCount,
            videoCount: videoCount,
            friendCount: max(0, friendCount + delta),
            watchedEpisodeCount: watchedEpisodeCount,
            watchedTime: watchedTime,
            ratingScore: ratingScore,
            registerDate: registerDate,
            lastActivityTime: lastActivityTime,
            history: history,
            votes: votes,
            badge: badge,
            badgeCount: badgeCount,
            badgesPreview: badgesPreview,
            roles: roles,
            friendsPreview: friendsPreview,
            collectionsPreview: collectionsPreview,
            commentsPreview: commentsPreview,
            releaseVideosPreview: releaseVideosPreview,
            watchDynamics: watchDynamics,
            preferredGenres: preferredGenres,
            preferredAudiences: preferredAudiences,
            preferredThemes: preferredThemes,
            pinnedSectionId: pinnedSectionId,
            friendStatus: newStatus,
            isPrivate: isPrivate,
            isStatsHidden: isStatsHidden,
            isCountsHidden: isCountsHidden,
            isSocialHidden: isSocialHidden,
            isFriendRequestsDisallowed: isFriendRequestsDisallowed,
            isIncognito: isIncognito,
            isBlocked: isBlocked,
            isMeBlocked: isMeBlocked,
            isVkBound: isVkBound,
            isGoogleBound: isGoogleBound,
            isTelegramBound: isTelegramBound,
            isYandexBound: isYandexBound,
            themeEnabled: themeEnabled,
            themeBackgroundUrl: themeBackgroundUrl,
            themeBackgroundMode: themeBackgroundMode,
            themeGradientStartColor: themeGradientStartColor,
            themeGradientEndColor: themeGradientEndColor,
            themeGradientAngle: themeGradientAngle,
            themeBackgroundAlpha: themeBackgroundAlpha,
            themeIconResName: themeIconResName,
            themeIconUrl: themeIconUrl,
            themeIconColor: themeIconColor,
            themeIconAlpha: themeIconAlpha,
            themeIconDensity: themeIconDensity,
            themeIconSize: themeIconSize,
            themeAnimationEnabled: themeAnimationEnabled,
            themeAnimationSpeed: themeAnimationSpeed,
            vkPage: vkPage,
            tgPage: tgPage,
            instPage: instPage,
            ttPage: ttPage,
            discordPage: discordPage
        )
    }

    public var theme: ProfileTheme { ProfileTheme(profile: self) }

    /// Copy with a different showcase theme (after a choice in «Оформление витрины»).
    public func updatingTheme(_ theme: ProfileTheme) -> Profile {
        var copy = self
        copy.themeEnabled = theme.enabled
        copy.themeBackgroundUrl = theme.backgroundUrl
        copy.themeBackgroundMode = theme.backgroundMode
        copy.themeGradientStartColor = theme.gradientStartColor
        copy.themeGradientEndColor = theme.gradientEndColor
        copy.themeGradientAngle = theme.gradientAngle
        copy.themeBackgroundAlpha = theme.backgroundAlpha
        copy.themeIconResName = theme.iconResName
        copy.themeIconUrl = theme.iconUrl
        copy.themeIconColor = theme.iconColor
        copy.themeIconAlpha = theme.iconAlpha
        copy.themeIconDensity = theme.iconDensity
        copy.themeIconSize = theme.iconSize
        copy.themeAnimationEnabled = theme.animationEnabled
        copy.themeAnimationSpeed = theme.animationSpeed
        return copy
    }

    /// Copy with a different badge next to the nickname (after «Установить» / «Снять»).
    public func updatingBadge(_ newBadge: ProfileBadge?) -> Profile {
        return Profile(
            id: id,
            login: login,
            avatar: avatar,
            avatarAnimation: avatarAnimation,
            cover: cover,
            coverAnimation: coverAnimation,
            status: status,
            isOnline: isOnline,
            isVerified: isVerified,
            isSponsor: isSponsor,
            isBanned: isBanned,
            isPermBanned: isPermBanned,
            banReason: banReason,
            banExpires: banExpires,
            privilegeLevel: privilegeLevel,
            watchingCount: watchingCount,
            planCount: planCount,
            completedCount: completedCount,
            holdOnCount: holdOnCount,
            droppedCount: droppedCount,
            favoriteCount: favoriteCount,
            commentCount: commentCount,
            collectionCount: collectionCount,
            videoCount: videoCount,
            friendCount: friendCount,
            watchedEpisodeCount: watchedEpisodeCount,
            watchedTime: watchedTime,
            ratingScore: ratingScore,
            registerDate: registerDate,
            lastActivityTime: lastActivityTime,
            history: history,
            votes: votes,
            badge: newBadge,
            badgeCount: badgeCount,
            badgesPreview: badgesPreview,
            roles: roles,
            friendsPreview: friendsPreview,
            collectionsPreview: collectionsPreview,
            commentsPreview: commentsPreview,
            releaseVideosPreview: releaseVideosPreview,
            watchDynamics: watchDynamics,
            preferredGenres: preferredGenres,
            preferredAudiences: preferredAudiences,
            preferredThemes: preferredThemes,
            pinnedSectionId: pinnedSectionId,
            friendStatus: friendStatus,
            isPrivate: isPrivate,
            isStatsHidden: isStatsHidden,
            isCountsHidden: isCountsHidden,
            isSocialHidden: isSocialHidden,
            isFriendRequestsDisallowed: isFriendRequestsDisallowed,
            isIncognito: isIncognito,
            isBlocked: isBlocked,
            isMeBlocked: isMeBlocked,
            isVkBound: isVkBound,
            isGoogleBound: isGoogleBound,
            isTelegramBound: isTelegramBound,
            isYandexBound: isYandexBound,
            themeEnabled: themeEnabled,
            themeBackgroundUrl: themeBackgroundUrl,
            themeBackgroundMode: themeBackgroundMode,
            themeGradientStartColor: themeGradientStartColor,
            themeGradientEndColor: themeGradientEndColor,
            themeGradientAngle: themeGradientAngle,
            themeBackgroundAlpha: themeBackgroundAlpha,
            themeIconResName: themeIconResName,
            themeIconUrl: themeIconUrl,
            themeIconColor: themeIconColor,
            themeIconAlpha: themeIconAlpha,
            themeIconDensity: themeIconDensity,
            themeIconSize: themeIconSize,
            themeAnimationEnabled: themeAnimationEnabled,
            themeAnimationSpeed: themeAnimationSpeed,
            vkPage: vkPage,
            tgPage: tgPage,
            instPage: instPage,
            ttPage: ttPage,
            discordPage: discordPage
        )
    }

    public init(
        id: Int,
        login: String = "",
        avatar: String = "",
        avatarAnimation: String = "",
        cover: String = "",
        coverAnimation: String = "",
        status: String = "",
        isOnline: Bool = false,
        isVerified: Bool = false,
        isSponsor: Bool = false,
        isBanned: Bool = false,
        isPermBanned: Bool = false,
        banReason: String? = nil,
        banExpires: Int = 0,
        privilegeLevel: Int = 0,
        watchingCount: Int = 0,
        planCount: Int = 0,
        completedCount: Int = 0,
        holdOnCount: Int = 0,
        droppedCount: Int = 0,
        favoriteCount: Int = 0,
        commentCount: Int = 0,
        collectionCount: Int = 0,
        videoCount: Int = 0,
        friendCount: Int = 0,
        watchedEpisodeCount: Int = 0,
        watchedTime: Int = 0,
        ratingScore: Int = 0,
        registerDate: Int = 0,
        lastActivityTime: Int = 0,
        history: [Release] = [],
        votes: [Release] = [],
        badge: ProfileBadge? = nil,
        badgeCount: Int = 0,
        badgesPreview: [ProfileBadge] = [],
        roles: [ProfileRole] = [],
        friendsPreview: [CommentAuthor] = [],
        collectionsPreview: [AnimeCollection] = [],
        commentsPreview: [ReleaseComment] = [],
        releaseVideosPreview: [ReleaseVideoItem] = [],
        watchDynamics: [ProfileWatchDynamics] = [],
        preferredGenres: [ProfilePreferredType] = [],
        preferredAudiences: [ProfilePreferredType] = [],
        preferredThemes: [ProfilePreferredType] = [],
        pinnedSectionId: Int = 0,
        friendStatus: Int? = nil,
        isPrivate: Bool = false,
        isStatsHidden: Bool = false,
        isCountsHidden: Bool = false,
        isSocialHidden: Bool = false,
        isFriendRequestsDisallowed: Bool = false,
        isIncognito: Bool = false,
        isBlocked: Bool = false,
        isMeBlocked: Bool = false,
        isVkBound: Bool = false,
        isGoogleBound: Bool = false,
        isTelegramBound: Bool = false,
        isYandexBound: Bool = false,
        themeEnabled: Bool = false,
        themeBackgroundUrl: String? = nil,
        themeBackgroundMode: String? = nil,
        themeGradientStartColor: String? = nil,
        themeGradientEndColor: String? = nil,
        themeGradientAngle: String? = nil,
        themeBackgroundAlpha: Double? = nil,
        themeIconResName: String? = nil,
        themeIconUrl: String? = nil,
        themeIconColor: String? = nil,
        themeIconAlpha: Double? = nil,
        themeIconDensity: String? = nil,
        themeIconSize: String? = nil,
        themeAnimationEnabled: Bool = false,
        themeAnimationSpeed: String? = nil,
        vkPage: String = "",
        tgPage: String = "",
        instPage: String = "",
        ttPage: String = "",
        discordPage: String = ""
    ) {
        self.id = id
        self.login = login
        self.avatar = avatar
        self.avatarAnimation = avatarAnimation
        self.cover = cover
        self.coverAnimation = coverAnimation
        self.status = status
        self.isOnline = isOnline
        self.isVerified = isVerified
        self.isSponsor = isSponsor
        self.isBanned = isBanned
        self.isPermBanned = isPermBanned
        self.banReason = banReason
        self.banExpires = banExpires
        self.privilegeLevel = privilegeLevel
        self.watchingCount = watchingCount
        self.planCount = planCount
        self.completedCount = completedCount
        self.holdOnCount = holdOnCount
        self.droppedCount = droppedCount
        self.favoriteCount = favoriteCount
        self.commentCount = commentCount
        self.collectionCount = collectionCount
        self.videoCount = videoCount
        self.friendCount = friendCount
        self.watchedEpisodeCount = watchedEpisodeCount
        self.watchedTime = watchedTime
        self.ratingScore = ratingScore
        self.registerDate = registerDate
        self.lastActivityTime = lastActivityTime
        self.history = history
        self.votes = votes
        self.badge = badge
        self.badgeCount = badgeCount
        self.badgesPreview = badgesPreview
        self.roles = roles
        self.friendsPreview = friendsPreview
        self.collectionsPreview = collectionsPreview
        self.commentsPreview = commentsPreview
        self.releaseVideosPreview = releaseVideosPreview
        self.watchDynamics = watchDynamics
        self.preferredGenres = preferredGenres
        self.preferredAudiences = preferredAudiences
        self.preferredThemes = preferredThemes
        self.pinnedSectionId = pinnedSectionId
        self.friendStatus = friendStatus
        self.isPrivate = isPrivate
        self.isStatsHidden = isStatsHidden
        self.isCountsHidden = isCountsHidden
        self.isSocialHidden = isSocialHidden
        self.isFriendRequestsDisallowed = isFriendRequestsDisallowed
        self.isIncognito = isIncognito
        self.isBlocked = isBlocked
        self.isMeBlocked = isMeBlocked
        self.isVkBound = isVkBound
        self.isGoogleBound = isGoogleBound
        self.isTelegramBound = isTelegramBound
        self.isYandexBound = isYandexBound
        self.themeEnabled = themeEnabled
        self.themeBackgroundUrl = themeBackgroundUrl
        self.themeBackgroundMode = themeBackgroundMode
        self.themeGradientStartColor = themeGradientStartColor
        self.themeGradientEndColor = themeGradientEndColor
        self.themeGradientAngle = themeGradientAngle
        self.themeBackgroundAlpha = themeBackgroundAlpha
        self.themeIconResName = themeIconResName
        self.themeIconUrl = themeIconUrl
        self.themeIconColor = themeIconColor
        self.themeIconAlpha = themeIconAlpha
        self.themeIconDensity = themeIconDensity
        self.themeIconSize = themeIconSize
        self.themeAnimationEnabled = themeAnimationEnabled
        self.themeAnimationSpeed = themeAnimationSpeed
        self.vkPage = vkPage
        self.tgPage = tgPage
        self.instPage = instPage
        self.ttPage = ttPage
        self.discordPage = discordPage
    }

    enum CodingKeys: String, CodingKey {
        case id, login, avatar, cover, status, history, votes, badge, roles
        case avatarAnimation = "avatar_animation"
        case coverAnimation = "cover_animation"
        case isOnline = "is_online"
        case isVerified = "is_verified"
        case isSponsor = "is_sponsor"
        case isBanned = "is_banned"
        case isPermBanned = "is_perm_banned"
        case banReason = "ban_reason"
        case banExpires = "ban_expires"
        case privilegeLevel = "privilege_level"
        case watchingCount = "watching_count"
        case planCount = "plan_count"
        case completedCount = "completed_count"
        case holdOnCount = "hold_on_count"
        case droppedCount = "dropped_count"
        case favoriteCount = "favorite_count"
        case commentCount = "comment_count"
        case collectionCount = "collection_count"
        case videoCount = "video_count"
        case friendCount = "friend_count"
        case watchedEpisodeCount = "watched_episode_count"
        case watchedTime = "watched_time"
        case ratingScore = "rating_score"
        case registerDate = "register_date"
        case lastActivityTime = "last_activity_time"
        case badgeCount = "badge_count"
        case badgesPreview = "badges_preview"
        case friendsPreview = "friends_preview"
        case collectionsPreview = "collections_preview"
        case commentsPreview = "comments_preview"
        case releaseVideosPreview = "release_videos_preview"
        case watchDynamics = "watch_dynamics"
        case preferredGenres = "preferred_genres"
        case preferredAudiences = "preferred_audiences"
        case preferredThemes = "preferred_themes"
        case pinnedSectionId = "pinned_section_id"
        case friendStatus = "friend_status"
        case isPrivate = "is_private"
        case isStatsHidden = "is_stats_hidden"
        case isCountsHidden = "is_counts_hidden"
        case isSocialHidden = "is_social_hidden"
        case isFriendRequestsDisallowed = "is_friend_requests_disallowed"
        case isIncognito = "is_incognito"
        case isBlocked = "is_blocked"
        case isMeBlocked = "is_me_blocked"
        case isVkBound = "is_vk_bound"
        case isGoogleBound = "is_google_bound"
        case isTelegramBound = "is_telegram_bound"
        case isYandexBound = "is_yandex_bound"
        case themeEnabled = "theme_enabled"
        case themeBackgroundUrl = "theme_background_url"
        case themeBackgroundMode = "theme_background_mode"
        case themeGradientStartColor = "theme_gradient_start_color"
        case themeGradientEndColor = "theme_gradient_end_color"
        case themeGradientAngle = "theme_gradient_angle"
        case themeBackgroundAlpha = "theme_background_alpha"
        case themeIconResName = "theme_icon_res_name"
        case themeIconUrl = "theme_icon_url"
        case themeIconColor = "theme_icon_color"
        case themeIconAlpha = "theme_icon_alpha"
        case themeIconDensity = "theme_icon_density"
        case themeIconSize = "theme_icon_size"
        case themeAnimationEnabled = "theme_animation_enabled"
        case themeAnimationSpeed = "theme_animation_speed"
        case vkPage = "vk_page"
        case tgPage = "tg_page"
        case instPage = "inst_page"
        case ttPage = "tt_page"
        case discordPage = "discord_page"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = c.decodeLossyInt(forKey: .id)
        self.login = c.decodeLossyString(forKey: .login)
        self.avatar = c.decodeLossyString(forKey: .avatar)
        self.avatarAnimation = c.decodeLossyString(forKey: .avatarAnimation)
        self.cover = c.decodeLossyString(forKey: .cover)
        self.coverAnimation = c.decodeLossyString(forKey: .coverAnimation)
        self.status = c.decodeLossyString(forKey: .status)
        self.isOnline = c.decodeLossyBool(forKey: .isOnline)
        self.isVerified = c.decodeLossyBool(forKey: .isVerified)
        self.isSponsor = c.decodeLossyBool(forKey: .isSponsor)
        self.isBanned = c.decodeLossyBool(forKey: .isBanned)
        self.isPermBanned = c.decodeLossyBool(forKey: .isPermBanned)
        self.banReason = try? c.decodeIfPresent(String.self, forKey: .banReason)
        self.banExpires = c.decodeLossyInt(forKey: .banExpires)
        self.privilegeLevel = c.decodeLossyInt(forKey: .privilegeLevel)
        self.watchingCount = c.decodeLossyInt(forKey: .watchingCount)
        self.planCount = c.decodeLossyInt(forKey: .planCount)
        self.completedCount = c.decodeLossyInt(forKey: .completedCount)
        self.holdOnCount = c.decodeLossyInt(forKey: .holdOnCount)
        self.droppedCount = c.decodeLossyInt(forKey: .droppedCount)
        self.favoriteCount = c.decodeLossyInt(forKey: .favoriteCount)
        self.commentCount = c.decodeLossyInt(forKey: .commentCount)
        self.collectionCount = c.decodeLossyInt(forKey: .collectionCount)
        self.videoCount = c.decodeLossyInt(forKey: .videoCount)
        self.friendCount = c.decodeLossyInt(forKey: .friendCount)
        self.watchedEpisodeCount = c.decodeLossyInt(forKey: .watchedEpisodeCount)
        self.watchedTime = c.decodeLossyInt(forKey: .watchedTime)
        self.ratingScore = c.decodeLossyInt(forKey: .ratingScore)
        self.registerDate = c.decodeLossyInt(forKey: .registerDate)
        self.lastActivityTime = c.decodeLossyInt(forKey: .lastActivityTime)
        self.history = (try? c.decode([Release].self, forKey: .history)) ?? []
        self.votes = (try? c.decode([Release].self, forKey: .votes)) ?? []
        self.badge = try? c.decodeIfPresent(ProfileBadge.self, forKey: .badge)
        self.badgeCount = c.decodeLossyInt(forKey: .badgeCount)
        self.badgesPreview = (try? c.decode([ProfileBadge].self, forKey: .badgesPreview)) ?? []
        self.roles = (try? c.decode([ProfileRole].self, forKey: .roles)) ?? []
        self.friendsPreview = (try? c.decode([CommentAuthor].self, forKey: .friendsPreview)) ?? []
        self.collectionsPreview = (try? c.decode([AnimeCollection].self, forKey: .collectionsPreview)) ?? []
        self.commentsPreview = (try? c.decode([ReleaseComment].self, forKey: .commentsPreview)) ?? []
        self.releaseVideosPreview = (try? c.decode([ReleaseVideoItem].self, forKey: .releaseVideosPreview)) ?? []
        self.watchDynamics = (try? c.decode([ProfileWatchDynamics].self, forKey: .watchDynamics)) ?? []
        self.preferredGenres = (try? c.decode([ProfilePreferredType].self, forKey: .preferredGenres)) ?? []
        self.preferredAudiences = (try? c.decode([ProfilePreferredType].self, forKey: .preferredAudiences)) ?? []
        self.preferredThemes = (try? c.decode([ProfilePreferredType].self, forKey: .preferredThemes)) ?? []
        self.pinnedSectionId = c.decodeLossyInt(forKey: .pinnedSectionId)
        self.friendStatus = c.decodeLossyOptionalInt(forKey: .friendStatus)
        self.isPrivate = c.decodeLossyBool(forKey: .isPrivate)
        self.isStatsHidden = c.decodeLossyBool(forKey: .isStatsHidden)
        self.isCountsHidden = c.decodeLossyBool(forKey: .isCountsHidden)
        self.isSocialHidden = c.decodeLossyBool(forKey: .isSocialHidden)
        self.isFriendRequestsDisallowed = c.decodeLossyBool(forKey: .isFriendRequestsDisallowed)
        self.isIncognito = c.decodeLossyBool(forKey: .isIncognito)
        self.isBlocked = c.decodeLossyBool(forKey: .isBlocked)
        self.isMeBlocked = c.decodeLossyBool(forKey: .isMeBlocked)
        self.isVkBound = c.decodeLossyBool(forKey: .isVkBound)
        self.isGoogleBound = c.decodeLossyBool(forKey: .isGoogleBound)
        self.isTelegramBound = c.decodeLossyBool(forKey: .isTelegramBound)
        self.isYandexBound = c.decodeLossyBool(forKey: .isYandexBound)
        self.themeEnabled = c.decodeLossyBool(forKey: .themeEnabled)
        self.themeBackgroundUrl = try? c.decodeIfPresent(String.self, forKey: .themeBackgroundUrl)
        self.themeBackgroundMode = try? c.decodeIfPresent(String.self, forKey: .themeBackgroundMode)
        self.themeGradientStartColor = try? c.decodeIfPresent(String.self, forKey: .themeGradientStartColor)
        self.themeGradientEndColor = try? c.decodeIfPresent(String.self, forKey: .themeGradientEndColor)
        self.themeGradientAngle = try? c.decodeIfPresent(String.self, forKey: .themeGradientAngle)
        self.themeBackgroundAlpha = try? c.decodeIfPresent(Double.self, forKey: .themeBackgroundAlpha)
        self.themeIconResName = try? c.decodeIfPresent(String.self, forKey: .themeIconResName)
        self.themeIconUrl = try? c.decodeIfPresent(String.self, forKey: .themeIconUrl)
        self.themeIconColor = try? c.decodeIfPresent(String.self, forKey: .themeIconColor)
        self.themeIconAlpha = try? c.decodeIfPresent(Double.self, forKey: .themeIconAlpha)
        self.themeIconDensity = try? c.decodeIfPresent(String.self, forKey: .themeIconDensity)
        self.themeIconSize = try? c.decodeIfPresent(String.self, forKey: .themeIconSize)
        self.themeAnimationEnabled = c.decodeLossyBool(forKey: .themeAnimationEnabled)
        self.themeAnimationSpeed = try? c.decodeIfPresent(String.self, forKey: .themeAnimationSpeed)
        self.vkPage = c.decodeLossyString(forKey: .vkPage)
        self.tgPage = c.decodeLossyString(forKey: .tgPage)
        self.instPage = c.decodeLossyString(forKey: .instPage)
        self.ttPage = c.decodeLossyString(forKey: .ttPage)
        self.discordPage = c.decodeLossyString(forKey: .discordPage)
    }

    // `==` stays synthesized: SwiftUI skips a redraw when the new value equals the old one,
    // so a comparison of selected fields would hide changes of the others.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

public struct SignInResponse: Decodable, Sendable {
    public let code: Int
    public let profile: Profile
    public let profileToken: ProfileToken
}

public struct SignUpResponse: Decodable, Sendable {
    public let code: Int
    public let hash: String
    public let codeTimestampExpires: Int

    enum CodingKeys: String, CodingKey {
        case code, hash, codeTimestampExpires
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.code = c.decodeLossyInt(forKey: .code)
        self.hash = c.decodeLossyString(forKey: .hash)
        self.codeTimestampExpires = c.decodeLossyInt(forKey: .codeTimestampExpires)
    }
}

public struct VerifyResponse: Decodable, Sendable {
    public let code: Int
    public let profile: Profile
    public let profileToken: ProfileToken
}

public struct RestoreResponse: Decodable, Sendable {
    public let code: Int
    public let hash: String
    public let codeTimestampExpires: Int

    enum CodingKeys: String, CodingKey {
        case code, hash, codeTimestampExpires
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.code = c.decodeLossyInt(forKey: .code)
        self.hash = c.decodeLossyString(forKey: .hash)
        self.codeTimestampExpires = c.decodeLossyInt(forKey: .codeTimestampExpires)
    }
}

public struct ProfileResponse: Decodable, Sendable {
    public let code: Int
    public let isMyProfile: Bool
    public let profile: Profile

    enum CodingKeys: String, CodingKey {
        case code, profile
        case isMyProfile = "is_my_profile"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.code = c.decodeLossyInt(forKey: .code)
        self.isMyProfile = c.decodeLossyBool(forKey: .isMyProfile)
        self.profile = try c.decode(Profile.self, forKey: .profile)
    }
}

public struct ProfileInfoResponse: Decodable, Sendable {
    public let code: Int
    public let channelId: Int?
    public let privilegeLevel: Int
    public let ratingScore: Int
    public let isSponsor: Bool
    public let isBanned: Bool
    public let isPermBanned: Bool

    enum CodingKeys: String, CodingKey {
        case code
        case channelId = "channel_id"
        case privilegeLevel = "privilege_level"
        case ratingScore = "rating_score"
        case isSponsor = "is_sponsor"
        case isBanned = "is_banned"
        case isPermBanned = "is_perm_banned"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.code = c.decodeLossyInt(forKey: .code)
        self.channelId = c.decodeLossyOptionalInt(forKey: .channelId)
        self.privilegeLevel = c.decodeLossyInt(forKey: .privilegeLevel)
        self.ratingScore = c.decodeLossyInt(forKey: .ratingScore)
        self.isSponsor = c.decodeLossyBool(forKey: .isSponsor)
        self.isBanned = c.decodeLossyBool(forKey: .isBanned)
        self.isPermBanned = c.decodeLossyBool(forKey: .isPermBanned)
    }
}

public struct ProfileLoginInfoResponse: Decodable, Sendable {
    public let code: Int
    public let login: String
    public let avatar: String
    public let isChangeAvailable: Bool
    public let lastChangeAt: Int
    public let nextChangeAvailableAt: Int

    // The server sends `is_change_available` and `next_change_available_at`; the misspelled
    // `…avaliable…` keys are also accepted in case an API mirror sends them.
    enum CodingKeys: String, CodingKey {
        case code, login, avatar
        case isChangeAvailable = "is_change_available"
        case isChangeAvailableTypo = "is_change_avaliable"
        case lastChangeAt = "last_change_at"
        case nextChangeAvailableAt = "next_change_available_at"
        case nextChangeAvailableAtTypo = "next_change_avaliable_at"
    }

    public init(
        code: Int = 0,
        login: String = "",
        avatar: String = "",
        isChangeAvailable: Bool = true,
        lastChangeAt: Int = 0,
        nextChangeAvailableAt: Int = 0
    ) {
        self.code = code
        self.login = login
        self.avatar = avatar
        self.isChangeAvailable = isChangeAvailable
        self.lastChangeAt = lastChangeAt
        self.nextChangeAvailableAt = nextChangeAvailableAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.code = c.decodeLossyInt(forKey: .code)
        self.login = c.decodeLossyString(forKey: .login)
        self.avatar = c.decodeLossyString(forKey: .avatar)
        // Unknown means «allowed»: the server still refuses a change that is not.
        if c.contains(.isChangeAvailable) {
            self.isChangeAvailable = c.decodeLossyBool(forKey: .isChangeAvailable, default: true)
        } else {
            self.isChangeAvailable = c.decodeLossyBool(forKey: .isChangeAvailableTypo, default: true)
        }
        self.lastChangeAt = c.decodeLossyInt(forKey: .lastChangeAt)
        self.nextChangeAvailableAt = c.contains(.nextChangeAvailableAt)
            ? c.decodeLossyInt(forKey: .nextChangeAvailableAt)
            : c.decodeLossyInt(forKey: .nextChangeAvailableAtTypo)
    }
}

public struct ChangeLoginResponse: Decodable, Sendable {
    public let code: Int
    public let suggestedLogins: [String]

    enum CodingKeys: String, CodingKey {
        case code
        case suggestedLogins = "suggested_logins"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.code = c.decodeLossyInt(forKey: .code)
        self.suggestedLogins = (try? c.decode([String].self, forKey: .suggestedLogins)) ?? []
    }
}

public struct ChangeEmailResponse: Decodable, Sendable {
    public let code: Int
    public let hash: String
    public let timestampExpires: Int

    enum CodingKeys: String, CodingKey {
        case code, hash
        case timestampExpires = "timestamp_expires"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.code = c.decodeLossyInt(forKey: .code)
        self.hash = c.decodeLossyString(forKey: .hash)
        self.timestampExpires = c.decodeLossyInt(forKey: .timestampExpires)
    }
}

public struct ChangePasswordResponse: Decodable, Sendable {
    public let code: Int
    public let token: String

    enum CodingKeys: String, CodingKey {
        case code, token
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.code = c.decodeLossyInt(forKey: .code)
        self.token = c.decodeLossyString(forKey: .token)
    }
}

// MARK: - Account health and enforcements

public struct ProfileHealthStatusResponse: Decodable, Sendable {
    public let code: Int
    public let banCount: Int
    public let banFor3MonthCount: Int
    public let lastBanTimestamp: Int
    public let lastBanExpires: Int
    public let blogSuspensionExpires: Int
    public let blogMuteExpires: Int

    public init(
        code: Int = 0,
        banCount: Int = 0,
        banFor3MonthCount: Int = 0,
        lastBanTimestamp: Int = 0,
        lastBanExpires: Int = 0,
        blogSuspensionExpires: Int = 0,
        blogMuteExpires: Int = 0
    ) {
        self.code = code
        self.banCount = banCount
        self.banFor3MonthCount = banFor3MonthCount
        self.lastBanTimestamp = lastBanTimestamp
        self.lastBanExpires = lastBanExpires
        self.blogSuspensionExpires = blogSuspensionExpires
        self.blogMuteExpires = blogMuteExpires
    }

    enum CodingKeys: String, CodingKey {
        case code
        case banCount = "ban_count"
        case banFor3MonthCount = "ban_for_3_month_count"
        case lastBanTimestamp = "last_ban_timestamp"
        case lastBanExpires = "last_ban_expires"
        case blogSuspensionExpires = "blog_suspension_expires"
        case blogMuteExpires = "blog_mute_expires"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.code = c.decodeLossyInt(forKey: .code)
        self.banCount = c.decodeLossyInt(forKey: .banCount)
        self.banFor3MonthCount = c.decodeLossyInt(forKey: .banFor3MonthCount)
        self.lastBanTimestamp = c.decodeLossyInt(forKey: .lastBanTimestamp)
        self.lastBanExpires = c.decodeLossyInt(forKey: .lastBanExpires)
        self.blogSuspensionExpires = c.decodeLossyInt(forKey: .blogSuspensionExpires)
        self.blogMuteExpires = c.decodeLossyInt(forKey: .blogMuteExpires)
    }

    public func isBanned(now: Int = Int(Date().timeIntervalSince1970)) -> Bool {
        lastBanExpires > now
    }

    public func isBlogSuspended(now: Int = Int(Date().timeIntervalSince1970)) -> Bool {
        blogSuspensionExpires > now
    }

    public func isBlogMuted(now: Int = Int(Date().timeIntervalSince1970)) -> Bool {
        blogMuteExpires > now
    }

    public func hasAnyActiveRestriction(now: Int = Int(Date().timeIntervalSince1970)) -> Bool {
        isBanned(now: now) || isBlogSuspended(now: now) || isBlogMuted(now: now)
    }
}

public struct ProfileEnforcement: Codable, Hashable, Identifiable, Sendable {
    public let id: Int
    public let type: String
    public let reason: String?
    public let creationTimestamp: Int
    public let appealType: String
    public let appealStatus: String
    public let appealSubmitTimestamp: Int?
    public let appealExpiresTimestamp: Int?
    public let appealProcessMessage: String?
    public let appealProcessTimestamp: Int?
    public let revocationTimestamp: Int?
    public let isRevoked: Bool

    public var typeTitle: String {
        switch type {
        case "profile_ban": return "Блокировка аккаунта"
        case "channel_suspension": return "Ограничение публикаций"
        case "channel_mute": return "Скрытие блога из ленты"
        case "collection_edit": return "Модерация коллекции"
        case "article_edit": return "Модерация записи"
        case "release_comment_edit": return "Модерация комментария к релизу"
        case "collection_comment_edit": return "Модерация комментария к коллекции"
        case "article_comment_edit": return "Модерация комментария к записи"
        default: return "Действие модерации"
        }
    }

    public var appealStatusLabel: String? {
        switch appealStatus {
        case "SUBMITTED": return "Апелляция на рассмотрении"
        case "ACCEPTED": return "Апелляция принята"
        case "REJECTED": return "Апелляция отклонена"
        default: return nil
        }
    }

    public var canAppeal: Bool {
        guard !isRevoked, appealType == "MESSAGE", appealStatus == "NOT_SUBMITTED" else {
            return false
        }
        if let exp = appealExpiresTimestamp, exp > 0 {
            return exp > Int(Date().timeIntervalSince1970)
        }
        return true
    }

    enum CodingKeys: String, CodingKey {
        case id, type, reason
        case creationTimestamp = "creation_timestamp"
        case appealType = "appeal_type"
        case appealStatus = "appeal_status"
        case appealSubmitTimestamp = "appeal_submit_timestamp"
        case appealExpiresTimestamp = "appeal_expires_timestamp"
        case appealProcessMessage = "appeal_process_message"
        case appealProcessTimestamp = "appeal_process_timestamp"
        case revocationTimestamp = "revocation_timestamp"
        case isRevoked = "is_revoked"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = c.decodeLossyInt(forKey: .id)
        self.type = c.decodeLossyString(forKey: .type)
        let rawReason = c.decodeLossyString(forKey: .reason)
        self.reason = rawReason.isEmpty ? nil : rawReason
        self.creationTimestamp = c.decodeLossyInt(forKey: .creationTimestamp)
        self.appealType = c.decodeLossyString(forKey: .appealType)
        self.appealStatus = c.decodeLossyString(forKey: .appealStatus)
        self.appealSubmitTimestamp = c.decodeLossyOptionalInt(forKey: .appealSubmitTimestamp)
        self.appealExpiresTimestamp = c.decodeLossyOptionalInt(forKey: .appealExpiresTimestamp)
        let rawMsg = c.decodeLossyString(forKey: .appealProcessMessage)
        self.appealProcessMessage = rawMsg.isEmpty ? nil : rawMsg
        self.appealProcessTimestamp = c.decodeLossyOptionalInt(forKey: .appealProcessTimestamp)
        self.revocationTimestamp = c.decodeLossyOptionalInt(forKey: .revocationTimestamp)
        self.isRevoked = c.decodeLossyBool(forKey: .isRevoked)
    }
}

public struct ProfileEnforcementPage: Decodable, Sendable {
    public let items: [ProfileEnforcement]
    public let hasMore: Bool

    enum CodingKeys: String, CodingKey {
        case content
        case totalPageCount = "total_page_count"
        case currentPage = "current_page"
    }

    public init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(),
           let array = try? single.decode([ProfileEnforcement].self) {
            self.items = array
            self.hasMore = array.count >= 20
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let content = (try? c.decode([ProfileEnforcement].self, forKey: .content)) ?? []
        let totalPages = c.decodeLossyInt(forKey: .totalPageCount)
        let currentPage = c.decodeLossyInt(forKey: .currentPage)
        self.items = content
        if totalPages > 1 {
            self.hasMore = currentPage + 1 < totalPages
        } else {
            self.hasMore = content.count >= 20
        }
    }
}
