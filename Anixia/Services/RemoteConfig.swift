import Foundation
import AnixCore

/// Server switches from `config/toggles` and the Home announcements from `config/bulletins`,
/// kept between launches the way Anixart stores them in its preferences
/// (`SNOWFALL`, `BULLETINS`, `BULLETIN_DISMISSALS`).
@MainActor
final class RemoteConfig: ObservableObject {
    static let shared = RemoteConfig()

    /// Winter look: snow in the main header and a snowdrift on the header tabs bar.
    @Published private(set) var snowfall: Bool
    @Published private(set) var bulletins: [Bulletin]
    @Published private(set) var dismissals: [Int64: Int64]

    private let defaults: UserDefaults
    private var bulletinsRaw: String
    private var refreshSeconds = 60
    private var bulletinsFetch: Task<Void, Never>?
    private var lastBulletinsFetch: Date?

    private enum Keys {
        static let snowfall = "anix.config.snowfall"
        static let bulletins = "anix.config.bulletins"
        static let dismissals = "anix.config.bulletinDismissals"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        snowfall = defaults.bool(forKey: Keys.snowfall)
        let raw = defaults.string(forKey: Keys.bulletins) ?? ""
        bulletinsRaw = raw
        bulletins = Bulletin.parseList(JSONValue.parse(raw))
        dismissals = BulletinSchedule.decodeDismissals(defaults.string(forKey: Keys.dismissals) ?? "")
    }

    /// The card shown at the top of «Главная», if any.
    var activeBulletin: Bulletin? {
        BulletinSchedule.active(bulletins, dismissals: dismissals, nowMillis: Self.nowMillis)
    }

    // MARK: - Loading

    /// `config/toggles` on launch: the snowfall switch and the first batch of announcements.
    func refreshToggles(client: AnixClient) async {
        guard let toggles = try? await client.configToggles() else { return }
        AlternativeConnection.shared.updateStaticDomain(toggles.staticDomain)
        if toggles.snowfall != snowfall {
            snowfall = toggles.snowfall
            defaults.set(toggles.snowfall, forKey: Keys.snowfall)
        }
        if let list = toggles.bulletins {
            storeBulletins(list)
        }
    }

    /// While «Главная» is on screen: asks `config/bulletins` every `refresh_seconds`
    /// (60 by default), so new announcements appear without restarting the app.
    func pollBulletins(client: AnixClient) async {
        while !Task.isCancelled {
            let elapsed = lastBulletinsFetch.map { Date().timeIntervalSince($0) } ?? .infinity
            if elapsed >= Double(refreshSeconds) {
                await fetchBulletins(client: client)
            }
            let wait = max(1, Double(refreshSeconds) - (lastBulletinsFetch.map { Date().timeIntervalSince($0) } ?? 0))
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
        }
    }

    private func fetchBulletins(client: AnixClient) async {
        if let running = bulletinsFetch {
            await running.value
            return
        }
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.lastBulletinsFetch = Date()
                self.bulletinsFetch = nil
            }
            guard let response = try? await client.configBulletins() else { return }
            if let seconds = response.refreshSeconds, seconds > 0 {
                self.refreshSeconds = seconds
            }
            if let list = response.bulletins {
                self.storeBulletins(list)
            }
        }
        bulletinsFetch = task
        await task.value
    }

    private func storeBulletins(_ list: JSONValue) {
        let raw = list.canonicalString
        guard raw != bulletinsRaw else { return }
        bulletinsRaw = raw
        defaults.set(raw, forKey: Keys.bulletins)
        bulletins = Bulletin.parseList(list)
    }

    // MARK: - Hiding

    /// The close button or a «hide» action: gone for `dismiss_hours`, or for good without it.
    func dismiss(_ bulletin: Bulletin) {
        dismissals = BulletinSchedule.dismiss(bulletin, in: dismissals, nowMillis: Self.nowMillis)
        defaults.set(BulletinSchedule.encodeDismissals(dismissals), forKey: Keys.dismissals)
    }

    private static var nowMillis: Int64 {
        Int64(Date().timeIntervalSince1970 * 1000)
    }
}
