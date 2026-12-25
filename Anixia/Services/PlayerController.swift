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

    private weak var appState: AppState?
    private let resolver: VideoResolverRouter
    private let client: AnixClient

    @Published public private(set) var episodes: [Episode]
    @Published public private(set) var currentEpisodeIndex: Int
    @Published public private(set) var isLoading = true
    @Published public private(set) var errorMessage: String?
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
    private var lastSavedAt: Date = .distantPast
    private var isViewingRecorded = false
    private var viewingAttempts = 0
    /// Starts of the segments already skipped in this episode: a manual rewind must not trigger them again.
    private var autoSkippedSegments = Set<TimeInterval>()
    private var lastTickAt: TimeInterval = 0
    private var autoNextTask: Task<Void, Never>?
    private var pendingResumeSeconds: Double
    private var isCleanedUp = false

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

        currentEpisodeIndex = index
        pendingResumeSeconds = resumeAt
        isLoading = true
        errorMessage = nil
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

        let episode = episodes[index]
        do {
            let playback = try await resolver.resolve(rawURL: episode.url)
            guard !isCleanedUp else { return }
            resolverName = playback.resolverName
            skipMarks = episode.skipMarks ?? playback.skipMarks
            availableStreams = playback.streams
            let preferred = appState?.settings.player.preferredQuality ?? .q720
            guard let stream = playback.bestStream(preferredQuality: preferred) else {
                throw AnixError.resolverError("Не найдено ни одного потока видео")
            }
            playStream(stream, seekTo: resumeAt)
            isLoading = false
        } catch {
            guard !isCleanedUp else { return }
            errorMessage = error.localizedDescription
            isLoading = false
        }
    }

    public func selectStream(_ stream: ResolvedStream) {
        guard stream.id != selectedStream?.id else { return }
        let savedPosition = currentTime
        playStream(stream, seekTo: savedPosition)
    }

    private func playStream(_ stream: ResolvedStream, seekTo seconds: Double) {
        selectedStream = stream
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
                guard let self else { return }
                switch item.status {
                case .readyToPlay:
                    let itemDuration = item.duration.seconds
                    if itemDuration.isFinite && itemDuration > 0 {
                        self.duration = itemDuration
                    }
                    if seconds > 1 {
                        self.seek(to: seconds)
                    }
                    self.player.playImmediately(atRate: self.playbackRate)
                case .failed:
                    self.errorMessage = item.error?.localizedDescription ?? "Не удалось воспроизвести видео"
                    self.isBuffering = false
                default:
                    break
                }
            }
        }

        bufferObserver = item.observe(\.isPlaybackLikelyToKeepUp, options: [.new]) { [weak self] item, _ in
            Task { @MainActor [weak self] in
                self?.isBuffering = !item.isPlaybackLikelyToKeepUp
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
        player.seek(to: cmTime, toleranceBefore: .zero, toleranceAfter: .zero)
        currentTime = clamped
    }

    public func seekBy(_ delta: TimeInterval) {
        seek(to: currentTime + delta)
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
                self?.isPlaying = player.rate > 0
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
    }

    private func onTick(_ seconds: Double) {
        guard seconds.isFinite && seconds >= 0 else { return }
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

        saveProgress(force: false)
    }

    private func updateSkipPrompt(at seconds: TimeInterval) {
        let now = ProcessInfo.processInfo.systemUptime
        let played = isPlaying ? min(now - lastTickAt, 1) : 0
        lastTickAt = now

        let segment = skipMarks?.segment(at: seconds, duration: duration)
        if let segment, shouldAutoSkip(segment.kind), autoSkippedSegments.insert(segment.range.start).inserted {
            seek(to: segment.range.end)
            skipPrompt.reset()
        } else if segment != nil || skipPrompt.segment != nil {
            skipPrompt.update(segment: segment, played: played)
        }
    }

    private func shouldAutoSkip(_ kind: SkipSegmentKind) -> Bool {
        guard let settings = appState?.settings.player else { return false }
        switch kind {
        case .opening: return settings.autoSkipOpening
        case .ending: return settings.autoSkipEnding
        case .other: return false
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
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
    }
}
