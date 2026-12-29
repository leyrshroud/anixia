import Foundation

public struct ReleaseStatusInfo: Codable, Hashable, Sendable {
    public let id: Int
    public let name: String

    public init(id: Int, name: String) {
        self.id = id
        self.name = name
    }

    public var kind: ReleaseStatusKind {
        ReleaseStatusKind(rawValue: id) ?? .unknown
    }

    public init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(), let rawId = try? single.decode(Int.self) {
            self.id = rawId
            self.name = (ReleaseStatusKind(rawValue: rawId) ?? .unknown).title
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedId = container.decodeLossyInt(forKey: .id)
        self.id = decodedId
        let decodedName = container.decodeLossyString(forKey: .name)
        self.name = decodedName.isEmpty ? (ReleaseStatusKind(rawValue: decodedId) ?? .unknown).title : decodedName
    }

    enum CodingKeys: String, CodingKey {
        case id, name
    }
}

public struct ReleaseCategoryInfo: Codable, Hashable, Sendable {
    public let id: Int
    public let name: String

    public init(id: Int, name: String) {
        self.id = id
        self.name = name
    }

    public var kind: ReleaseCategoryKind {
        ReleaseCategoryKind(rawValue: id) ?? .unknown
    }

    public init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(), let rawId = try? single.decode(Int.self) {
            self.id = rawId
            self.name = (ReleaseCategoryKind(rawValue: rawId) ?? .unknown).title
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedId = container.decodeLossyInt(forKey: .id)
        self.id = decodedId
        let decodedName = container.decodeLossyString(forKey: .name)
        self.name = decodedName.isEmpty ? (ReleaseCategoryKind(rawValue: decodedId) ?? .unknown).title : decodedName
    }

    enum CodingKeys: String, CodingKey {
        case id, name
    }
}

public struct EpisodeUpdate: Codable, Hashable, Sendable {
    public let lastEpisodeUpdateDate: Int
    public let lastEpisodeUpdateName: String
    public let lastEpisodeSourceUpdateId: Int
    public let lastEpisodeSourceUpdateName: String
    public let lastEpisodeTypeUpdateId: Int
    public let lastEpisodeTypeUpdateName: String

    enum CodingKeys: String, CodingKey {
        case lastEpisodeUpdateDate = "last_episode_update_date"
        case lastEpisodeUpdateName = "last_episode_update_name"
        case lastEpisodeSourceUpdateId = "last_episode_source_update_id"
        case lastEpisodeSourceUpdateName = "last_episode_source_update_name"
        case lastEpisodeTypeUpdateId = "last_episode_type_update_id"
        case lastEpisodeTypeUpdateName = "lastEpisodeTypeUpdateName"
        case lastEpisodeTypeUpdateNameSnake = "last_episode_type_update_name"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.lastEpisodeUpdateDate = container.decodeLossyInt(forKey: .lastEpisodeUpdateDate)
        self.lastEpisodeUpdateName = container.decodeLossyString(forKey: .lastEpisodeUpdateName)
        self.lastEpisodeSourceUpdateId = container.decodeLossyInt(forKey: .lastEpisodeSourceUpdateId)
        self.lastEpisodeSourceUpdateName = container.decodeLossyString(forKey: .lastEpisodeSourceUpdateName)
        self.lastEpisodeTypeUpdateId = container.decodeLossyInt(forKey: .lastEpisodeTypeUpdateId)
        let camel = container.decodeLossyString(forKey: .lastEpisodeTypeUpdateName)
        self.lastEpisodeTypeUpdateName = camel.isEmpty
            ? container.decodeLossyString(forKey: .lastEpisodeTypeUpdateNameSnake)
            : camel
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(lastEpisodeUpdateDate, forKey: .lastEpisodeUpdateDate)
        try container.encode(lastEpisodeUpdateName, forKey: .lastEpisodeUpdateName)
        try container.encode(lastEpisodeSourceUpdateId, forKey: .lastEpisodeSourceUpdateId)
        try container.encode(lastEpisodeSourceUpdateName, forKey: .lastEpisodeSourceUpdateName)
        try container.encode(lastEpisodeTypeUpdateId, forKey: .lastEpisodeTypeUpdateId)
        try container.encode(lastEpisodeTypeUpdateName, forKey: .lastEpisodeTypeUpdateName)
    }
}

public struct RelatedFranchise: Codable, Hashable, Identifiable, Sendable {
    public let id: Int
    public let name: String
    public let nameRu: String
    public let description: String
    public let image: String
    public let images: [String]
    public let releaseCount: Int

    public init(
        id: Int,
        name: String = "",
        nameRu: String = "",
        description: String = "",
        image: String = "",
        images: [String] = [],
        releaseCount: Int = 0
    ) {
        self.id = id
        self.name = name
        self.nameRu = nameRu
        self.description = description
        self.image = image
        self.images = images
        self.releaseCount = releaseCount
    }

    public var displayName: String {
        nameRu.isEmpty ? name : nameRu
    }

    enum CodingKeys: String, CodingKey {
        case id, name, description, image, images
        case nameRu = "name_ru"
        case releaseCount = "release_count"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = container.decodeLossyInt(forKey: .id)
        self.name = container.decodeLossyString(forKey: .name)
        self.nameRu = container.decodeLossyString(forKey: .nameRu)
        self.description = container.decodeLossyString(forKey: .description)
        self.image = container.decodeLossyString(forKey: .image)
        self.images = (try? container.decode([String].self, forKey: .images)) ?? []
        self.releaseCount = container.decodeLossyInt(forKey: .releaseCount)
    }
}

public struct ReleaseVideoBanner: Codable, Hashable, Identifiable, Sendable {
    public var id: String { "\(actionId)-\(name)-\(value)" }
    public let name: String
    public let image: String
    public let value: String
    public let actionId: Int
    public let isNew: Bool

    public init(
        name: String = "",
        image: String = "",
        value: String = "",
        actionId: Int = 0,
        isNew: Bool = false
    ) {
        self.name = name
        self.image = image
        self.value = value
        self.actionId = actionId
        self.isNew = isNew
    }

    enum CodingKeys: String, CodingKey {
        case name, image, value
        case actionId = "action_id"
        case isNew = "is_new"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.name = c.decodeLossyString(forKey: .name)
        self.image = c.decodeLossyString(forKey: .image)
        self.value = c.decodeLossyString(forKey: .value)
        self.actionId = c.decodeLossyInt(forKey: .actionId)
        self.isNew = c.decodeLossyBool(forKey: .isNew)
    }
}

public struct ReleaseVideoItem: Codable, Hashable, Identifiable, Sendable {
    public let id: Int
    public let title: String
    public let image: String
    public let url: String
    public let playerUrl: String
    public let categoryName: String
    public let hostingName: String
    public let timestamp: Int
    public let authorLogin: String
    public let releaseId: Int
    public let releaseTitle: String
    public let isFavorite: Bool

    public init(
        id: Int = 0,
        title: String = "",
        image: String = "",
        url: String = "",
        playerUrl: String = "",
        categoryName: String = "",
        hostingName: String = "",
        timestamp: Int = 0,
        authorLogin: String = "",
        releaseId: Int = 0,
        releaseTitle: String = "",
        isFavorite: Bool = false
    ) {
        self.id = id
        self.title = title
        self.image = image
        self.url = url
        self.playerUrl = playerUrl
        self.categoryName = categoryName
        self.hostingName = hostingName
        self.timestamp = timestamp
        self.authorLogin = authorLogin
        self.releaseId = releaseId
        self.releaseTitle = releaseTitle
        self.isFavorite = isFavorite
    }

    public func updatingFavorite(_ favorite: Bool) -> ReleaseVideoItem {
        ReleaseVideoItem(
            id: id,
            title: title,
            image: image,
            url: url,
            playerUrl: playerUrl,
            categoryName: categoryName,
            hostingName: hostingName,
            timestamp: timestamp,
            authorLogin: authorLogin,
            releaseId: releaseId,
            releaseTitle: releaseTitle,
            isFavorite: favorite
        )
    }

    private struct NamedObject: Decodable {
        let name: String?
    }

    private struct AuthorObject: Decodable {
        let login: String?
    }

    private struct ReleaseObject: Decodable {
        let id: Int?
        let titleRu: String?
        let titleOriginal: String?

        enum CodingKeys: String, CodingKey {
            case id
            case titleRu = "title_ru"
            case titleOriginal = "title_original"
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, title, image, url, category, hosting, timestamp, profile, release
        case playerUrl = "player_url"
        case isFavorite = "is_favorite"
        case categoryName = "category_name"
        case hostingName = "hosting_name"
        case authorLogin = "author_login"
        case releaseId = "release_id"
        case releaseTitle = "release_title"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = c.decodeLossyInt(forKey: .id)
        self.title = c.decodeLossyString(forKey: .title)
        self.image = c.decodeLossyString(forKey: .image)
        self.url = c.decodeLossyString(forKey: .url)
        self.playerUrl = c.decodeLossyString(forKey: .playerUrl)

        let decodedCat = (try? c.decodeIfPresent(NamedObject.self, forKey: .category))?.name ?? ""
        self.categoryName = decodedCat.isEmpty ? c.decodeLossyString(forKey: .categoryName) : decodedCat

        let decodedHost = (try? c.decodeIfPresent(NamedObject.self, forKey: .hosting))?.name ?? ""
        self.hostingName = decodedHost.isEmpty ? c.decodeLossyString(forKey: .hostingName) : decodedHost

        self.timestamp = c.decodeLossyInt(forKey: .timestamp)

        let decodedAuthor = (try? c.decodeIfPresent(AuthorObject.self, forKey: .profile))?.login ?? ""
        self.authorLogin = decodedAuthor.isEmpty ? c.decodeLossyString(forKey: .authorLogin) : decodedAuthor

        if let relObj = try? c.decodeIfPresent(ReleaseObject.self, forKey: .release) {
            self.releaseId = relObj.id ?? c.decodeLossyInt(forKey: .releaseId)
            let objTitle = (relObj.titleRu?.isEmpty == false ? relObj.titleRu : relObj.titleOriginal) ?? ""
            self.releaseTitle = objTitle.isEmpty ? c.decodeLossyString(forKey: .releaseTitle) : objTitle
        } else if let relInt = try? c.decodeIfPresent(Int.self, forKey: .release) {
            self.releaseId = relInt
            self.releaseTitle = c.decodeLossyString(forKey: .releaseTitle)
        } else {
            self.releaseId = c.decodeLossyInt(forKey: .releaseId)
            self.releaseTitle = c.decodeLossyString(forKey: .releaseTitle)
        }

        self.isFavorite = c.decodeLossyBool(forKey: .isFavorite)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(image, forKey: .image)
        try c.encode(url, forKey: .url)
        try c.encode(playerUrl, forKey: .playerUrl)
        try c.encode(categoryName, forKey: .categoryName)
        try c.encode(hostingName, forKey: .hostingName)
        try c.encode(timestamp, forKey: .timestamp)
        try c.encode(authorLogin, forKey: .authorLogin)
        try c.encode(releaseId, forKey: .releaseId)
        try c.encode(releaseTitle, forKey: .releaseTitle)
        try c.encode(isFavorite, forKey: .isFavorite)
    }
}

public struct ReleaseVideoBlock: Codable, Hashable, Identifiable, Sendable {
    public let id: Int
    public let categoryName: String
    public let videos: [ReleaseVideoItem]

    public init(id: Int = 0, categoryName: String = "", videos: [ReleaseVideoItem] = []) {
        self.id = id
        self.categoryName = categoryName
        self.videos = videos
    }

    private struct CategoryObj: Decodable {
        let id: Int
        let name: String
        enum CodingKeys: String, CodingKey { case id, name }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.id = c.decodeLossyInt(forKey: .id)
            self.name = c.decodeLossyString(forKey: .name)
        }
    }

    enum CodingKeys: String, CodingKey {
        case category, videos
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let cat = try? c.decodeIfPresent(CategoryObj.self, forKey: .category)
        self.id = cat?.id ?? 0
        self.categoryName = cat?.name ?? ""
        self.videos = (try? c.decode([ReleaseVideoItem].self, forKey: .videos)) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(videos, forKey: .videos)
    }
}

public struct ReleaseVideosResponse: Codable, Sendable {
    public let code: Int
    public let blocks: [ReleaseVideoBlock]
    public let lastVideos: [ReleaseVideoItem]

    public init(code: Int = 0, blocks: [ReleaseVideoBlock] = [], lastVideos: [ReleaseVideoItem] = []) {
        self.code = code
        self.blocks = blocks
        self.lastVideos = lastVideos
    }

    enum CodingKeys: String, CodingKey {
        case code, blocks
        case lastVideos = "last_videos"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.code = c.decodeLossyInt(forKey: .code)
        self.blocks = (try? c.decode([ReleaseVideoBlock].self, forKey: .blocks)) ?? []
        self.lastVideos = (try? c.decode([ReleaseVideoItem].self, forKey: .lastVideos)) ?? []
    }
}

public struct Release: Codable, Identifiable, Hashable, Sendable {
    public let id: Int
    public let titleRu: String
    public let titleOriginal: String
    public let titleAlt: String
    public let description: String
    public let image: String
    public let genres: String
    public let country: String
    public let studio: String
    public let author: String
    public let director: String
    public let source: String
    public let year: String
    public let releaseDate: String
    public let season: Int
    public let broadcast: Int
    public let duration: Int
    public let ageRating: Int
    public let grade: Double
    public let voteCount: Int
    public let vote1Count: Int
    public let vote2Count: Int
    public let vote3Count: Int
    public let vote4Count: Int
    public let vote5Count: Int
    public let yourVote: Int
    public let myVote: Int
    public let episodesReleased: Int
    public let episodesTotal: Int?
    public let isFavorite: Bool
    public let isViewed: Bool
    public let isViewBlocked: Bool
    public let isPlayDisabled: Bool
    /// Licensed in this region: only the official platforms may be offered.
    public let isOfficialOnly: Bool
    /// Removed from the catalogue: the page cannot be opened any more.
    public let isDeleted: Bool
    public var profileListStatus: Int
    public let status: ReleaseStatusInfo?
    public let statusId: Int
    public let category: ReleaseCategoryInfo?
    public let watchingCount: Int
    public let planCount: Int
    public let completedCount: Int
    public let holdOnCount: Int
    public let droppedCount: Int
    public let favoriteCount: Int
    public let commentCount: Int
    public let commentPerDayCount: Int
    public let collectionCount: Int
    public let screenshotImages: [String]
    public let related: RelatedFranchise?
    public let relatedCount: Int
    public let relatedReleases: [Release]
    public let recommendedReleases: [Release]
    public let lastViewEpisode: Episode?
    public let lastViewTimestamp: Int
    public let episodeLastUpdate: EpisodeUpdate?
    public let note: String?
    public let noteBackgroundColorDark: String
    public let noteTextColorDark: String
    public let restrictionNote: String?
    public let videoBanners: [ReleaseVideoBanner]
    public let comments: [ReleaseComment]

    public init(
        id: Int,
        titleRu: String = "",
        titleOriginal: String = "",
        titleAlt: String = "",
        description: String = "",
        image: String = "",
        genres: String = "",
        country: String = "",
        studio: String = "",
        author: String = "",
        director: String = "",
        source: String = "",
        year: String = "",
        releaseDate: String = "",
        season: Int = 0,
        broadcast: Int = 0,
        duration: Int = 0,
        ageRating: Int = 0,
        grade: Double = 0,
        voteCount: Int = 0,
        vote1Count: Int = 0,
        vote2Count: Int = 0,
        vote3Count: Int = 0,
        vote4Count: Int = 0,
        vote5Count: Int = 0,
        yourVote: Int = 0,
        myVote: Int = 0,
        episodesReleased: Int = 0,
        episodesTotal: Int? = nil,
        isFavorite: Bool = false,
        isViewed: Bool = false,
        isViewBlocked: Bool = false,
        isPlayDisabled: Bool = false,
        isOfficialOnly: Bool = false,
        isDeleted: Bool = false,
        profileListStatus: Int = 0,
        status: ReleaseStatusInfo? = nil,
        statusId: Int = 0,
        category: ReleaseCategoryInfo? = nil,
        watchingCount: Int = 0,
        planCount: Int = 0,
        completedCount: Int = 0,
        holdOnCount: Int = 0,
        droppedCount: Int = 0,
        favoriteCount: Int = 0,
        commentCount: Int = 0,
        commentPerDayCount: Int = 0,
        collectionCount: Int = 0,
        screenshotImages: [String] = [],
        related: RelatedFranchise? = nil,
        relatedCount: Int = 0,
        relatedReleases: [Release] = [],
        recommendedReleases: [Release] = [],
        lastViewEpisode: Episode? = nil,
        lastViewTimestamp: Int = 0,
        episodeLastUpdate: EpisodeUpdate? = nil,
        note: String? = nil,
        noteBackgroundColorDark: String = "",
        noteTextColorDark: String = "",
        restrictionNote: String? = nil,
        videoBanners: [ReleaseVideoBanner] = [],
        comments: [ReleaseComment] = []
    ) {
        self.id = id
        self.titleRu = titleRu
        self.titleOriginal = titleOriginal
        self.titleAlt = titleAlt
        self.description = description
        self.image = image
        self.genres = genres
        self.country = country
        self.studio = studio
        self.author = author
        self.director = director
        self.source = source
        self.year = year
        self.releaseDate = releaseDate
        self.season = season
        self.broadcast = broadcast
        self.duration = duration
        self.ageRating = ageRating
        self.grade = grade
        self.voteCount = voteCount
        self.vote1Count = vote1Count
        self.vote2Count = vote2Count
        self.vote3Count = vote3Count
        self.vote4Count = vote4Count
        self.vote5Count = vote5Count
        self.yourVote = yourVote
        self.myVote = myVote
        self.episodesReleased = episodesReleased
        self.episodesTotal = episodesTotal
        self.isFavorite = isFavorite
        self.isViewed = isViewed
        self.isViewBlocked = isViewBlocked
        self.isPlayDisabled = isPlayDisabled
        self.isOfficialOnly = isOfficialOnly
        self.isDeleted = isDeleted
        self.profileListStatus = profileListStatus
        self.status = status
        self.statusId = statusId
        self.category = category
        self.watchingCount = watchingCount
        self.planCount = planCount
        self.completedCount = completedCount
        self.holdOnCount = holdOnCount
        self.droppedCount = droppedCount
        self.favoriteCount = favoriteCount
        self.commentCount = commentCount
        self.commentPerDayCount = commentPerDayCount
        self.collectionCount = collectionCount
        self.screenshotImages = screenshotImages
        self.related = related
        self.relatedCount = relatedCount
        self.relatedReleases = relatedReleases
        self.recommendedReleases = recommendedReleases
        self.lastViewEpisode = lastViewEpisode
        self.lastViewTimestamp = lastViewTimestamp
        self.episodeLastUpdate = episodeLastUpdate
        self.note = note
        self.noteBackgroundColorDark = noteBackgroundColorDark
        self.noteTextColorDark = noteTextColorDark
        self.restrictionNote = restrictionNote
        self.videoBanners = videoBanners
        self.comments = comments
    }

    enum CodingKeys: String, CodingKey {
        case id
        case titleRu = "title_ru"
        case titleOriginal = "title_original"
        case titleAlt = "title_alt"
        case description, image, genres, country, studio, author, director, source, year
        case releaseDate = "release_date"
        case season, broadcast, duration
        case ageRating = "age_rating"
        case grade
        case voteCount = "vote_count"
        case vote1Count = "vote_1_count"
        case vote2Count = "vote_2_count"
        case vote3Count = "vote_3_count"
        case vote4Count = "vote_4_count"
        case vote5Count = "vote_5_count"
        case yourVote = "your_vote"
        case myVote = "my_vote"
        case episodesReleased = "episodes_released"
        case episodesTotal = "episodes_total"
        case isFavorite = "is_favorite"
        case isViewed = "is_viewed"
        case isViewBlocked = "is_view_blocked"
        case isPlayDisabled = "is_play_disabled"
        case isOfficialOnly = "is_tpp_disabled"
        case isDeleted = "is_deleted"
        case profileListStatus = "profile_list_status"
        case status
        case statusId = "status_id"
        case category
        case watchingCount = "watching_count"
        case planCount = "plan_count"
        case completedCount = "completed_count"
        case holdOnCount = "hold_on_count"
        case droppedCount = "dropped_count"
        case favoriteCount = "favorite_count"
        case favoritesCount = "favorites_count"
        case commentCount = "comment_count"
        case commentPerDayCount = "comment_per_day_count"
        case collectionCount = "collection_count"
        case screenshotImages = "screenshot_images"
        case screenshots
        case related
        case relatedCount = "related_count"
        case relatedReleases = "related_releases"
        case recommendedReleases = "recommended_releases"
        case lastViewEpisode = "last_view_episode"
        case lastViewTimestamp = "last_view_timestamp"
        case episodeLastUpdate = "episode_last_update"
        case note
        case noteBackgroundColorDark = "note_background_color_dark"
        case noteTextColorDark = "note_text_color_dark"
        case restrictionNote = "restriction_note"
        case videoBanners = "video_banners"
        case comments
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = c.decodeLossyInt(forKey: .id)
        self.titleRu = c.decodeLossyString(forKey: .titleRu)
        self.titleOriginal = c.decodeLossyString(forKey: .titleOriginal)
        self.titleAlt = c.decodeLossyString(forKey: .titleAlt)
        self.description = c.decodeLossyString(forKey: .description)
        self.image = c.decodeLossyString(forKey: .image)
        self.genres = c.decodeLossyString(forKey: .genres)
        self.country = c.decodeLossyString(forKey: .country)
        self.studio = c.decodeLossyString(forKey: .studio)
        self.author = c.decodeLossyString(forKey: .author)
        self.director = c.decodeLossyString(forKey: .director)
        self.source = c.decodeLossyString(forKey: .source)
        self.year = c.decodeLossyString(forKey: .year)
        self.releaseDate = c.decodeLossyString(forKey: .releaseDate)
        self.season = c.decodeLossyInt(forKey: .season)
        self.broadcast = c.decodeLossyInt(forKey: .broadcast)
        self.duration = c.decodeLossyInt(forKey: .duration)
        self.ageRating = c.decodeLossyInt(forKey: .ageRating)
        self.grade = c.decodeLossyDouble(forKey: .grade)
        self.voteCount = c.decodeLossyInt(forKey: .voteCount)
        self.vote1Count = c.decodeLossyInt(forKey: .vote1Count)
        self.vote2Count = c.decodeLossyInt(forKey: .vote2Count)
        self.vote3Count = c.decodeLossyInt(forKey: .vote3Count)
        self.vote4Count = c.decodeLossyInt(forKey: .vote4Count)
        self.vote5Count = c.decodeLossyInt(forKey: .vote5Count)
        self.yourVote = c.decodeLossyInt(forKey: .yourVote)
        self.myVote = c.decodeLossyInt(forKey: .myVote)
        self.episodesReleased = c.decodeLossyInt(forKey: .episodesReleased)
        self.episodesTotal = c.decodeLossyOptionalInt(forKey: .episodesTotal)
        self.isFavorite = c.decodeLossyBool(forKey: .isFavorite)
        self.isViewed = c.decodeLossyBool(forKey: .isViewed)
        self.isViewBlocked = c.decodeLossyBool(forKey: .isViewBlocked)
        self.isPlayDisabled = c.decodeLossyBool(forKey: .isPlayDisabled)
        self.isOfficialOnly = c.decodeLossyBool(forKey: .isOfficialOnly)
        self.isDeleted = c.decodeLossyBool(forKey: .isDeleted)
        self.profileListStatus = c.decodeLossyInt(forKey: .profileListStatus)
        self.status = try? c.decodeIfPresent(ReleaseStatusInfo.self, forKey: .status)
        self.statusId = c.decodeLossyInt(forKey: .statusId, default: self.status?.id ?? 0)
        self.category = try? c.decodeIfPresent(ReleaseCategoryInfo.self, forKey: .category)
        self.watchingCount = c.decodeLossyInt(forKey: .watchingCount)
        self.planCount = c.decodeLossyInt(forKey: .planCount)
        self.completedCount = c.decodeLossyInt(forKey: .completedCount)
        self.holdOnCount = c.decodeLossyInt(forKey: .holdOnCount)
        self.droppedCount = c.decodeLossyInt(forKey: .droppedCount)
        let favPrimary = c.decodeLossyInt(forKey: .favoriteCount)
        self.favoriteCount = favPrimary > 0 ? favPrimary : c.decodeLossyInt(forKey: .favoritesCount)
        self.commentCount = c.decodeLossyInt(forKey: .commentCount)
        self.commentPerDayCount = c.decodeLossyInt(forKey: .commentPerDayCount)
        self.collectionCount = c.decodeLossyInt(forKey: .collectionCount)
        let shots = (try? c.decode([String].self, forKey: .screenshotImages)) ?? []
        self.screenshotImages = shots.isEmpty ? ((try? c.decode([String].self, forKey: .screenshots)) ?? []) : shots
        self.related = try? c.decodeIfPresent(RelatedFranchise.self, forKey: .related)
        self.relatedCount = c.decodeLossyInt(forKey: .relatedCount)
        self.relatedReleases = (try? c.decode([Release].self, forKey: .relatedReleases)) ?? []
        self.recommendedReleases = (try? c.decode([Release].self, forKey: .recommendedReleases)) ?? []
        self.lastViewEpisode = try? c.decodeIfPresent(Episode.self, forKey: .lastViewEpisode)
        self.lastViewTimestamp = c.decodeLossyInt(forKey: .lastViewTimestamp)
        self.episodeLastUpdate = try? c.decodeIfPresent(EpisodeUpdate.self, forKey: .episodeLastUpdate)
        self.note = try? c.decodeIfPresent(String.self, forKey: .note)
        self.noteBackgroundColorDark = c.decodeLossyString(forKey: .noteBackgroundColorDark)
        self.noteTextColorDark = c.decodeLossyString(forKey: .noteTextColorDark)
        self.restrictionNote = try? c.decodeIfPresent(String.self, forKey: .restrictionNote)
        self.videoBanners = (try? c.decode([ReleaseVideoBanner].self, forKey: .videoBanners)) ?? []
        self.comments = (try? c.decode([ReleaseComment].self, forKey: .comments)) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(titleRu, forKey: .titleRu)
        try c.encode(titleOriginal, forKey: .titleOriginal)
        try c.encode(titleAlt, forKey: .titleAlt)
        try c.encode(description, forKey: .description)
        try c.encode(image, forKey: .image)
        try c.encode(genres, forKey: .genres)
        try c.encode(country, forKey: .country)
        try c.encode(studio, forKey: .studio)
        try c.encode(author, forKey: .author)
        try c.encode(director, forKey: .director)
        try c.encode(source, forKey: .source)
        try c.encode(year, forKey: .year)
        try c.encode(releaseDate, forKey: .releaseDate)
        try c.encode(season, forKey: .season)
        try c.encode(broadcast, forKey: .broadcast)
        try c.encode(duration, forKey: .duration)
        try c.encode(ageRating, forKey: .ageRating)
        try c.encode(grade, forKey: .grade)
        try c.encode(voteCount, forKey: .voteCount)
        try c.encode(vote1Count, forKey: .vote1Count)
        try c.encode(vote2Count, forKey: .vote2Count)
        try c.encode(vote3Count, forKey: .vote3Count)
        try c.encode(vote4Count, forKey: .vote4Count)
        try c.encode(vote5Count, forKey: .vote5Count)
        try c.encode(yourVote, forKey: .yourVote)
        try c.encode(myVote, forKey: .myVote)
        try c.encode(episodesReleased, forKey: .episodesReleased)
        try c.encodeIfPresent(episodesTotal, forKey: .episodesTotal)
        try c.encode(isFavorite, forKey: .isFavorite)
        try c.encode(isViewed, forKey: .isViewed)
        try c.encode(isViewBlocked, forKey: .isViewBlocked)
        try c.encode(isPlayDisabled, forKey: .isPlayDisabled)
        try c.encode(isOfficialOnly, forKey: .isOfficialOnly)
        try c.encode(isDeleted, forKey: .isDeleted)
        try c.encode(profileListStatus, forKey: .profileListStatus)
        try c.encodeIfPresent(status, forKey: .status)
        try c.encode(statusId, forKey: .statusId)
        try c.encodeIfPresent(category, forKey: .category)
        try c.encode(watchingCount, forKey: .watchingCount)
        try c.encode(planCount, forKey: .planCount)
        try c.encode(completedCount, forKey: .completedCount)
        try c.encode(holdOnCount, forKey: .holdOnCount)
        try c.encode(droppedCount, forKey: .droppedCount)
        try c.encode(favoriteCount, forKey: .favoriteCount)
        try c.encode(commentCount, forKey: .commentCount)
        try c.encode(commentPerDayCount, forKey: .commentPerDayCount)
        try c.encode(collectionCount, forKey: .collectionCount)
        try c.encode(screenshotImages, forKey: .screenshotImages)
        try c.encodeIfPresent(related, forKey: .related)
        try c.encode(relatedCount, forKey: .relatedCount)
        try c.encode(relatedReleases, forKey: .relatedReleases)
        try c.encode(recommendedReleases, forKey: .recommendedReleases)
        try c.encodeIfPresent(lastViewEpisode, forKey: .lastViewEpisode)
        try c.encode(lastViewTimestamp, forKey: .lastViewTimestamp)
        try c.encodeIfPresent(episodeLastUpdate, forKey: .episodeLastUpdate)
        try c.encodeIfPresent(note, forKey: .note)
        try c.encode(noteBackgroundColorDark, forKey: .noteBackgroundColorDark)
        try c.encode(noteTextColorDark, forKey: .noteTextColorDark)
        try c.encodeIfPresent(restrictionNote, forKey: .restrictionNote)
        try c.encode(videoBanners, forKey: .videoBanners)
        try c.encode(comments, forKey: .comments)
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    public var displayTitle: String {
        if !titleRu.isEmpty { return titleRu }
        if !titleOriginal.isEmpty { return titleOriginal }
        return titleAlt.isEmpty ? "Без названия" : titleAlt
    }

    public var genreList: [String] {
        genres
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    public var effectiveVote: Int {
        yourVote > 0 ? yourVote : myVote
    }

    public var bookmarkType: BookmarkType? {
        BookmarkType(rawValue: profileListStatus)
    }

    public var formattedGrade: String {
        grade > 0 ? String(format: "%.2f", grade) : "—"
    }

    public var shortGrade: String {
        grade > 0 ? String(format: "%.1f", grade) : "—"
    }

    public var episodesProgressText: String {
        if let total = episodesTotal, total > 0 {
            return "\(episodesReleased) / \(total) эп."
        }
        if episodesReleased > 0 {
            return "\(episodesReleased) эп."
        }
        return status?.name ?? ""
    }

    /// Poster card subtitle, e.g. "29 из 52 эп. · 4.8 ★" or "184 из 202 эп.".
    public var cardFactsText: String {
        let base: String
        if let total = episodesTotal, total > 0 {
            base = "\(episodesReleased) из \(total) эп."
        } else if episodesReleased > 0 {
            base = "\(episodesReleased) эп."
        } else if !year.isEmpty {
            base = year
        } else {
            base = status?.name ?? ""
        }
        if grade > 0 {
            if base.isEmpty {
                return "\(shortGrade) ★"
            }
            return "\(base) · \(shortGrade) ★"
        }
        return base
    }

    public var seasonDisplayName: String? {
        AnimeSeason(rawValue: season)?.title
    }

    public var ageRatingDisplay: String? {
        AgeRating(rawValue: ageRating)?.title
    }

    public var isAnnouncedRelease: Bool {
        (status?.kind ?? ReleaseStatusKind(rawValue: statusId) ?? .unknown) == .announced
    }

    public var broadcastScheduleText: String? {
        switch broadcast {
        case 1: return "каждый понедельник"
        case 2: return "каждый вторник"
        case 3: return "каждую среду"
        case 4: return "каждый четверг"
        case 5: return "каждую пятницу"
        case 6: return "каждую субботу"
        case 7: return "каждое воскресенье"
        default: return nil
        }
    }

    public var countryFlagEmoji: String? {
        let lower = country.lowercased()
        if lower.contains("япони") { return "🇯🇵" }
        if lower.contains("кита") { return "🇨🇳" }
        if lower.contains("коре") { return "🇰🇷" }
        if lower.contains("сша") || lower.contains("америк") { return "🇺🇸" }
        if lower.contains("франц") { return "🇫🇷" }
        if lower.contains("росси") { return "🇷🇺" }
        return nil
    }
}

public struct InterestingItem: Codable, Identifiable, Hashable, Sendable {
    public let id: Int
    public let title: String
    public let description: String
    public let image: String
    public let type: Int
    public let action: String
    public let isHidden: Bool

    public init(
        id: Int,
        title: String = "",
        description: String = "",
        image: String = "",
        type: Int = 0,
        action: String = "",
        isHidden: Bool = false
    ) {
        self.id = id
        self.title = title
        self.description = description
        self.image = image
        self.type = type
        self.action = action
        self.isHidden = isHidden
    }

    enum CodingKeys: String, CodingKey {
        case id, title, description, image, type, action
        case isHidden = "isHidden"
        case isHiddenSnake = "is_hidden"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = c.decodeLossyInt(forKey: .id)
        self.title = c.decodeLossyString(forKey: .title)
        self.description = c.decodeLossyString(forKey: .description)
        self.image = c.decodeLossyString(forKey: .image)
        self.type = c.decodeLossyInt(forKey: .type)
        self.action = c.decodeLossyString(forKey: .action)
        self.isHidden = c.decodeLossyBool(forKey: .isHidden) || c.decodeLossyBool(forKey: .isHiddenSnake)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(description, forKey: .description)
        try c.encode(image, forKey: .image)
        try c.encode(type, forKey: .type)
        try c.encode(action, forKey: .action)
        try c.encode(isHidden, forKey: .isHidden)
    }

    /// If `action` refers to a release ID (numeric or URL), extracts it.
    public var targetReleaseId: Int? {
        if let direct = Int(action.trimmingCharacters(in: .whitespaces)) {
            return direct
        }
        if let range = action.range(of: #"\d+"#, options: .regularExpression) {
            return Int(action[range])
        }
        return nil
    }
}

public struct ReleaseResponse: Decodable, Sendable {
    public let code: Int
    public let release: Release?

    enum CodingKeys: String, CodingKey {
        case code, release
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.code = c.decodeLossyInt(forKey: .code)
        self.release = try? c.decodeIfPresent(Release.self, forKey: .release)
    }
}

public struct DiscoverHubResponse: Decodable, Sendable {
    public let code: Int
    public let interesting: [InterestingItem]
    public let watching: [Release]
    public let recommendations: [Release]
    public let discussing: [Release]
    public let recommendationsPage: Int

    public init(
        code: Int = 0,
        interesting: [InterestingItem] = [],
        watching: [Release] = [],
        recommendations: [Release] = [],
        discussing: [Release] = [],
        recommendationsPage: Int = 0
    ) {
        self.code = code
        self.interesting = interesting
        self.watching = watching
        self.recommendations = recommendations
        self.discussing = discussing
        self.recommendationsPage = recommendationsPage
    }

    enum CodingKeys: String, CodingKey {
        case code, interesting, watching, recommendations, discussing
        case recommendationsPage = "recommendations_page"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.code = c.decodeLossyInt(forKey: .code)
        self.interesting = (try? c.decode([InterestingItem].self, forKey: .interesting)) ?? []
        self.watching = (try? c.decode([Release].self, forKey: .watching)) ?? []
        self.recommendations = (try? c.decode([Release].self, forKey: .recommendations)) ?? []
        self.discussing = (try? c.decode([Release].self, forKey: .discussing)) ?? []
        self.recommendationsPage = c.decodeLossyInt(forKey: .recommendationsPage)
    }
}

public struct ScheduleResponse: Decodable, Sendable {
    public let code: Int
    public let monday: [Release]
    public let tuesday: [Release]
    public let wednesday: [Release]
    public let thursday: [Release]
    public let friday: [Release]
    public let saturday: [Release]
    public let sunday: [Release]

    enum CodingKeys: String, CodingKey {
        case code, monday, tuesday, wednesday, thursday, friday, saturday, sunday
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.code = c.decodeLossyInt(forKey: .code)
        self.monday = (try? c.decode([Release].self, forKey: .monday)) ?? []
        self.tuesday = (try? c.decode([Release].self, forKey: .tuesday)) ?? []
        self.wednesday = (try? c.decode([Release].self, forKey: .wednesday)) ?? []
        self.thursday = (try? c.decode([Release].self, forKey: .thursday)) ?? []
        self.friday = (try? c.decode([Release].self, forKey: .friday)) ?? []
        self.saturday = (try? c.decode([Release].self, forKey: .saturday)) ?? []
        self.sunday = (try? c.decode([Release].self, forKey: .sunday)) ?? []
    }

    public func releases(for weekdayIndex: Int) -> [Release] {
        switch weekdayIndex {
        case 0: return monday
        case 1: return tuesday
        case 2: return wednesday
        case 3: return thursday
        case 4: return friday
        case 5: return saturday
        case 6: return sunday
        default: return monday
        }
    }
}

public struct ReleaseSearchResponse: Decodable, Sendable {
    public let code: Int
    public let related: RelatedFranchise?
    public let releases: [Release]
    public let totalCount: Int
    public let totalPageCount: Int
    public let currentPage: Int

    enum CodingKeys: String, CodingKey {
        case code, related, releases, content
        case totalCount = "total_count"
        case totalPageCount = "total_page_count"
        case currentPage = "current_page"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.code = c.decodeLossyInt(forKey: .code)
        self.related = try? c.decodeIfPresent(RelatedFranchise.self, forKey: .related)
        if let v2 = try? c.decode([Release].self, forKey: .releases) {
            self.releases = v2
        } else {
            self.releases = (try? c.decode([Release].self, forKey: .content)) ?? []
        }
        self.totalCount = c.decodeLossyInt(forKey: .totalCount, default: self.releases.count)
        self.totalPageCount = c.decodeLossyInt(forKey: .totalPageCount)
        self.currentPage = c.decodeLossyInt(forKey: .currentPage)
    }

    public var hasMorePages: Bool {
        if totalPageCount > 0 {
            return currentPage + 1 < totalPageCount
        }
        return releases.count >= 25
    }
}

public struct FilterRequest: Codable, Equatable, Sendable {
    public var categoryId: Int?
    public var country: String?
    public var startYear: Int?
    public var endYear: Int?
    public var episodesFrom: Int?
    public var episodesTo: Int?
    public var genresMode: FilterGenresMode
    public var isGenresExcludeModeEnabled: Bool
    public var season: Int?
    public var source: String?
    public var statusId: Int?
    public var studio: String?
    public var sort: FilterSort
    public var genres: [String]
    public var ageRatings: [Int]
    public var profileListExclusions: [Int]
    public var types: [Int]

    public init(
        categoryId: Int? = nil,
        country: String? = nil,
        startYear: Int? = nil,
        endYear: Int? = nil,
        episodesFrom: Int? = nil,
        episodesTo: Int? = nil,
        genresMode: FilterGenresMode = .all,
        isGenresExcludeModeEnabled: Bool = false,
        season: Int? = nil,
        source: String? = nil,
        statusId: Int? = nil,
        studio: String? = nil,
        sort: FilterSort = .dateUpdateDesc,
        genres: [String] = [],
        ageRatings: [Int] = [],
        profileListExclusions: [Int] = [],
        types: [Int] = []
    ) {
        self.categoryId = categoryId
        self.country = country
        self.startYear = startYear
        self.endYear = endYear
        self.episodesFrom = episodesFrom
        self.episodesTo = episodesTo
        self.genresMode = genresMode
        self.isGenresExcludeModeEnabled = isGenresExcludeModeEnabled
        self.season = season
        self.source = source
        self.statusId = statusId
        self.studio = studio
        self.sort = sort
        self.genres = genres
        self.ageRatings = ageRatings
        self.profileListExclusions = profileListExclusions
        self.types = types
    }

    enum CodingKeys: String, CodingKey {
        case categoryId = "category_id"
        case country
        case startYear = "start_year"
        case endYear = "end_year"
        case episodesFrom = "episodes_from"
        case episodesTo = "episodes_to"
        case genresMode = "genres_mode"
        case isGenresExcludeModeEnabled = "is_genres_exclude_mode_enabled"
        case season, source
        case statusId = "status_id"
        case studio, sort, genres
        case ageRatings = "age_ratings"
        case profileListExclusions = "profile_list_exclusions"
        case types
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(categoryId, forKey: .categoryId)
        try c.encodeIfPresent(country?.isEmpty == true ? nil : country, forKey: .country)
        try c.encodeIfPresent(startYear, forKey: .startYear)
        try c.encodeIfPresent(endYear, forKey: .endYear)
        try c.encodeIfPresent(episodesFrom, forKey: .episodesFrom)
        try c.encodeIfPresent(episodesTo, forKey: .episodesTo)
        try c.encode(genresMode.rawValue, forKey: .genresMode)
        try c.encode(genresMode == .exclude || isGenresExcludeModeEnabled, forKey: .isGenresExcludeModeEnabled)
        try c.encodeIfPresent(season, forKey: .season)
        try c.encodeIfPresent(source?.isEmpty == true ? nil : source, forKey: .source)
        try c.encodeIfPresent(statusId, forKey: .statusId)
        try c.encodeIfPresent(studio?.isEmpty == true ? nil : studio, forKey: .studio)
        try c.encode(sort.rawValue, forKey: .sort)
        try c.encode(genres, forKey: .genres)
        try c.encode(ageRatings, forKey: .ageRatings)
        try c.encode(profileListExclusions, forKey: .profileListExclusions)
        try c.encode(types, forKey: .types)
    }

    public var activeFilterCount: Int {
        var count = 0
        if categoryId != nil { count += 1 }
        if statusId != nil { count += 1 }
        if season != nil { count += 1 }
        if startYear != nil || endYear != nil { count += 1 }
        if episodesFrom != nil || episodesTo != nil { count += 1 }
        if !(country ?? "").isEmpty { count += 1 }
        if !(studio ?? "").isEmpty { count += 1 }
        if !genres.isEmpty { count += 1 }
        if !ageRatings.isEmpty { count += 1 }
        if !profileListExclusions.isEmpty { count += 1 }
        return count
    }

    public var isEmpty: Bool {
        activeFilterCount == 0
    }

    public mutating func reset() {
        let currentSort = sort
        self = FilterRequest(sort: currentSort)
    }

    public static let commonGenres: [String] = [
        "Экшен", "Приключения", "Комедия", "Драма", "Фэнтези",
        "Романтика", "Фантастика", "Повседневность", "Мистика", "Психологическое",
        "Триллер", "Сёнен", "Сэйнэн", "Сёдзё", "Детектив",
        "Спорт", "Школа", "Сверхъестественное", "Ужасы", "Меха",
        "Исторический", "Музыкальный", "Военное", "Игры", "Пародия",
    ]
}

public enum HomeTabPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case myTab
    case anime
    case donghua
    case latest
    case ongoing
    case announced
    case finished
    case films

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .myTab: return "Моя вкладка"
        case .anime: return "Аниме"
        case .donghua: return "Дунхуа"
        case .latest: return "Последнее"
        case .ongoing: return "Онгоинги"
        case .announced: return "Анонсы"
        case .finished: return "Завершённые"
        case .films: return "Фильмы"
        }
    }

    public var defaultFilter: FilterRequest {
        switch self {
        case .myTab:
            return FilterRequest(sort: .popularDesc)
        case .anime:
            return FilterRequest(country: "Япония", sort: .dateUpdateDesc)
        case .donghua:
            return FilterRequest(country: "Китай", sort: .dateUpdateDesc)
        case .latest:
            return FilterRequest(sort: .dateUpdateDesc)
        case .ongoing:
            return FilterRequest(statusId: ReleaseStatusKind.airing.rawValue, sort: .dateUpdateDesc)
        case .announced:
            return FilterRequest(statusId: ReleaseStatusKind.announced.rawValue, sort: .dateUpdateDesc)
        case .finished:
            return FilterRequest(statusId: ReleaseStatusKind.finished.rawValue, sort: .dateUpdateDesc)
        case .films:
            return FilterRequest(categoryId: ReleaseCategoryKind.movie.rawValue, sort: .dateUpdateDesc)
        }
    }
}

public enum CatalogPresetTab: String, CaseIterable, Identifiable, Sendable {
    case latest
    case ongoing
    case announced
    case finished
    case movies
    case all

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .latest: return "Последнее"
        case .ongoing: return "Онгоинги"
        case .announced: return "Анонсы"
        case .finished: return "Завершённые"
        case .movies: return "Фильмы"
        case .all: return "Все релизы"
        }
    }

    public var defaultFilter: FilterRequest {
        switch self {
        case .latest:
            return FilterRequest(sort: .dateUpdateDesc)
        case .ongoing:
            return FilterRequest(statusId: ReleaseStatusKind.airing.rawValue, sort: .dateUpdateDesc)
        case .announced:
            return FilterRequest(statusId: ReleaseStatusKind.announced.rawValue, sort: .dateUpdateDesc)
        case .finished:
            return FilterRequest(statusId: ReleaseStatusKind.finished.rawValue, sort: .dateUpdateDesc)
        case .movies:
            return FilterRequest(categoryId: ReleaseCategoryKind.movie.rawValue, sort: .dateUpdateDesc)
        case .all:
            return FilterRequest(sort: .popularDesc)
        }
    }
}

public enum PopularPresetTab: String, CaseIterable, Identifiable, Sendable {
    case ongoing
    case finished
    case movies
    case ova

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .ongoing: return "Онгоинги"
        case .finished: return "Завершённые"
        case .movies: return "Фильмы"
        case .ova: return "OVA"
        }
    }

    public var defaultFilter: FilterRequest {
        switch self {
        case .ongoing:
            return FilterRequest(statusId: ReleaseStatusKind.airing.rawValue, sort: .popularDesc)
        case .finished:
            return FilterRequest(statusId: ReleaseStatusKind.finished.rawValue, sort: .popularDesc)
        case .movies:
            return FilterRequest(categoryId: ReleaseCategoryKind.movie.rawValue, sort: .popularDesc)
        case .ova:
            return FilterRequest(categoryId: ReleaseCategoryKind.ova.rawValue, sort: .popularDesc)
        }
    }
}
