import Foundation

public struct Voiceover: Codable, Identifiable, Hashable, Sendable {
    public let id: Int
    public let name: String
    public let icon: String
    public let workers: String
    public let isSub: Bool
    public let pinned: Bool
    public let episodesCount: Int
    public let quality: Int
    public let viewCount: Int

    public init(
        id: Int,
        name: String = "",
        icon: String = "",
        workers: String = "",
        isSub: Bool = false,
        pinned: Bool = false,
        episodesCount: Int = 0,
        quality: Int = 0,
        viewCount: Int = 0
    ) {
        self.id = id
        self.name = name
        self.icon = icon
        self.workers = workers
        self.isSub = isSub
        self.pinned = pinned
        self.episodesCount = episodesCount
        self.quality = quality
        self.viewCount = viewCount
    }

    enum CodingKeys: String, CodingKey {
        case id, name, icon, workers, pinned, quality
        case isSub = "is_sub"
        case episodesCount = "episodes_count"
        case viewCount = "view_count"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = c.decodeLossyInt(forKey: .id)
        self.name = c.decodeLossyString(forKey: .name)
        self.icon = c.decodeLossyString(forKey: .icon)
        self.workers = c.decodeLossyString(forKey: .workers)
        self.isSub = c.decodeLossyBool(forKey: .isSub)
        self.pinned = c.decodeLossyBool(forKey: .pinned)
        self.episodesCount = c.decodeLossyInt(forKey: .episodesCount)
        self.quality = c.decodeLossyInt(forKey: .quality)
        self.viewCount = c.decodeLossyInt(forKey: .viewCount)
    }
}

public struct EpisodeSource: Codable, Identifiable, Hashable, Sendable {
    public let id: Int
    public let name: String
    public let episodesCount: Int
    public let quality: Int
    public let type: Voiceover?
    public let isDownloadDisabled: Bool

    public init(
        id: Int,
        name: String = "",
        episodesCount: Int = 0,
        quality: Int = 0,
        type: Voiceover? = nil,
        isDownloadDisabled: Bool = false
    ) {
        self.id = id
        self.name = name
        self.episodesCount = episodesCount
        self.quality = quality
        self.type = type
        self.isDownloadDisabled = isDownloadDisabled
    }

    enum CodingKeys: String, CodingKey {
        case id, name, quality, type
        case episodesCount = "episodes_count"
        case isDownloadDisabled = "is_download_disabled"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = c.decodeLossyInt(forKey: .id)
        self.name = c.decodeLossyString(forKey: .name)
        self.episodesCount = c.decodeLossyInt(forKey: .episodesCount)
        self.quality = c.decodeLossyInt(forKey: .quality)
        self.type = try? c.decodeIfPresent(Voiceover.self, forKey: .type)
        self.isDownloadDisabled = c.decodeLossyBool(forKey: .isDownloadDisabled)
    }
}

/// Skippable part of an episode as the server sends it, in seconds.
public struct EpisodeSegment: Codable, Hashable, Sendable {
    public let start: Int
    public let end: Int
    public let title: String?
    public let isSkippable: Bool
    /// `nil` when the server sent nothing or something unknown.
    public let autoSkip: AutoSkipRule?

    public init(
        start: Int,
        end: Int,
        title: String? = nil,
        isSkippable: Bool = true,
        autoSkip: AutoSkipRule? = nil
    ) {
        self.start = start
        self.end = end
        self.title = title
        self.isSkippable = isSkippable
        self.autoSkip = autoSkip
    }

    enum CodingKeys: String, CodingKey {
        case start, end, title
        case isSkippable = "is_skippable"
        case autoSkip = "auto_skip"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        start = c.decodeLossyInt(forKey: .start)
        end = c.decodeLossyInt(forKey: .end)
        title = try? c.decodeIfPresent(String.self, forKey: .title)
        isSkippable = (try? c.decode(Bool.self, forKey: .isSkippable)) ?? true
        autoSkip = try? c.decode(AutoSkipRule.self, forKey: .autoSkip)
    }
}

public struct Episode: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let position: Int
    public let name: String
    public let url: String
    public let iframe: Bool
    public let isFiller: Bool
    public var isWatched: Bool
    public let addedDate: Int
    public let playbackPosition: Int
    public let releaseId: Int
    public let sourceId: Int
    public let quality: Int
    /// Keyed by kind: `opening`, `ending`, `skip`.
    public let segments: [String: EpisodeSegment]

    public init(
        id: String? = nil,
        position: Int,
        name: String = "",
        url: String = "",
        iframe: Bool = false,
        isFiller: Bool = false,
        isWatched: Bool = false,
        addedDate: Int = 0,
        playbackPosition: Int = 0,
        releaseId: Int = 0,
        sourceId: Int = 0,
        quality: Int = 0,
        segments: [String: EpisodeSegment] = [:]
    ) {
        self.position = position
        self.name = name
        self.url = url
        self.iframe = iframe
        self.isFiller = isFiller
        self.isWatched = isWatched
        self.addedDate = addedDate
        self.playbackPosition = playbackPosition
        self.releaseId = releaseId
        self.sourceId = sourceId
        self.quality = quality
        self.segments = segments
        self.id = id ?? "\(releaseId)-\(sourceId)-\(position)"
    }

    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Серия \(position)" : trimmed
    }

    /// Marks sent by the server, `nil` when the episode has none.
    public var skipMarks: SkipMarks? {
        let marks = SkipMarks(segments: segments.filter(\.value.isSkippable).map { key, segment in
            let title = segment.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return SkipSegment(
                kind: SkipSegmentKind(key: key),
                range: SkipRange(start: TimeInterval(segment.start), end: TimeInterval(segment.end)),
                title: title.isEmpty ? nil : title,
                autoSkip: segment.autoSkip
            )
        })
        return marks.isEmpty ? nil : marks
    }

    enum CodingKeys: String, CodingKey {
        case id, position, name, url, iframe, quality, segments
        case isFiller = "is_filler"
        case isWatched = "is_watched"
        case addedDate = "added_date"
        case playbackPosition = "playback_position"
        case releaseId = "release_id"
        case sourceId = "source_id"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let pos = c.decodeLossyInt(forKey: .position)
        let relId = c.decodeLossyInt(forKey: .releaseId)
        let srcId = c.decodeLossyInt(forKey: .sourceId)
        self.position = pos
        self.name = c.decodeLossyString(forKey: .name)
        self.url = c.decodeLossyString(forKey: .url)
        self.iframe = c.decodeLossyBool(forKey: .iframe)
        self.isFiller = c.decodeLossyBool(forKey: .isFiller)
        self.isWatched = c.decodeLossyBool(forKey: .isWatched)
        self.addedDate = c.decodeLossyInt(forKey: .addedDate)
        self.playbackPosition = c.decodeLossyInt(forKey: .playbackPosition)
        self.releaseId = relId
        self.sourceId = srcId
        self.quality = c.decodeLossyInt(forKey: .quality)
        self.segments = (try? c.decode([String: EpisodeSegment].self, forKey: .segments)) ?? [:]

        if let intId = try? c.decode(Int.self, forKey: .id) {
            self.id = String(intId)
        } else if let strId = try? c.decode(String.self, forKey: .id), !strId.isEmpty {
            self.id = strId
        } else {
            self.id = "\(relId)-\(srcId)-\(pos)"
        }
    }
}

public struct VoiceoversResponse: Decodable, Sendable {
    public let code: Int
    public let types: [Voiceover]

    enum CodingKeys: String, CodingKey { case code, types }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.code = c.decodeLossyInt(forKey: .code)
        self.types = (try? c.decode([Voiceover].self, forKey: .types)) ?? []
    }
}

/// `GET /type/all`: every voiceover the service knows.
public struct VoiceoverCatalog: Decodable, Sendable {
    public let voiceovers: [Voiceover]
    public let popularIds: [Int]

    enum CodingKeys: String, CodingKey {
        case voiceovers = "types"
        case popularIds = "popular_type_ids"
    }

    public init(voiceovers: [Voiceover], popularIds: [Int] = []) {
        self.voiceovers = voiceovers
        self.popularIds = popularIds
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.voiceovers = try c.decode([Voiceover].self, forKey: .voiceovers)
        self.popularIds = (try? c.decode([Int].self, forKey: .popularIds)) ?? []
    }

    /// Popular voiceovers in the server's order and the rest by name, both without `excluded`.
    public func groups(excluding excluded: Set<Int>) -> (popular: [Voiceover], other: [Voiceover]) {
        let popular = popularIds
            .filter { !excluded.contains($0) }
            .compactMap { id in voiceovers.first { $0.id == id } }
        let shown = excluded.union(popular.map(\.id))
        let other = voiceovers
            .filter { !shown.contains($0.id) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return (popular, other)
    }

    public func matching(_ query: String) -> [Voiceover] {
        voiceovers
            .filter { $0.name.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

public struct SourcesResponse: Decodable, Sendable {
    public let code: Int
    public let sources: [EpisodeSource]

    enum CodingKeys: String, CodingKey { case code, sources }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.code = c.decodeLossyInt(forKey: .code)
        self.sources = (try? c.decode([EpisodeSource].self, forKey: .sources)) ?? []
    }
}

public struct EpisodesResponse: Decodable, Sendable {
    public let code: Int
    public let episodes: [Episode]

    enum CodingKeys: String, CodingKey { case code, episodes }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.code = c.decodeLossyInt(forKey: .code)
        self.episodes = (try? c.decode([Episode].self, forKey: .episodes)) ?? []
    }
}

public struct EpisodeTargetResponse: Decodable, Sendable {
    public let code: Int
    public let episode: Episode?

    enum CodingKeys: String, CodingKey { case code, episode }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.code = c.decodeLossyInt(forKey: .code)
        self.episode = try? c.decodeIfPresent(Episode.self, forKey: .episode)
    }
}
