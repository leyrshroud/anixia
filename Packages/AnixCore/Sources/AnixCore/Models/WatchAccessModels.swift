import Foundation

/// What the server lets this viewer do with a title. The order of the checks is the original app's.
public enum WatchAccess: Equatable, Sendable {
    case announcement
    /// Not shown in the viewer's country.
    case blocked
    case disabled
    /// Licensed: only the official platforms may be offered.
    case officialOnly
    case available

    public var isRestricted: Bool {
        switch self {
        case .blocked, .disabled, .officialOnly: return true
        case .announcement, .available: return false
        }
    }
}

extension Release {
    public var watchAccess: WatchAccess {
        if isAnnouncedRelease { return .announcement }
        if isViewBlocked { return .blocked }
        if isPlayDisabled { return .disabled }
        if isOfficialOnly { return .officialOnly }
        return .available
    }
}

/// Playback was asked for a title the server restricts for this viewer.
public struct WatchRestrictedError: Error, Sendable {
    public let release: Release

    public init(release: Release) {
        self.release = release
    }
}

/// A licensed service that shows the title.
public struct StreamingPlatform: Decodable, Identifiable, Hashable, Sendable {
    public let id: Int
    public let name: String
    public let icon: String
    public let url: String

    public init(id: Int, name: String, icon: String = "", url: String) {
        self.id = id
        self.name = name
        self.icon = icon
        self.url = url
    }

    enum CodingKeys: String, CodingKey {
        case id, name, icon, url
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = c.decodeLossyInt(forKey: .id)
        self.name = c.decodeLossyString(forKey: .name)
        self.icon = c.decodeLossyString(forKey: .icon)
        self.url = c.decodeLossyString(forKey: .url)
    }

    /// The page to open; nothing but a web address is accepted.
    public var link: URL? {
        guard let link = URL(string: url.trimmingCharacters(in: .whitespacesAndNewlines)),
              ["https", "http"].contains(link.scheme?.lowercased() ?? ""),
              link.host?.isEmpty == false else { return nil }
        return link
    }
}
