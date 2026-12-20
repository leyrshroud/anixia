import Foundation

public struct PersistedState: Codable, Equatable, Sendable {
    public var settings: AppSettings
    public var watchProgress: [WatchProgress]
    public var selections: [String: EpisodeSelection]
    public var cachedProfile: Profile?

    public init(
        settings: AppSettings = AppSettings(),
        watchProgress: [WatchProgress] = [],
        selections: [String: EpisodeSelection] = [:],
        cachedProfile: Profile? = nil
    ) {
        self.settings = settings
        self.watchProgress = watchProgress
        self.selections = selections
        self.cachedProfile = cachedProfile
    }
}

public final class LocalStore: @unchecked Sendable {
    private let fileURL: URL?
    private let maxProgressEntries = 100
    private let maxSearchHistory = 20
    private let lock = NSLock()
    private var state: PersistedState
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(directoryURL: URL? = nil) {
        if let directoryURL {
            try? FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
            self.fileURL = directoryURL.appendingPathComponent("anixia_state.json")
        } else {
            self.fileURL = nil
        }
        self.state = PersistedState()
        encoder.outputFormatting = [.sortedKeys]
        if let fileURL, let data = try? Data(contentsOf: fileURL),
           let loaded = try? decoder.decode(PersistedState.self, from: data) {
            self.state = loaded
        }
    }

    public static func defaultDirectoryURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("Anixia", isDirectory: true)
    }

    private func persistLocked() {
        guard let fileURL, let data = try? encoder.encode(state) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    public func snapshot() -> PersistedState {
        lock.lock()
        defer { lock.unlock() }
        return state
    }

    public func loadSettings() -> AppSettings {
        lock.lock()
        defer { lock.unlock() }
        return state.settings
    }

    public func saveSettings(_ settings: AppSettings) {
        lock.lock()
        defer { lock.unlock() }
        state.settings = settings
        persistLocked()
    }

    public func loadProgress() -> [WatchProgress] {
        lock.lock()
        defer { lock.unlock() }
        return state.watchProgress
    }

    public func upsertProgress(_ entry: WatchProgress) -> [WatchProgress] {
        lock.lock()
        defer { lock.unlock() }
        state.watchProgress.removeAll { $0.releaseId == entry.releaseId }
        state.watchProgress.insert(entry, at: 0)
        state.watchProgress.sort { $0.updatedAt > $1.updatedAt }
        if state.watchProgress.count > maxProgressEntries {
            state.watchProgress = Array(state.watchProgress.prefix(maxProgressEntries))
        }
        persistLocked()
        return state.watchProgress
    }

    public func clearProgress() {
        lock.lock()
        defer { lock.unlock() }
        state.watchProgress.removeAll()
        persistLocked()
    }

    public func selection(for releaseId: Int) -> EpisodeSelection? {
        lock.lock()
        defer { lock.unlock() }
        return state.selections[String(releaseId)]
    }

    public func saveSelection(_ selection: EpisodeSelection, for releaseId: Int) {
        lock.lock()
        defer { lock.unlock() }
        state.selections[String(releaseId)] = selection
        persistLocked()
    }

    public func clearSelections() {
        lock.lock()
        defer { lock.unlock() }
        state.selections.removeAll()
        persistLocked()
    }

    public var selectionsCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return state.selections.count
    }

    public func addSearchQuery(_ query: String) -> [String] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return loadSettings().searchHistory }
        lock.lock()
        defer { lock.unlock() }
        state.settings.searchHistory.removeAll { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
        state.settings.searchHistory.insert(trimmed, at: 0)
        if state.settings.searchHistory.count > maxSearchHistory {
            state.settings.searchHistory = Array(state.settings.searchHistory.prefix(maxSearchHistory))
        }
        persistLocked()
        return state.settings.searchHistory
    }

    public func clearSearchHistory() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        state.settings.searchHistory.removeAll()
        persistLocked()
        return []
    }

    public func cachedProfile() -> Profile? {
        lock.lock()
        defer { lock.unlock() }
        return state.cachedProfile
    }

    public func saveCachedProfile(_ profile: Profile?) {
        lock.lock()
        defer { lock.unlock() }
        state.cachedProfile = profile
        persistLocked()
    }
}
