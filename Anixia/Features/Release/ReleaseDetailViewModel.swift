import Combine
import SwiftUI
import AnixCore

@MainActor
final class ReleaseDetailViewModel: ObservableObject {
    let releaseId: Int

    // Release
    @Published private(set) var release: Release?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    /// The title was deleted or hidden, so there is nothing to show.
    @Published private(set) var isUnavailable = false

    // Episodes pipeline
    @Published private(set) var voiceovers: [Voiceover] = []
    @Published private(set) var selectedVoiceover: Voiceover?
    @Published private(set) var sources: [EpisodeSource] = []
    @Published private(set) var selectedSource: EpisodeSource?
    @Published private(set) var episodes: [Episode] = []
    @Published private(set) var isLoadingVoiceovers = false
    @Published private(set) var isLoadingEpisodes = false
    @Published private(set) var episodesError: String?
    @Published var episodesAscending = true

    // User state
    @Published private(set) var bookmark: BookmarkType?
    @Published private(set) var isFavorite = false
    @Published private(set) var myVote = 0
    @Published private(set) var isUpdatingBookmark = false
    @Published private(set) var isUpdatingFavorite = false
    @Published private(set) var isVoting = false
    @Published var actionError: String?

    // Preview comments & extra videos
    @Published private(set) var previewComments: [ReleaseComment] = []
    @Published private(set) var isLoadingComments = false
    @Published private(set) var commentsTotalCount = 0
    @Published private(set) var favoriteCount = 0
    @Published private(set) var videoBlocks: [ReleaseVideoBlock] = []
    @Published private(set) var platforms: [StreamingPlatform] = []

    private weak var appState: AppState?
    private var episodesGeneration = 0
    private var watchedSubscription: AnyCancellable?

    init(releaseId: Int) {
        self.releaseId = releaseId
    }

    func bind(_ appState: AppState) {
        guard self.appState !== appState else { return }
        self.appState = appState
        watchedSubscription = appState.episodeWatched.sink { [weak self] watched in
            self?.showWatched(watched)
        }
    }

    /// Ticks the episode in the list the player was opened from.
    private func showWatched(_ watched: WatchedEpisode) {
        guard watched.releaseId == releaseId, watched.sourceId == selectedSource?.id,
              let index = episodes.firstIndex(where: { $0.position == watched.position }) else { return }
        episodes[index].isWatched = true
    }

    private var client: AnixClient? { appState?.client }

    private var isAuthenticated: Bool { appState?.isAuthenticated ?? false }

    // MARK: - Derived

    var sortedEpisodes: [Episode] {
        episodesAscending
            ? episodes.sorted { $0.position < $1.position }
            : episodes.sorted { $0.position > $1.position }
    }

    var watchedCount: Int {
        episodes.filter(\.isWatched).count
    }

    /// Local progress entry for this release, if it matches the current voiceover/source.
    var localProgress: WatchProgress? {
        guard let entry = appState?.progress(for: releaseId) else { return nil }
        return entry
    }

    var matchingProgress: WatchProgress? {
        guard let entry = localProgress,
              entry.voiceoverId == selectedVoiceover?.id,
              entry.sourceId == selectedSource?.id else { return nil }
        return entry
    }

    var hasStartedWatching: Bool {
        localProgress != nil || release?.lastViewEpisode != nil
    }

    var isUpcoming: Bool {
        guard let release else { return false }
        if release.isAnnouncedRelease { return true }
        if release.watchAccess.isRestricted { return false }
        return release.episodesReleased == 0 && !isLoadingVoiceovers && voiceovers.isEmpty
    }

    var canPlay: Bool {
        guard let release else { return false }
        return !release.watchAccess.isRestricted && !episodes.isEmpty && selectedVoiceover != nil && selectedSource != nil
    }

    var playButtonTitle: String {
        if let progress = matchingProgress {
            return "Продолжить · \(progress.episodeName.isEmpty ? "серия \(progress.episodePosition)" : progress.episodeName)"
        }
        if let progress = localProgress {
            return "Продолжить · серия \(progress.episodePosition)"
        }
        return "Смотреть"
    }

    func progress(for episode: Episode) -> Double? {
        guard let entry = matchingProgress, entry.episodePosition == episode.position else { return nil }
        return entry.fractionCompleted
    }

    // MARK: - Loading

    func loadIfNeeded() async {
        guard release == nil, !isLoading else { return }
        await load()
    }

    func load() async {
        guard let client else { return }
        isLoading = true
        errorMessage = nil
        do {
            let loaded = try await client.release(id: releaseId, extendedMode: true, details: true)
            apply(loaded)
            isLoading = false
            guard !isUnavailable else { return }
            async let voiceoversTask: Void = loadVoiceovers()
            async let commentsTask: Void = loadPreviewComments()
            async let videosTask: Void = loadVideos()
            async let platformsTask: Void = loadPlatforms()
            _ = await (voiceoversTask, commentsTask, videosTask, platformsTask)
        } catch {
            show(error)
            isLoading = false
        }
    }

    private func show(_ error: Error) {
        if (error as? AnixError)?.isReleaseNotFound == true {
            markUnavailable()
        } else if release == nil {
            errorMessage = error.localizedDescription
        }
    }

    private func markUnavailable() {
        isUnavailable = true
        errorMessage = nil
        if isAuthenticated, bookmark == nil, !isFavorite, let place = appState?.bookmarkLookup?(releaseId) {
            bookmark = place.list
            isFavorite = place.isFavorite
        }
    }

    // MARK: - Unavailable title

    var canRemoveFromBookmarks: Bool {
        isAuthenticated && (bookmark != nil || isFavorite)
    }

    /// Takes the title out of its list and the favourites.
    func removeFromBookmarks() async -> Bool {
        guard requireAuth(), let client, !isUpdatingBookmark else { return false }
        isUpdatingBookmark = true
        defer { isUpdatingBookmark = false }
        do {
            if let list = bookmark {
                try await client.removeFromBookmarkList(releaseId: releaseId, status: list)
                bookmark = nil
            }
            if isFavorite {
                try await client.removeFavorite(releaseId: releaseId)
                isFavorite = false
            }
            appState?.bookmarkRemoved.send(releaseId)
            Haptics.success()
            return true
        } catch {
            actionError = error.localizedDescription
            Haptics.error()
            return false
        }
    }

    func refresh() async {
        guard let client else { return }
        do {
            let loaded = try await client.release(id: releaseId, extendedMode: true, details: true)
            apply(loaded)
            errorMessage = nil
        } catch {
            show(error)
        }
        guard !isUnavailable else { return }
        if let voiceover = selectedVoiceover, let source = selectedSource {
            await loadEpisodes(voiceover: voiceover, source: source)
        } else {
            await loadVoiceovers()
        }
        await loadPreviewComments()
        await loadVideos()
        await loadPlatforms()
    }

    private func loadPlatforms() async {
        guard let client, release?.isAnnouncedRelease == false else { return }
        if let list = try? await client.streamingPlatforms(releaseId: releaseId) {
            platforms = list
        }
    }

    func loadVideos() async {
        guard let client else { return }
        if let res = try? await client.releaseVideos(releaseId: releaseId) {
            videoBlocks = res.blocks.filter { !$0.videos.isEmpty }
        }
    }

    /// Loads sources for the chosen voiceover and returns how many sources exist.
    /// If there is exactly 1 source, episodes are loaded automatically.
    func selectVoiceoverForStep(_ voiceover: Voiceover) async -> Int {
        guard let client else { return 0 }
        selectedVoiceover = voiceover
        selectedSource = nil
        sources = []
        episodes = []
        episodesError = nil
        isLoadingEpisodes = true
        episodesGeneration += 1
        let token = episodesGeneration
        do {
            let list = try await client.sources(releaseId: releaseId, voiceoverId: voiceover.id)
            guard token == episodesGeneration else { return 0 }
            sources = list
            if list.count == 1 {
                await loadEpisodes(voiceover: voiceover, source: list[0])
            } else {
                isLoadingEpisodes = false
                if list.isEmpty {
                    episodesError = "Для этой озвучки нет доступных источников"
                }
            }
            return list.count
        } catch {
            guard token == episodesGeneration else { return 0 }
            isLoadingEpisodes = false
            episodesError = error.localizedDescription
            return 0
        }
    }

    /// Jumps directly to a voiceover by ID (used when tapping the «Новая» update strip).
    func selectVoiceoverById(_ typeId: Int, preferredSourceId: Int?) async -> Bool {
        if voiceovers.isEmpty {
            await loadVoiceovers()
        }
        guard let target = voiceovers.first(where: { $0.id == typeId }) else { return false }
        await selectVoiceover(target, preferredSourceId: preferredSourceId)
        return true
    }

    private func apply(_ loaded: Release) {
        release = loaded
        isUnavailable = loaded.isDeleted
        bookmark = loaded.bookmarkType
        isFavorite = loaded.isFavorite
        favoriteCount = loaded.favoriteCount
        commentsTotalCount = max(loaded.commentCount, commentsTotalCount)
        if previewComments.isEmpty && !loaded.comments.isEmpty {
            previewComments = Array(loaded.comments.prefix(5))
        }
        myVote = loaded.effectiveVote
    }

    func loadPreviewComments() async {
        guard let client else { return }
        isLoadingComments = true
        do {
            let page = try await client.releaseComments(releaseId: releaseId, page: 0, sort: .popular)
            previewComments = Array(page.content.prefix(5))
            commentsTotalCount = max(page.totalCount, release?.commentCount ?? page.content.count)
        } catch {
            if previewComments.isEmpty, let fallback = release?.comments {
                previewComments = Array(fallback.prefix(5))
            }
        }
        isLoadingComments = false
    }

    func votePreviewComment(_ comment: ReleaseComment, tapped: CommentVoteType) async {
        guard tapped != .none, requireAuth(), let client else { return }
        let next = CommentVoting.next(current: comment.voteType, tapped: tapped)
        if let idx = previewComments.firstIndex(where: { $0.id == comment.id }) {
            previewComments[idx] = comment.applyingVote(next)
        }
        do {
            try await client.voteReleaseComment(commentId: comment.id, vote: tapped)
        } catch {
            if let idx = previewComments.firstIndex(where: { $0.id == comment.id }) {
                previewComments[idx] = comment
            }
            actionError = error.localizedDescription
            Haptics.error()
        }
    }

    func deletePreviewComment(_ comment: ReleaseComment) async {
        guard requireAuth(), let client else { return }
        do {
            try await client.deleteReleaseComment(commentId: comment.id)
            if let idx = previewComments.firstIndex(where: { $0.id == comment.id }) {
                previewComments[idx] = comment.updating(message: "", isDeleted: true)
            }
            Haptics.success()
        } catch {
            actionError = error.localizedDescription
            Haptics.error()
        }
    }

    func loadVoiceovers() async {
        guard let client, release?.watchAccess.isRestricted != true else { return }
        isLoadingVoiceovers = true
        episodesError = nil
        do {
            let list = try await client.voiceovers(releaseId: releaseId)
            voiceovers = list
            isLoadingVoiceovers = false
            guard !list.isEmpty else {
                selectedVoiceover = nil
                sources = []
                selectedSource = nil
                episodes = []
                return
            }
            let saved = appState?.savedSelection(for: releaseId)
            let progressEntry = localProgress
            let preferred = list.first { $0.id == saved?.voiceoverId }
                ?? list.first { $0.id == progressEntry?.voiceoverId }
                ?? list.first { $0.pinned }
                ?? list[0]
            await selectVoiceover(preferred, preferredSourceId: saved?.sourceId ?? progressEntry?.sourceId)
        } catch {
            isLoadingVoiceovers = false
            episodesError = error.localizedDescription
        }
    }

    func selectVoiceover(_ voiceover: Voiceover, preferredSourceId: Int? = nil) async {
        guard let client else { return }
        selectedVoiceover = voiceover
        selectedSource = nil
        sources = []
        episodes = []
        episodesError = nil
        isLoadingEpisodes = true
        episodesGeneration += 1
        let token = episodesGeneration
        do {
            let list = try await client.sources(releaseId: releaseId, voiceoverId: voiceover.id)
            guard token == episodesGeneration else { return }
            sources = list
            guard !list.isEmpty else {
                isLoadingEpisodes = false
                episodesError = "Для этой озвучки нет доступных источников"
                return
            }
            let source = list.first { $0.id == preferredSourceId } ?? list[0]
            await loadEpisodes(voiceover: voiceover, source: source)
        } catch {
            guard token == episodesGeneration else { return }
            isLoadingEpisodes = false
            episodesError = error.localizedDescription
        }
    }

    func selectSource(_ source: EpisodeSource) async {
        guard let voiceover = selectedVoiceover else { return }
        await loadEpisodes(voiceover: voiceover, source: source)
    }

    private func loadEpisodes(voiceover: Voiceover, source: EpisodeSource) async {
        guard let client else { return }
        selectedSource = source
        isLoadingEpisodes = true
        episodesError = nil
        episodesGeneration += 1
        let token = episodesGeneration
        do {
            let list = try await client.episodes(releaseId: releaseId, voiceoverId: voiceover.id, sourceId: source.id, sort: nil)
            guard token == episodesGeneration else { return }
            episodes = list
            isLoadingEpisodes = false
            if list.isEmpty {
                episodesError = "Серии пока недоступны"
            } else {
                appState?.saveSelection(for: releaseId, voiceoverId: voiceover.id, sourceId: source.id)
            }
        } catch {
            guard token == episodesGeneration else { return }
            episodes = []
            isLoadingEpisodes = false
            episodesError = error.localizedDescription
        }
    }

    // MARK: - Playback

    /// Starts playback: resumes local progress when it matches, otherwise the episode last opened
    /// on another device, otherwise the first unwatched one.
    func play() {
        guard let release, let voiceover = selectedVoiceover, let source = selectedSource, !episodes.isEmpty else { return }
        let ordered = episodes.sorted { $0.position < $1.position }
        var index = 0
        var resume: Double = 0
        if let progress = matchingProgress,
           let found = ordered.firstIndex(where: { $0.position == progress.episodePosition }) {
            index = found
            resume = progress.fractionCompleted < 0.97 ? progress.seconds : 0
        } else if let last = release.lastViewEpisode,
                  let found = ordered.firstIndex(where: { $0.position == last.position }) {
            index = found
        } else if let firstUnwatched = ordered.firstIndex(where: { !$0.isWatched }) {
            index = firstUnwatched
        }
        appState?.launchPlayer(PlayerLaunchContext(
            release: release,
            voiceover: voiceover,
            source: source,
            episodes: ordered,
            startIndex: index,
            resumeSeconds: resume
        ))
    }

    func play(_ episode: Episode) {
        guard let release, let voiceover = selectedVoiceover, let source = selectedSource else { return }
        let ordered = episodes.sorted { $0.position < $1.position }
        guard let index = ordered.firstIndex(where: { $0.id == episode.id }) else { return }
        var resume: Double = 0
        if let progress = matchingProgress, progress.episodePosition == episode.position, progress.fractionCompleted < 0.97 {
            resume = progress.seconds
        }
        appState?.launchPlayer(PlayerLaunchContext(
            release: release,
            voiceover: voiceover,
            source: source,
            episodes: ordered,
            startIndex: index,
            resumeSeconds: resume
        ))
    }

    // MARK: - User actions

    private func requireAuth() -> Bool {
        if isAuthenticated { return true }
        appState?.showAuthSheet = true
        return false
    }

    func setBookmark(_ type: BookmarkType?) async {
        guard requireAuth(), let client else { return }
        let previous = bookmark
        guard previous != type else { return }
        isUpdatingBookmark = true
        bookmark = type
        do {
            if let type {
                try await client.addToBookmarkList(releaseId: releaseId, status: type)
            } else if let previous {
                try await client.removeFromBookmarkList(releaseId: releaseId, status: previous)
            }
            Haptics.success()
        } catch {
            bookmark = previous
            actionError = error.localizedDescription
            Haptics.error()
        }
        isUpdatingBookmark = false
    }

    func toggleFavorite() async {
        guard requireAuth(), let client else { return }
        let target = !isFavorite
        isUpdatingFavorite = true
        isFavorite = target
        favoriteCount = max(0, favoriteCount + (target ? 1 : -1))
        do {
            if target {
                try await client.addFavorite(releaseId: releaseId)
            } else {
                try await client.removeFavorite(releaseId: releaseId)
            }
            Haptics.success()
        } catch {
            isFavorite = !target
            favoriteCount = max(0, favoriteCount + (target ? -1 : 1))
            actionError = error.localizedDescription
            Haptics.error()
        }
        isUpdatingFavorite = false
    }

    func vote(_ value: Int) async {
        guard requireAuth(), let client else { return }
        let previous = myVote
        isVoting = true
        myVote = value
        do {
            if value > 0 {
                try await client.voteRelease(id: releaseId, vote: value)
            } else {
                try await client.deleteReleaseVote(id: releaseId)
            }
            Haptics.success()
        } catch {
            myVote = previous
            actionError = error.localizedDescription
            Haptics.error()
        }
        isVoting = false
    }

    func toggleWatched(_ episode: Episode) async {
        guard let index = episodes.firstIndex(where: { $0.id == episode.id }) else { return }
        let target = !episodes[index].isWatched
        episodes[index].isWatched = target
        Haptics.selection()

        guard isAuthenticated, let client, let source = selectedSource else { return }
        do {
            if target {
                try await client.markEpisodeWatched(releaseId: releaseId, sourceId: source.id, position: episode.position)
            } else {
                try await client.markEpisodeUnwatched(releaseId: releaseId, sourceId: source.id, position: episode.position)
            }
        } catch {
            if let i = episodes.firstIndex(where: { $0.id == episode.id }) {
                episodes[i].isWatched = !target
            }
            actionError = error.localizedDescription
        }
    }
}
