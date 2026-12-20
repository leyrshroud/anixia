import Foundation
import AnixCore

/// «Альтернативное соединение» (Anixart 11): pictures go through mirror hosts when this network
/// blocks the main picture servers. «Автоматически» follows the server's advice from
/// `config/urls`, and here also switches on by itself once a picture only loads from a mirror.
@MainActor
final class AlternativeConnection: ObservableObject {
    static let shared = AlternativeConnection()

    @Published private(set) var mode: AlternativeConnectionMode
    /// `should_use_mirror_urls` from `config/urls` for the current network.
    @Published private(set) var serverRecommends: Bool
    /// A picture failed on the main server and loaded from its mirror during this launch.
    @Published private(set) var mirrorProvenNeeded = false
    private(set) var staticDomain: String

    private let defaults: UserDefaults

    private enum Keys {
        static let mode = "anix.connection.alternativeMode"
        static let serverRecommends = "anix.connection.serverRecommendsMirrors"
        static let staticDomain = "anix.connection.staticDomain"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        mode = AlternativeConnectionMode(rawValue: defaults.integer(forKey: Keys.mode)) ?? .auto
        serverRecommends = defaults.bool(forKey: Keys.serverRecommends)
        let domain = defaults.string(forKey: Keys.staticDomain) ?? ""
        staticDomain = domain.isEmpty ? StaticMirror.defaultStaticDomain : domain
    }

    /// Mirrors are in use right now.
    var isActive: Bool {
        mode.isActive(serverRecommends: serverRecommends) || (mode == .auto && mirrorProvenNeeded)
    }

    func setMode(_ newMode: AlternativeConnectionMode) {
        mode = newMode
        defaults.set(newMode.rawValue, forKey: Keys.mode)
    }

    // MARK: - Pictures

    /// The address to load a picture from.
    func resolve(_ url: URL) -> URL {
        StaticMirror.rewrite(url, enabled: isActive, staticDomain: staticDomain)
    }

    func mirror(of url: URL) -> URL {
        StaticMirror.rewrite(url, enabled: true, staticDomain: staticDomain)
    }

    /// In «Автоматически» a static picture that does not load is retried through its mirror.
    func canFallBack(for url: URL) -> Bool {
        mode == .auto && StaticMirror.isStatic(url, staticDomain: staticDomain)
    }

    func noteMirrorWorked() {
        if !mirrorProvenNeeded { mirrorProvenNeeded = true }
    }

    // MARK: - Server config

    /// `config/urls` once per launch: does the server advise mirrors for this network?
    func refresh(client: AnixClient) async {
        guard let urls = try? await client.configUrls() else { return }
        if urls.shouldUseMirrorUrls != serverRecommends {
            serverRecommends = urls.shouldUseMirrorUrls
            defaults.set(urls.shouldUseMirrorUrls, forKey: Keys.serverRecommends)
        }
    }

    /// `staticDomain` from `config/toggles`.
    func updateStaticDomain(_ domain: String?) {
        let trimmed = domain?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty, trimmed != staticDomain else { return }
        staticDomain = trimmed
        defaults.set(trimmed, forKey: Keys.staticDomain)
    }
}
