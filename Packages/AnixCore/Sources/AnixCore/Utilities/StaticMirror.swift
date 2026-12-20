import Foundation

/// «Альтернативное соединение» of Anixart 11: pictures from the static domain are loaded through
/// mirror hosts (`s.anixmirai.com` → `mirror-s.anixmirai.com`), which some networks let through
/// when the main ones are blocked. Same rules as `Common` in the Android app.
public enum StaticMirror {
    /// `staticDomain` from `config/toggles`; this is also the app's default.
    public static let defaultStaticDomain = "anixmirai.com"
    /// The old static host, always treated as static as well.
    static let legacyStaticHost = "static.anixart.tv"

    /// `true` when the address points at the picture servers.
    public static func isStatic(_ url: URL, staticDomain: String = defaultStaticDomain) -> Bool {
        guard let host = url.host?.lowercased(), !host.isEmpty else { return false }
        let domain = staticDomain.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return (!domain.isEmpty && host.contains(domain)) || host.contains(legacyStaticHost)
    }

    /// The mirror host: `mirror-<first label>.<rest>` for subdomains, `mirror.<host>` otherwise.
    public static func mirrorHost(_ host: String) -> String {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        if parts.count > 2 {
            return "mirror-" + parts[0] + "." + parts.dropFirst().joined(separator: ".")
        }
        return "mirror." + host
    }

    /// `url` moved to its mirror when `enabled` and it is a static address; otherwise unchanged.
    public static func rewrite(_ url: URL, enabled: Bool, staticDomain: String = defaultStaticDomain) -> URL {
        guard enabled, isStatic(url, staticDomain: staticDomain), let host = url.host, !isMirrorHost(host),
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url
        }
        components.host = mirrorHost(host)
        return components.url ?? url
    }

    public static func isMirrorHost(_ host: String) -> Bool {
        let lower = host.lowercased()
        return lower.hasPrefix("mirror-") || lower.hasPrefix("mirror.")
    }
}

/// Setting «Альтернативное соединение»: on the server's advice, always, or never.
public enum AlternativeConnectionMode: Int, CaseIterable, Sendable {
    case auto = 0
    case on = 1
    case off = 2

    /// `Prefs.isApiAlt`: the forced modes win, «auto» follows `config/urls`.
    public func isActive(serverRecommends: Bool) -> Bool {
        switch self {
        case .on: return true
        case .off: return false
        case .auto: return serverRecommends
        }
    }
}

/// `GET config/urls`: API addresses and whether this network should use the mirrors.
public struct ConfigUrlsResponse: Decodable, Sendable {
    public let apiUrls: [String]
    public let shouldUseMirrorUrls: Bool

    enum CodingKeys: String, CodingKey {
        case apiUrls = "api_urls"
        case shouldUseMirrorUrls = "should_use_mirror_urls"
    }

    public init(apiUrls: [String] = [], shouldUseMirrorUrls: Bool = false) {
        self.apiUrls = apiUrls
        self.shouldUseMirrorUrls = shouldUseMirrorUrls
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        apiUrls = (try? c.decode([String].self, forKey: .apiUrls)) ?? []
        shouldUseMirrorUrls = (try? c.decode(Bool.self, forKey: .shouldUseMirrorUrls)) ?? false
    }
}
