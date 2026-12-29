import Foundation
import AVFoundation
import Combine
import AnixCore

extension SkipSegment {
    var buttonTitle: String {
        if let title { return title }
        switch kind {
        case .opening: return "Пропустить опенинг"
        case .ending: return "Пропустить эндинг"
        case .other: return "Пропустить"
        }
    }
}

/// Whether «Улучшение» can be switched on for the current stream.
enum EnhancementAvailability: Equatable {
    case available
    case unsupportedDevice
    case qualityTooHigh
}

@MainActor
public final class PlayerController: ObservableObject {
    public let player = AVPlayer()
    public let context: PlayerLaunchContext
    let enhancer: VideoEnhancer

    static let rates: [Float] = [0.25, 0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 2.5, 3]
    /// Faster playback leaves the GPU too little time for each frame.
    static let maximumEnhancedRate: Float = 1.5

    /// Preview frames for the seek bar.
    let storyboard: StoryboardPreview

    private weak var appState: AppState?
    private let resolver: VideoResolverRouter
    private let client: AnixClient

    @Published public private(set) var episodes: [Episode]
    @Published public private(set) var currentEpisodeIndex: Int
    @Published public private(set) var isLoading = true
    @Published public private(set) var failure: PlaybackFailure?
    @Published public private(set) var isPlaying = false
    @Published public private(set) var isBuffering = false
    @Published public private(set) var currentTime: TimeInterval = 0
    @Published public private(set) var duration: TimeInterval = 0
    @Published public private(set) var bufferedTime: TimeInterval = 0
    @Published public private(set) var playbackRate: Float = 1.0
    @Published public private(set) var availableStreams: [ResolvedStream] = []
    @Published public private(set) var selectedStream: ResolvedStream?
    @Published public private(set) var resolverName: String = ""
    @Published public private(set) var skipMarks: SkipMarks?
    @Published private(set) var skipPrompt = SkipPromptTracker()
    @Published private(set) var isEnhancementEnabled = false
    /// `nil` while the original picture is on the screen.
    @Published private(set) var enhancementActivity: VideoEnhancer.Activity?
    /// Short message for the toast.
    @Published var notice: String?
    @Published public private(set) var autoNextCountdown: Int?
    @Published private(set) var isExternalPlaybackActive = false
    /// Width to height ratio of the picture.
    @Published private(set) var videoAspect: CGFloat = 16 / 9
    @Published public var isPiPPossible = false
    @Published public var isPiPActive = false {
        didSet { enhancer.isPiPActive = isPiPActive }
    }

    private var timeObserverToken: Any?
    private var statusObserver: NSKeyValueObservation?
    private var rateObserver: NSKeyValueObservation?
    private var externalPlaybackObserver: NSKeyValueObservation?
    private var bufferObserver: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    private var stallObserver: NSObjectProtocol?
    private var lastSavedAt: Date = .distantPast
    private var isViewingRecorded = false
    private var viewingAttempts = 0
    /// Starts of the segments already skipped in this episode or chosen by the viewer: these are not skipped again.
    private var autoSkippedSegments = Set<TimeInterval>()
    private var lastTickAt: TimeInterval = 0
    private var autoNextTask: Task<Void, Never>?
    private var pendingResumeSeconds: Double
    private var isCleanedUp = false
    /// Changes with every opened episode, so that a late answer for the previous one is dropped.
    private var loadID = 0
    private var recovery = Recovery()
    private var recoveryTask: Task<Void, Never>?
    private var slowLoadingTask: Task<Void, Never>?
    private var pausedSince: Date?
    /// The current video has loaded; before that its clock says nothing.
    private var hasItemStarted = false
    private var itemAutoplays = true
    private var nextLinks: NextLinks?

    /// Silent attempts to bring a broken video back before showing the error.
    private struct Recovery {
        var attempts = 0
        var position: TimeInterval = 0
    }

    private struct NextLinks {
        let index: Int
        let requestedAt: Date
        let task: Task<ResolvedPlayback, Error>
    }

    public var currentEpisode: Episode {
        episodes[currentEpisodeIndex]
    }

    public var hasPreviousEpisode: Bool {
        currentEpisodeIndex > 0
    }

    public var hasNextEpisode: Bool {
        currentEpisodeIndex + 1 < episodes.count
    }

    public init(context: PlayerLaunchContext, appState: AppState) {
        self.context = context
        self.appState = appState
        self.resolver = appState.resolver
        self.client = appState.client
        self.storyboard = StoryboardPreview(client: appState.client)
        self.episodes = context.episodes
        self.currentEpisodeIndex = context.startIndex
        self.pendingResumeSeconds = context.resumeSeconds
        self.enhancer = VideoEnhancer(player: player)

        let settings = appState.settings.player
        let isEnhanced = settings.videoEnhancement && VideoEnhancer.isSupported
        self.isEnhancementEnabled = isEnhanced
        self.playbackRate = min(Float(settings.playbackSpeed), isEnhanced ? Self.maximumEnhancedRate : .infinity)
        enhancer.isEnabled = isEnhanced
        enhancer.onActivityChange = { [weak self] activity in
            self?.enhancementActivity = activity
        }
        enhancer.onFailure = { [weak self] failure in
            self?.handleEnhancementFailure(failure)
        }

        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        installTimeObserver()
        observeRate()
    }

    public func start() {
        Task { [weak self] in
            guard let self else { return }
            await self.loadEpisode(at: self.currentEpisodeIndex, resumeAt: self.pendingResumeSeconds)
        }
    }

    public func loadEpisode(at index: Int, resumeAt: Double = 0) async {
        guard index >= 0 && index < episodes.count else { return }
        cancelAutoNext()
        saveProgress(force: true)

        loadID += 1
        let id = loadID
        player.pause()
        hasItemStarted = false
        itemAutoplays = true
        recoveryTask?.cancel()
        recovery = Recovery()
        currentEpisodeIndex = index
        pendingResumeSeconds = resumeAt
        isLoading = true
        failure = nil
        skipPrompt.reset()
        autoSkippedSegments = []
        isViewingRecorded = false
        viewingAttempts = 0
        availableStreams = []
        selectedStream = nil
        skipMarks = nil
        currentTime = 0
        duration = 0
        bufferedTime = 0
        storyboard.reset()

        let episode = episodes[index]
        do {
            let playback = try await links(forEpisodeAt: index)
            guard isCurrent(id) else { return }
            resolverName = playback.resolverName
            skipMarks = episode.skipMarks ?? playback.skipMarks
            availableStreams = playback.streams
            let preferred = appState?.settings.player.preferredQuality ?? .q720
            guard let stream = playback.bestStream(preferredQuality: preferred) else {
                throw AnixError.resolverError("Не найдено ни одного потока видео")
            }
            playStream(stream, seekTo: resumeAt)
            isLoading = false
            storyboard.load(releaseId: context.release.id, sourceId: context.source.id, position: episode.position)
        } catch {
            guard isCurrent(id) else { return }
            failure = PlaybackFailure(error)
            isLoading = false
        }
    }

    /// Opens the episode again from where it broke off.
    func retry() {
        let index = currentEpisodeIndex
        let position = resumePosition
        Task { [weak self] in
            await self?.loadEpisode(at: index, resumeAt: position)
        }
    }

    /// Until the video has really started, the time to come back to is the one it was opened with.
    private var resumePosition: TimeInterval {
        hasItemStarted && currentTime > 0 ? currentTime : pendingResumeSeconds
    }

    private func isCurrent(_ id: Int) -> Bool {
        !isCleanedUp && id == loadID
    }

    // MARK: - Links

    private func links(forEpisodeAt index: Int) async throws -> ResolvedPlayback {
        let prepared = nextLinks
        nextLinks = nil
        if let prepared {
            if prepared.index == index, Date().timeIntervalSince(prepared.requestedAt) < NextEpisodePreparation.linksLifetime {
                if let playback = try? await prepared.task.value { return playback }
            } else {
                prepared.task.cancel()
            }
        }

        let startedAt = Date()
        do {
            return try await resolver.resolve(rawURL: episodes[index].url)
        } catch {
            // One more silent try, unless the viewer has been waiting for a while already.
            guard PlaybackFailure(error).isTransient, Date().timeIntervalSince(startedAt) < 8 else { throw error }
            try await Task.sleep(nanoseconds: 1_000_000_000)
            return try await resolver.resolve(rawURL: episodes[index].url)
        }
    }

    private func prepareNextEpisode(at seconds: TimeInterval) {
        let index = currentEpisodeIndex + 1
        guard hasNextEpisode, NextEpisodePreparation.isDue(at: seconds, duration: duration, marks: skipMarks) else { return }
        if let nextLinks, nextLinks.index == index,
           Date().timeIntervalSince(nextLinks.requestedAt) < NextEpisodePreparation.linksLifetime { return }
        let url = episodes[index].url
        nextLinks?.task.cancel()
        nextLinks = NextLinks(index: index, requestedAt: Date(), task: Task { [resolver] in
            try await resolver.resolve(rawURL: url)
        })
    }

    // MARK: - Recovery

    /// First asks for fresh links, since the old ones may have expired, then lowers the quality.
    private func handleBrokenVideo(_ error: Error?) {
        let reason = PlaybackFailure(error)
        let position = resumePosition
        // A failure stops the player by itself, so only an older pause was made by the viewer.
        let wasPlaying = hasItemStarted ? pausedSince.map { Date().timeIntervalSince($0) < 2 } ?? true : itemAutoplays
        clearItemObservers()

        // A long enough stretch without trouble makes it a new problem.
        if abs(position - recovery.position) > 60 { recovery.attempts = 0 }
        recovery.position = position
        recovery.attempts += 1
        guard reason.isRecoverable, recovery.attempts <= 2, let broken = selectedStream else {
            showFailure(reason)
            return
        }

        isBuffering = true
        let id = loadID
        let lowersQuality = recovery.attempts == 2
        recoveryTask?.cancel()
        recoveryTask = Task { [weak self] in
            guard let self else { return }
            if !lowersQuality {
                do {
                    let playback = try await self.resolver.resolve(rawURL: self.currentEpisode.url)
                    guard self.isCurrent(id), !Task.isCancelled else { return }
                    if let stream = playback.stream(matching: broken.quality) {
                        self.availableStreams = playback.streams
                        self.playStream(stream, seekTo: position, autoplay: wasPlaying)
                        return
                    }
                } catch {
                    guard self.isCurrent(id), !Task.isCancelled else { return }
                    if PlaybackFailure(error) == .offline {
                        self.showFailure(.offline)
                        return
                    }
                }
            }
            guard let lower = ResolvedPlayback.lowerStream(than: broken.quality, in: self.availableStreams) else {
                self.showFailure(reason)
                return
            }
            self.recovery.attempts = 2
            self.notice = "Качество снижено до \(lower.quality.label)"
            self.playStream(lower, seekTo: position, autoplay: wasPlaying)
        }
    }

    private func showFailure(_ reason: PlaybackFailure) {
        slowLoadingTask?.cancel()
        isBuffering = false
        failure = reason
    }

    private func updateBuffering(_ isWaiting: Bool) {
        isBuffering = isWaiting
        slowLoadingTask?.cancel()
        slowLoadingTask = nil
        guard isWaiting else { return }
        slowLoadingTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 12_000_000_000)
            guard !Task.isCancelled, let self, !self.isCleanedUp, self.failure == nil,
                  self.player.timeControlStatus == .waitingToPlayAtSpecifiedRate else { return }
            self.notice = "Загрузка идёт дольше обычного"
        }
    }

    public func selectStream(_ stream: ResolvedStream) {
        guard stream.id != selectedStream?.id else { return }
        let savedPosition = resumePosition
        recoveryTask?.cancel()
        recovery = Recovery()
        playStream(stream, seekTo: savedPosition)
    }

    private func playStream(_ stream: ResolvedStream, seekTo seconds: Double, autoplay: Bool = true) {
        selectedStream = stream
        pendingResumeSeconds = seconds
        hasItemStarted = false
        itemAutoplays = autoplay
        clearItemObservers()

        let options: [String: Any] = stream.headers.isEmpty
            ? [:]
            : ["AVURLAssetHTTPHeaderFieldsKey": stream.headers]
        let asset = AVURLAsset(url: stream.url, options: options)
        let item = AVPlayerItem(asset: asset)
        item.audioTimePitchAlgorithm = .timeDomain
        player.replaceCurrentItem(with: item)
        enhancer.attach(item: item)

        statusObserver = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            Task { @MainActor [weak self] in
                guard let self, item === self.player.currentItem, self.statusObserver != nil else { return }
                switch item.status {
                case .readyToPlay:
                    let itemDuration = item.duration.seconds
                    if itemDuration.isFinite && itemDuration > 0 {
                        self.duration = itemDuration
                    }
                    let start = self.pendingResumeSeconds
                    self.hasItemStarted = true
                    if start > 1 {
                        self.seek(to: start)
                    }
                    if autoplay {
                        self.player.playImmediately(atRate: self.playbackRate)
                    }
                case .failed:
                    self.handleBrokenVideo(item.error)
                default:
                    break
                }
            }
        }

        bufferObserver = item.observe(\.isPlaybackLikelyToKeepUp, options: [.new]) { [weak self] item, _ in
            Task { @MainActor [weak self] in
                guard let self, item === self.player.currentItem, self.bufferObserver != nil else { return }
                self.updateBuffering(!item.isPlaybackLikelyToKeepUp)
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handlePlaybackEnded()
            }
        }

        stallObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] notification in
            let error = notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
            Task { @MainActor [weak self] in
                guard let self, item === self.player.currentItem, self.stallObserver != nil else { return }
                self.handleBrokenVideo(error)
            }
        }
    }

    public func togglePlayPause() {
        if isPlaying {
            player.pause()
            saveProgress(force: true)
        } else {
            player.playImmediately(atRate: playbackRate)
        }
    }

    public func seek(to seconds: TimeInterval) {
        let clamped = max(0, duration > 0 ? min(seconds, duration) : seconds)
        let cmTime = CMTime(seconds: clamped, preferredTimescale: 600)
        currentTime = clamped
        guard hasItemStarted else {
            pendingResumeSeconds = clamped
            return
        }
        player.seek(to: cmTime, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    /// A place the viewer has chosen: the segment there is watched, not skipped.
    func seekByHand(to seconds: TimeInterval) {
        if let segment = skipMarks?.segment(at: seconds, duration: duration) {
            autoSkippedSegments.insert(segment.range.start)
        }
        seek(to: seconds)
    }

    /// A jump forward stops a second before the end, so that the episode finishes on its own.
    public func seekBy(_ delta: TimeInterval) {
        let target = currentTime + delta
        if delta > 0, duration > 0 {
            seekByHand(to: min(target, max(duration - 1, currentTime)))
        } else {
            seekByHand(to: max(target, 0))
        }
    }

    /// Seconds to jump over an unmarked opening or ending, `nil` when there is nothing to offer now.
    var rewindJump: Int? {
        guard skipPrompt.segment == nil, autoNextCountdown == nil else { return nil }
        return RewindJump.seconds(
            at: currentTime,
            duration: duration,
            marks: skipMarks,
            isChinese: context.release.country == "Китай",
            setting: appState?.settings.player.rewindSeconds ?? PlayerSettings.automaticRewind
        )
    }

    public func setRate(_ rate: Float) {
        playbackRate = rate
        if isPlaying {
            player.rate = rate
        }
        appState?.updateSettings { $0.player.playbackSpeed = Double(rate) }
    }

    func isRateAvailable(_ rate: Float) -> Bool {
        !isEnhancementEnabled || rate <= Self.maximumEnhancedRate
    }

    public func skipActiveSegment() {
        guard let segment = skipPrompt.segment else { return }
        seek(to: segment.range.end)
        skipPrompt.reset()
    }

    // MARK: - Enhancement

    var enhancementAvailability: EnhancementAvailability {
        guard VideoEnhancer.isSupported else { return .unsupportedDevice }
        if let height = selectedStream?.quality.height, height > EnhancementPlan.maximumSourceHeight {
            return .qualityTooHigh
        }
        return .available
    }

    func setEnhancement(_ isEnabled: Bool) {
        guard isEnabled != isEnhancementEnabled, !isEnabled || VideoEnhancer.isSupported else { return }
        isEnhancementEnabled = isEnabled
        enhancer.isEnabled = isEnabled
        if isEnabled, playbackRate > Self.maximumEnhancedRate {
            setRate(Self.maximumEnhancedRate)
        }
        appState?.updateSettings { $0.player.videoEnhancement = isEnabled }
    }

    private func handleEnhancementFailure(_ failure: VideoEnhancer.Failure) {
        setEnhancement(false)
        switch failure {
        case .tooSlow: notice = "Улучшение выключено: устройство не справляется"
        case .renderingError: notice = "Улучшение выключено из-за ошибки"
        case .noFrames: notice = "Улучшение выключено: это видео обработать не получается"
        }
    }

    public func playNext() {
        guard hasNextEpisode else { return }
        let nextIndex = currentEpisodeIndex + 1
        Task { [weak self] in
            await self?.loadEpisode(at: nextIndex, resumeAt: 0)
        }
    }

    public func playPrevious() {
        guard hasPreviousEpisode else { return }
        let prevIndex = currentEpisodeIndex - 1
        Task { [weak self] in
            await self?.loadEpisode(at: prevIndex, resumeAt: 0)
        }
    }

    public func cancelAutoNext() {
        autoNextTask?.cancel()
        autoNextTask = nil
        autoNextCountdown = nil
    }

    public func saveProgress(force: Bool = false) {
        guard let appState, !episodes.isEmpty, currentTime > 2 else { return }
        let now = Date()
        if !force && now.timeIntervalSince(lastSavedAt) < 5 { return }
        lastSavedAt = now

        let episode = currentEpisode
        let entry = WatchProgress(
            releaseId: context.release.id,
            releaseTitle: context.release.displayTitle,
            releaseImage: context.release.image,
            voiceoverId: context.voiceover.id,
            voiceoverName: context.voiceover.name,
            sourceId: context.source.id,
            sourceName: context.source.name,
            episodePosition: episode.position,
            episodeName: episode.displayName,
            seconds: currentTime,
            duration: duration,
            updatedAt: now.timeIntervalSince1970
        )
        appState.saveWatchProgress(entry)
        recordViewing()
    }

    /// Marks the episode as watched and adds it to the account's history once its progress is
    /// first saved: a few seconds in, so an accidental opening leaves no trace. A failed
    /// request is retried with the next save.
    private func recordViewing() {
        guard !isViewingRecorded, viewingAttempts < 3 else { return }
        isViewingRecorded = true
        viewingAttempts += 1
        let index = currentEpisodeIndex
        let releaseId = context.release.id
        let sourceId = context.source.id
        let position = currentEpisode.position
        episodes[index].isWatched = true
        appState?.episodeWatched.send(WatchedEpisode(releaseId: releaseId, sourceId: sourceId, position: position))

        guard let appState, appState.isAuthenticated else { return }
        Task { [weak self, weak appState, client] in
            let isMarked = (try? await client.markEpisodeWatched(releaseId: releaseId, sourceId: sourceId, position: position)) != nil
            let isInHistory = (try? await client.addHistory(releaseId: releaseId, sourceId: sourceId, position: position)) != nil
            if isInHistory { appState?.historyRevision += 1 }
            guard !(isMarked && isInHistory), let self, self.currentEpisodeIndex == index else { return }
            self.isViewingRecorded = false
        }
    }

    public func cleanup() {
        guard !isCleanedUp else { return }
        isCleanedUp = true
        saveProgress(force: true)
        cancelAutoNext()
        recoveryTask?.cancel()
        slowLoadingTask?.cancel()
        nextLinks?.task.cancel()
        nextLinks = nil
        storyboard.reset()
        player.pause()
        clearItemObservers()
        rateObserver?.invalidate()
        rateObserver = nil
        externalPlaybackObserver?.invalidate()
        externalPlaybackObserver = nil
        if let token = timeObserverToken {
            player.removeTimeObserver(token)
            timeObserverToken = nil
        }
        enhancer.attach(item: nil)
        player.replaceCurrentItem(with: nil)
    }

    // MARK: - Private Observers

    private func installTimeObserver() {
        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserverToken = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                self?.onTick(time.seconds)
            }
        }
    }

    private func observeRate() {
        rateObserver = player.observe(\.rate, options: [.new]) { [weak self] player, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isPlaying = player.rate > 0
                if self.isPlaying {
                    self.pausedSince = nil
                } else if self.pausedSince == nil {
                    self.pausedSince = Date()
                }
            }
        }
        externalPlaybackObserver = player.observe(\.isExternalPlaybackActive, options: [.new]) { [weak self] player, _ in
            Task { @MainActor [weak self] in
                self?.isExternalPlaybackActive = player.isExternalPlaybackActive
            }
        }
    }

    private func clearItemObservers() {
        statusObserver?.invalidate()
        statusObserver = nil
        bufferObserver?.invalidate()
        bufferObserver = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        if let stallObserver {
            NotificationCenter.default.removeObserver(stallObserver)
            self.stallObserver = nil
        }
        slowLoadingTask?.cancel()
        slowLoadingTask = nil
    }

    private func onTick(_ seconds: Double) {
        guard seconds.isFinite && seconds >= 0, hasItemStarted else { return }
        currentTime = seconds

        if let item = player.currentItem {
            let itemDur = item.duration.seconds
            if itemDur.isFinite && itemDur > 0 {
                duration = itemDur
            }
            let size = item.presentationSize
            if size.width > 0, size.height > 0, abs(size.width / size.height - videoAspect) > 0.01 {
                videoAspect = size.width / size.height
            }
            if let range = item.loadedTimeRanges.last?.timeRangeValue {
                let end = range.start.seconds + range.duration.seconds
                if end.isFinite { bufferedTime = end }
            }
        }

        updateSkipPrompt(at: seconds)
        prepareNextEpisode(at: seconds)

        saveProgress(force: false)
    }

    private func updateSkipPrompt(at seconds: TimeInterval) {
        let now = ProcessInfo.processInfo.systemUptime
        let played = isPlaying ? min(now - lastTickAt, 1) : 0
        lastTickAt = now

        let segment = skipMarks?.segment(at: seconds, duration: duration)
        if let segment, segment.isSkippedAutomatically(appState?.settings.player ?? PlayerSettings()),
           autoSkippedSegments.insert(segment.range.start).inserted {
            seek(to: segment.range.end)
            skipPrompt.reset()
        } else if segment != nil || skipPrompt.segment != nil {
            skipPrompt.update(segment: segment, played: played)
        }
    }

    private func handlePlaybackEnded() {
        viewingAttempts = 0
        recordViewing()
        guard hasNextEpisode, (appState?.settings.player.autoPlayNext ?? true) else { return }
        cancelAutoNext()
        autoNextTask = Task { [weak self] in
            for remaining in stride(from: 5, through: 1, by: -1) {
                guard !Task.isCancelled else { return }
                self?.autoNextCountdown = remaining
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
            guard !Task.isCancelled else { return }
            self?.autoNextCountdown = nil
            self?.playNext()
        }
    }

    deinit {
        for observer in [endObserver, stallObserver].compactMap({ $0 }) {
            NotificationCenter.default.removeObserver(observer)
        }
    }
}
