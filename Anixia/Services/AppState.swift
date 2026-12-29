import Combine
import Foundation
import SwiftUI
import AnixCore

public enum RootTab: Int, CaseIterable, Identifiable {
    case home = 0
    case discover = 1
    case bookmarks = 2
    case feed = 3

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .home: return "Главная"
        case .discover: return "Обзор"
        case .bookmarks: return "Закладки"
        case .feed: return "Лента"
        }
    }

    public var systemImage: String {
        switch self {
        case .home: return "house"
        case .discover: return "safari"
        case .bookmarks: return "bookmark"
        case .feed: return "rectangle.stack"
        }
    }

    public var selectedSystemImage: String {
        switch self {
        case .home: return "house.fill"
        case .discover: return "safari.fill"
        case .bookmarks: return "bookmark.fill"
        case .feed: return "rectangle.stack.fill"
        }
    }
}

public struct PlayerLaunchContext: Identifiable, Sendable {
    public let id = UUID()
    public let release: Release
    public let voiceover: Voiceover
    public let source: EpisodeSource
    public let episodes: [Episode]
    public let startIndex: Int
    public let resumeSeconds: Double

    public init(
        release: Release,
        voiceover: Voiceover,
        source: EpisodeSource,
        episodes: [Episode],
        startIndex: Int,
        resumeSeconds: Double = 0
    ) {
        self.release = release
        self.voiceover = voiceover
        self.source = source
        self.episodes = episodes
        self.startIndex = max(0, min(startIndex, max(episodes.count - 1, 0)))
        self.resumeSeconds = max(0, resumeSeconds)
    }
}

/// Where a title is kept in the account's bookmarks.
struct BookmarkPlace: Equatable {
    var list: BookmarkType?
    var isFavorite = false
}

struct WatchedEpisode {
    let releaseId: Int
    let sourceId: Int
    let position: Int
}

@MainActor
public final class AppState: ObservableObject {
    public let client: AnixClient
    public let resolver: VideoResolverRouter
    public let store: LocalStore
    public let keychain: KeychainTokenStore

    @Published public var settings: AppSettings
    @Published public var currentProfile: Profile?
    @Published public var isAuthenticated: Bool
    @Published public var watchProgress: [WatchProgress]
    @Published public var activePlayerSession: PlayerLaunchContext?
    @Published public var selectedTab: RootTab = .home
    @Published public var deepLinkReleaseId: Int?
    @Published public var unreadNotificationsCount: Int = 0
    @Published public var customMyTabFilter: FilterRequest
    @Published public var customMyTabTitle: String

    public var isCustomMyTabConfigured: Bool {
        settings.customMyTabFilter != nil
    }

    public var resolvedMyTabTitle: String {
        customMyTabTitle.isEmpty ? HomeTabPreset.myTab.title : customMyTabTitle
    }

    @Published public var showAuthSheet: Bool = false
    @Published public var showSearchModal: Bool = false
    @Published public var showNotificationsSheet: Bool = false
    @Published public var showSettingsSheet: Bool = false
    @Published public var showProfileSheet: Bool = false
    /// Fires when the player counts an episode as watched.
    let episodeWatched = PassthroughSubject<WatchedEpisode, Never>()
    /// Asks the bookmarks tab where a title is kept, when the server no longer tells.
    var bookmarkLookup: ((Int) -> BookmarkPlace?)?
    /// Fires when a title is taken out of the bookmarks from its own page.
    let bookmarkRemoved = PassthroughSubject<Int, Never>()
    /// Grows whenever an episode is added to the account's history.
    @Published public var historyRevision = 0
    /// The episode «Продолжить просмотр» offers, if any.
    @Published public private(set) var continueWatching: WatchProgress?

    private var refreshProfileTask: Task<Profile?, Never>?

    public init(
        store: LocalStore = LocalStore(directoryURL: LocalStore.defaultDirectoryURL()),
        keychain: KeychainTokenStore = KeychainTokenStore()
    ) {
        self.store = store
        self.keychain = keychain
        let loadedSettings = store.loadSettings()
        self.settings = loadedSettings
        self.customMyTabFilter = loadedSettings.customMyTabFilter ?? HomeTabPreset.myTab.defaultFilter
        self.customMyTabTitle = (loadedSettings.customMyTabTitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        self.watchProgress = store.loadProgress()
        self.continueWatching = store.continueWatchingProgress()
        self.currentProfile = store.cachedProfile()
        Self.applyStartTabs(loadedSettings.appearance)
        Self.configureURLCache()

        let baseURL = URL(string: loadedSettings.apiBaseURL) ?? AnixClient.defaultBaseURL
        let savedToken = keychain.load()
        self.isAuthenticated = savedToken != nil
        self.client = AnixClient(baseURL: baseURL, token: savedToken?.token)
        self.resolver = VideoResolverRouter()

        if savedToken != nil {
            Task { [weak self] in
                await self?.refreshProfile()
                await self?.refreshNotificationCount()
            }
        }
    }

    // MARK: - Auth

    public func signIn(login: String, password: String) async throws {
        let response = try await client.signIn(login: login, password: password)
        keychain.save(ProfileToken(id: response.profile.id, token: response.profileToken.token))
        store.saveCachedProfile(response.profile)
        currentProfile = response.profile
        isAuthenticated = true
        showAuthSheet = false
        await refreshNotificationCount()
    }

    public func completeAuth(profile: Profile, profileToken: ProfileToken) async {
        await client.setToken(profileToken.token)
        keychain.save(ProfileToken(id: profile.id, token: profileToken.token))
        store.saveCachedProfile(profile)
        currentProfile = profile
        isAuthenticated = true
        showAuthSheet = false
        await refreshNotificationCount()
    }

    public func updateSessionToken(_ newToken: String) async {
        let trimmed = newToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        await client.setToken(trimmed)
        let profileId = currentProfile?.id ?? keychain.load()?.id ?? 0
        keychain.save(ProfileToken(id: profileId, token: trimmed))
    }

    public func signOut() async {
        refreshProfileTask?.cancel()
        refreshProfileTask = nil
        await client.setToken(nil)
        keychain.delete()
        store.saveCachedProfile(nil)
        currentProfile = nil
        isAuthenticated = false
        unreadNotificationsCount = 0
        BellNotifier.shared.clearDelivered()
    }

    public func refreshProfile(id: Int? = nil) async {
        guard isAuthenticated, let savedToken = keychain.load() else { return }

        if id == nil, let existingTask = refreshProfileTask {
            _ = await existingTask.value
            return
        }

        let task = Task<Profile?, Never> { [weak self] in
            guard let self else { return nil }
            defer {
                if id == nil {
                    self.refreshProfileTask = nil
                }
            }

            var seen = Set<Int>()
            let candidates = [id, self.currentProfile?.id, savedToken.id]
                .compactMap { $0 }
                .filter { $0 > 0 && seen.insert($0).inserted }

            for candidateId in candidates {
                guard !Task.isCancelled, self.isAuthenticated else { return nil }
                if let res = try? await self.client.profile(id: candidateId) {
                    guard !Task.isCancelled, self.isAuthenticated else { return nil }
                    if res.isMyProfile {
                        self.applyVerifiedOwnProfile(res.profile, token: savedToken.token)
                        return res.profile
                    } else if self.currentProfile?.id == candidateId {
                        self.currentProfile = nil
                        self.store.saveCachedProfile(nil)
                    }
                }
            }

            guard !Task.isCancelled, self.isAuthenticated else { return nil }
            if let recovered = await self.client.resolveOwnProfile(), recovered.isMyProfile {
                guard !Task.isCancelled, self.isAuthenticated else { return nil }
                self.applyVerifiedOwnProfile(recovered.profile, token: savedToken.token)
                return recovered.profile
            }

            return nil
        }

        if id == nil {
            refreshProfileTask = task
        }
        _ = await task.value
    }

    // MARK: - Badge change

    private struct BadgeChange {
        let profileId: Int
        let badge: ProfileBadge?
        let date: Date
    }

    /// The badge set or removed a moment ago. Right after the change the server may still
    /// answer with the old one, so for a few minutes our choice wins.
    private var recentBadgeChange: BadgeChange?

    public func rememberBadgeChange(_ badge: ProfileBadge?, profileId: Int) {
        recentBadgeChange = BadgeChange(profileId: profileId, badge: badge, date: Date())
        if let current = currentProfile, current.id == profileId {
            let updated = current.updatingBadge(badge)
            currentProfile = updated
            store.saveCachedProfile(updated)
        }
    }

    /// The profile with the badge the user just chose, while the server catches up.
    private func reconcileBadge(_ profile: Profile) -> Profile {
        guard let change = recentBadgeChange, change.profileId == profile.id else { return profile }
        if profile.badge?.id == change.badge?.id || Date().timeIntervalSince(change.date) > 300 {
            recentBadgeChange = nil
            return profile
        }
        return profile.updatingBadge(change.badge)
    }

    // MARK: - Theme change

    /// Kept until the server sends the profile with the new look.
    private var recentThemeChange: ProfileThemeChange?

    /// The new look is unknown until the server profile catches up.
    public var isWaitingForTheme: Bool {
        recentThemeChange.map { $0.theme == nil } ?? false
    }

    /// Remembers the choice and returns the profile with the new look, if it is already known.
    public func rememberThemeChange(themeId: Int, reply: ProfileTheme?, shown profile: Profile) -> Profile {
        let change = ProfileThemeChange(chosenId: themeId, reply: reply, shown: profile, after: recentThemeChange)
        recentThemeChange = change
        if let current = currentProfile, current.id == profile.id {
            let updated = change.applied(to: current)
            currentProfile = updated
            store.saveCachedProfile(updated)
        }
        return change.applied(to: profile)
    }

    private func reconcileTheme(_ profile: Profile) -> Profile {
        guard let change = recentThemeChange, change.profileId == profile.id else { return profile }
        guard change.isPending(for: profile) else {
            recentThemeChange = nil
            return profile
        }
        return change.applied(to: profile)
    }

    /// The profile with the badge and the theme the user just chose, while the server catches up.
    public func reconcileRecentChanges(_ profile: Profile) -> Profile {
        reconcileTheme(reconcileBadge(profile))
    }

    private func applyVerifiedOwnProfile(_ profile: Profile, token: String?) {
        let profile = reconcileRecentChanges(profile)
        currentProfile = profile
        store.saveCachedProfile(profile)
        if let token, !token.isEmpty, keychain.load()?.id != profile.id {
            keychain.save(ProfileToken(id: profile.id, token: token))
        }
    }

    // MARK: - Notifications

    public func refreshNotificationCount() async {
        guard isAuthenticated else {
            unreadNotificationsCount = 0
            return
        }
        if let count = try? await client.notificationCount() {
            unreadNotificationsCount = max(0, count)
        }
    }

    public func markNotificationsRead() async {
        guard isAuthenticated else { return }
        try? await client.markNotificationsRead()
        unreadNotificationsCount = 0
        BellNotifier.shared.clearDelivered()
    }

    // MARK: - Settings & Custom Home Tab

    /// `@AppStorage` keys of the remembered Home / Bookmarks tabs.
    static let homeTabStorageKey = "anix.home.selectedTab"
    static let bookmarksTabStorageKey = "anix.bookmarks.selectedTab"

    /// `UserDefaults` key of the on-disk image cache limit, megabytes.
    static let imageCacheLimitKey = "anix.settings.imageCacheMB"
    static let defaultImageCacheLimitMB = 250

    /// «Размер кэша изображений»: posters and avatars go through `URLSession.shared`,
    /// so its `URLCache` is the on-disk image cache.
    static func configureURLCache() {
        let stored = UserDefaults.standard.integer(forKey: imageCacheLimitKey)
        let megabytes = stored > 0 ? stored : defaultImageCacheLimitMB
        URLCache.shared = URLCache(
            memoryCapacity: 32 * 1024 * 1024,
            diskCapacity: megabytes * 1024 * 1024,
            directory: nil
        )
    }

    /// «Вкладка по умолчанию»: on launch the chosen tab replaces the remembered one,
    /// before any screen reads it (so there is no visible jump between tabs).
    private static func applyStartTabs(_ appearance: AppearanceSettings) {
        let defaults = UserDefaults.standard
        if let home = appearance.homeDefaultTab, !home.isEmpty {
            defaults.set(home, forKey: homeTabStorageKey)
        }
        if let bookmarks = appearance.bookmarksDefaultTab, !bookmarks.isEmpty {
            defaults.set(bookmarks, forKey: bookmarksTabStorageKey)
        }
    }

    public func updateSettings(_ transform: (inout AppSettings) -> Void) {
        var next = settings
        transform(&next)
        settings = next
        store.saveSettings(next)

        if let url = URL(string: next.apiBaseURL) {
            Task { [client] in
                await client.setBaseURL(url)
            }
        }
    }

    public func updateCustomMyTabFilter(_ filter: FilterRequest, title: String? = nil) {
        customMyTabFilter = filter
        let trimmedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let trimmedTitle {
            customMyTabTitle = trimmedTitle
        }
        updateSettings {
            $0.customMyTabFilter = filter
            if let trimmedTitle {
                $0.customMyTabTitle = trimmedTitle.isEmpty ? nil : trimmedTitle
            }
        }
    }

    public func resetCustomMyTab() {
        customMyTabFilter = HomeTabPreset.myTab.defaultFilter
        customMyTabTitle = ""
        updateSettings {
            $0.customMyTabFilter = nil
            $0.customMyTabTitle = nil
        }
    }

    // MARK: - Watch Progress & Selection Memory

    public func saveWatchProgress(_ entry: WatchProgress) {
        watchProgress = store.upsertProgress(entry)
        continueWatching = store.continueWatchingProgress()
    }

    /// Forgets where the release was left off, e.g. when it is removed from the history.
    public func removeWatchProgress(for releaseId: Int) {
        watchProgress = store.removeProgress(releaseId: releaseId)
        continueWatching = store.continueWatchingProgress()
    }

    public func hideContinueWatching() {
        store.hideContinueWatching()
        continueWatching = store.continueWatchingProgress()
    }

    public func progress(for releaseId: Int) -> WatchProgress? {
        watchProgress.first { $0.releaseId == releaseId }
    }

    public func clearWatchProgress() {
        store.clearProgress()
        watchProgress = []
        continueWatching = nil
    }

    /// «Продолжать с прошлого просмотра»: forget every remembered voiceover / source.
    public func clearSavedSelections() {
        store.clearSelections()
    }

    public var savedSelectionsCount: Int {
        store.selectionsCount
    }

    public func savedSelection(for releaseId: Int) -> EpisodeSelection? {
        guard settings.player.rememberSelection else { return nil }
        return store.selection(for: releaseId)
    }

    public func saveSelection(for releaseId: Int, voiceoverId: Int, sourceId: Int) {
        guard settings.player.rememberSelection else { return }
        store.saveSelection(EpisodeSelection(voiceoverId: voiceoverId, sourceId: sourceId), for: releaseId)
    }

    // MARK: - Search History

    public func addSearchHistory(_ query: String) {
        let updated = store.addSearchQuery(query)
        settings.searchHistory = updated
    }

    public func clearSearchHistory() {
        settings.searchHistory = store.clearSearchHistory()
    }

    // MARK: - Player Launch & Deep Links

    public func launchPlayer(_ context: PlayerLaunchContext) {
        saveSelection(
            for: context.release.id,
            voiceoverId: context.voiceover.id,
            sourceId: context.source.id
        )
        activePlayerSession = context
    }

    public func resumeWatchProgress(_ entry: WatchProgress) async throws {
        async let releaseTask = client.release(id: entry.releaseId)
        async let episodesTask = client.episodes(
            releaseId: entry.releaseId,
            voiceoverId: entry.voiceoverId,
            sourceId: entry.sourceId
        )
        let release = try await releaseTask
        guard !release.watchAccess.isRestricted else { throw WatchRestrictedError(release: release) }
        let episodes = try await episodesTask
        guard !episodes.isEmpty else {
            throw AnixError.resolverError("Список серий недоступен")
        }
        let idx = episodes.firstIndex { $0.position == entry.episodePosition } ?? 0
        let vo = Voiceover(id: entry.voiceoverId, name: entry.voiceoverName)
        let src = EpisodeSource(id: entry.sourceId, name: entry.sourceName, type: vo)
        launchPlayer(PlayerLaunchContext(
            release: release,
            voiceover: vo,
            source: src,
            episodes: episodes,
            startIndex: idx,
            resumeSeconds: entry.seconds
        ))
    }

    public func handleDeepLink(_ url: URL) {
        guard url.scheme?.lowercased() == "anixart" else { return }
        let host = url.host?.lowercased() ?? ""
        let pathParts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        if host == "release", let first = pathParts.first, let id = Int(first) {
            selectedTab = .home
            deepLinkReleaseId = id
        } else if let first = pathParts.first, first.lowercased() == "release",
                  pathParts.count > 1, let id = Int(pathParts[1]) {
            selectedTab = .home
            deepLinkReleaseId = id
        }
    }
}
