import Foundation

public struct AnimeCollection: Codable, Hashable, Identifiable, Sendable {
    public let id: Int
    public let title: String
    public let description: String
    public let image: String
    public let creationDate: Int
    public let lastUpdateDate: Int
    public let commentCount: Int
    public let favoritesCount: Int
    public let releaseCount: Int
    public let isPrivate: Bool
    public let isFavorite: Bool
    public let creator: CommentAuthor?
    public let releases: [Release]

    public init(
        id: Int = 0,
        title: String = "",
        description: String = "",
        image: String = "",
        creationDate: Int = 0,
        lastUpdateDate: Int = 0,
        commentCount: Int = 0,
        favoritesCount: Int = 0,
        releaseCount: Int = 0,
        isPrivate: Bool = false,
        isFavorite: Bool = false,
        creator: CommentAuthor? = nil,
        releases: [Release] = []
    ) {
        self.id = id
        self.title = title
        self.description = description
        self.image = image
        self.creationDate = creationDate
        self.lastUpdateDate = lastUpdateDate
        self.commentCount = commentCount
        self.favoritesCount = favoritesCount
        self.releaseCount = releaseCount
        self.isPrivate = isPrivate
        self.isFavorite = isFavorite
        self.creator = creator
        self.releases = releases
    }

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case description
        case image
        case creationDate = "creation_date"
        case lastUpdateDate = "last_update_date"
        case commentCount = "comment_count"
        case favoritesCount = "favorites_count"
        case releaseCount = "release_count"
        case isPrivate = "is_private"
        case isFavorite = "is_favorite"
        case creator
        case releases
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = c.decodeLossyInt(forKey: .id)
        self.title = c.decodeLossyString(forKey: .title)
        self.description = c.decodeLossyString(forKey: .description)
        self.image = c.decodeLossyString(forKey: .image)
        self.creationDate = c.decodeLossyInt(forKey: .creationDate)
        self.lastUpdateDate = c.decodeLossyInt(forKey: .lastUpdateDate)
        self.commentCount = c.decodeLossyInt(forKey: .commentCount)
        self.favoritesCount = c.decodeLossyInt(forKey: .favoritesCount)
        self.isPrivate = c.decodeLossyBool(forKey: .isPrivate)
        self.isFavorite = c.decodeLossyBool(forKey: .isFavorite)
        self.creator = try? c.decodeIfPresent(CommentAuthor.self, forKey: .creator)
        self.releases = (try? c.decode([Release].self, forKey: .releases)) ?? []
        let decodedCount = c.decodeLossyInt(forKey: .releaseCount)
        self.releaseCount = decodedCount > 0 ? decodedCount : self.releases.count
    }
}

public struct CollectionResponse: Codable, Sendable {
    public let code: Int
    public let collection: AnimeCollection?
    public let watchingCount: Int
    public let planCount: Int
    public let completedCount: Int
    public let holdOnCount: Int
    public let droppedCount: Int
    public let favoriteCount: Int

    public init(
        code: Int = 0,
        collection: AnimeCollection? = nil,
        watchingCount: Int = 0,
        planCount: Int = 0,
        completedCount: Int = 0,
        holdOnCount: Int = 0,
        droppedCount: Int = 0,
        favoriteCount: Int = 0
    ) {
        self.code = code
        self.collection = collection
        self.watchingCount = watchingCount
        self.planCount = planCount
        self.completedCount = completedCount
        self.holdOnCount = holdOnCount
        self.droppedCount = droppedCount
        self.favoriteCount = favoriteCount
    }

    enum CodingKeys: String, CodingKey {
        case code
        case collection
        case watchingCount = "watching_count"
        case planCount = "plan_count"
        case completedCount = "completed_count"
        case holdOnCount = "hold_on_count"
        case droppedCount = "dropped_count"
        case favoriteCount = "favorite_count"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.code = c.decodeLossyInt(forKey: .code)
        self.collection = try? c.decodeIfPresent(AnimeCollection.self, forKey: .collection)
        self.watchingCount = c.decodeLossyInt(forKey: .watchingCount)
        self.planCount = c.decodeLossyInt(forKey: .planCount)
        self.completedCount = c.decodeLossyInt(forKey: .completedCount)
        self.holdOnCount = c.decodeLossyInt(forKey: .holdOnCount)
        self.droppedCount = c.decodeLossyInt(forKey: .droppedCount)
        self.favoriteCount = c.decodeLossyInt(forKey: .favoriteCount)
    }
}

public struct CollectionHubResponse: Codable, Sendable {
    public let code: Int
    public let my: [AnimeCollection]
    public let myCount: Int
    public let recommended: [AnimeCollection]
    public let weekly: [AnimeCollection]

    public init(
        code: Int = 0,
        my: [AnimeCollection] = [],
        myCount: Int = 0,
        recommended: [AnimeCollection] = [],
        weekly: [AnimeCollection] = []
    ) {
        self.code = code
        self.my = my
        self.myCount = myCount
        self.recommended = recommended
        self.weekly = weekly
    }

    enum CodingKeys: String, CodingKey {
        case code
        case my
        case myCount = "my_count"
        case recommended
        case weekly
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.code = c.decodeLossyInt(forKey: .code)
        self.my = (try? c.decode([AnimeCollection].self, forKey: .my)) ?? []
        self.myCount = c.decodeLossyInt(forKey: .myCount, default: self.my.count)
        self.recommended = (try? c.decode([AnimeCollection].self, forKey: .recommended)) ?? []
        self.weekly = (try? c.decode([AnimeCollection].self, forKey: .weekly)) ?? []
    }
}
