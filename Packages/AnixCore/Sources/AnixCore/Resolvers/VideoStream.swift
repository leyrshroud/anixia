import Foundation

public struct SkipRange: Codable, Equatable, Sendable {
    public let start: TimeInterval
    public let end: TimeInterval

    public init(start: TimeInterval, end: TimeInterval) {
        self.start = start
        self.end = end
    }

    public func contains(_ time: TimeInterval) -> Bool {
        time >= start && time < end && end > start
    }
}

public enum SkipSegmentKind: String, Codable, Equatable, Hashable, Sendable {
    case opening, ending, other

    /// Server keys look like `opening`, `ending`, `skip`; repeated ones get a suffix (`skip_2`).
    public init(key: String) {
        let base = key.lowercased().replacingOccurrences(of: #"_\d+$"#, with: "", options: .regularExpression)
        self = SkipSegmentKind(rawValue: base) ?? .other
    }
}

/// Whether a segment may be skipped without a press.
public enum AutoSkipRule: String, Codable, Hashable, Sendable {
    case never
    /// As the user has chosen in the settings.
    case setting
    case always
}

/// A part of an episode that can be skipped: opening, ending or something else.
public struct SkipSegment: Codable, Equatable, Sendable {
    public let kind: SkipSegmentKind
    public let range: SkipRange
    public let title: String?
    public let autoSkip: AutoSkipRule

    /// Without an explicit rule only openings and endings follow the settings.
    public init(kind: SkipSegmentKind, range: SkipRange, title: String? = nil, autoSkip: AutoSkipRule? = nil) {
        self.kind = kind
        self.range = range
        self.title = title
        self.autoSkip = autoSkip ?? (kind == .other ? .never : .setting)
    }

    public func isSkippedAutomatically(_ settings: PlayerSettings) -> Bool {
        switch autoSkip {
        case .never: return false
        case .always: return true
        case .setting:
            switch kind {
            case .opening: return settings.autoSkipOpening
            case .ending: return settings.autoSkipEnding
            case .other: return settings.autoSkipOpening && settings.autoSkipEnding
            }
        }
    }
}

public struct SkipMarks: Codable, Equatable, Sendable {
    /// Sorted by start time.
    public let segments: [SkipSegment]

    public init(segments: [SkipSegment]) {
        self.segments = segments
            .filter { $0.range.start >= 0 && $0.range.end > $0.range.start }
            .sorted { $0.range.start < $1.range.start }
    }

    public init(opening: SkipRange? = nil, ending: SkipRange? = nil) {
        self.init(segments: [
            opening.map { SkipSegment(kind: .opening, range: $0) },
            ending.map { SkipSegment(kind: .ending, range: $0) },
        ].compactMap { $0 })
    }

    public var opening: SkipRange? { segments.first { $0.kind == .opening }?.range }
    public var ending: SkipRange? { segments.first { $0.kind == .ending }?.range }
    public var isEmpty: Bool { segments.isEmpty }

    /// The segment under `time`. Its range stops a second before the end of the video, so that
    /// skipping an ending still lets the episode finish on its own.
    public func segment(at time: TimeInterval, duration: TimeInterval) -> SkipSegment? {
        for segment in segments {
            let end = duration > 0 ? min(segment.range.end, duration - 1) : segment.range.end
            let range = SkipRange(start: segment.range.start, end: end)
            if range.contains(time) {
                return SkipSegment(kind: segment.kind, range: range, title: segment.title, autoSkip: segment.autoSkip)
            }
        }
        return nil
    }
}

public struct StreamQuality: Codable, Equatable, Hashable, Comparable, Sendable {
    public let height: Int?
    public let label: String

    public init(height: Int?, label: String? = nil) {
        self.height = height
        if let label {
            self.label = label
        } else if let height, height > 0 {
            self.label = "\(height)p"
        } else {
            self.label = "Авто"
        }
    }

    public static func < (lhs: StreamQuality, rhs: StreamQuality) -> Bool {
        (lhs.height ?? 0) < (rhs.height ?? 0)
    }
}

public struct ResolvedStream: Codable, Equatable, Identifiable, Sendable {
    public var id: String { "\(quality.label)-\(url.absoluteString)" }
    public let url: URL
    public let quality: StreamQuality
    public let mimeType: String?
    public let isHLS: Bool
    public let headers: [String: String]

    public init(
        url: URL,
        quality: StreamQuality,
        mimeType: String? = nil,
        isHLS: Bool,
        headers: [String: String] = [:]
    ) {
        self.url = url
        self.quality = quality
        self.mimeType = mimeType
        self.isHLS = isHLS
        self.headers = headers
    }
}

public struct ResolvedPlayback: Codable, Equatable, Sendable {
    public let streams: [ResolvedStream]
    public let skipMarks: SkipMarks?
    public let resolverName: String

    public init(streams: [ResolvedStream], skipMarks: SkipMarks? = nil, resolverName: String) {
        self.streams = streams.sorted { $0.quality > $1.quality }
        self.skipMarks = skipMarks
        self.resolverName = resolverName
    }

    public func bestStream(preferredQuality: PreferredQuality) -> ResolvedStream? {
        guard !streams.isEmpty else { return nil }
        if preferredQuality == .highest || preferredQuality == .lowest {
            let sized = streams.filter { ($0.quality.height ?? 0) > 0 }
            let pick = preferredQuality == .highest
                ? sized.max(by: { ($0.quality.height ?? 0) < ($1.quality.height ?? 0) })
                : sized.min(by: { ($0.quality.height ?? 0) < ($1.quality.height ?? 0) })
            return pick ?? streams.first
        }
        if preferredQuality == .auto {
            if let auto = streams.first(where: { $0.quality.height == nil }) {
                return auto
            }
            return streams.first
        }
        let target = preferredQuality.rawValue
        if let exact = streams.first(where: { $0.quality.height == target }) {
            return exact
        }
        let belowOrEqual = streams.filter { ($0.quality.height ?? 0) > 0 && ($0.quality.height ?? 0) <= target }
        if let closest = belowOrEqual.sorted(by: { $0.quality > $1.quality }).first {
            return closest
        }
        return streams.first
    }

    /// The same quality among freshly resolved links, or the closest one below it.
    public func stream(matching quality: StreamQuality) -> ResolvedStream? {
        if let exact = streams.first(where: { $0.quality.height == quality.height }) { return exact }
        guard let height = quality.height else { return streams.first }
        return Self.lowerStream(than: StreamQuality(height: height), in: streams) ?? streams.last
    }

    /// The next quality down, `nil` when there is nothing lower.
    public static func lowerStream(than quality: StreamQuality, in streams: [ResolvedStream]) -> ResolvedStream? {
        // An adaptive stream has no height of its own: fall back to a modest fixed quality.
        let limit = quality.height ?? 481
        return streams
            .filter { ($0.quality.height ?? 0) > 0 && ($0.quality.height ?? 0) < limit }
            .max { $0.quality < $1.quality }
    }
}
