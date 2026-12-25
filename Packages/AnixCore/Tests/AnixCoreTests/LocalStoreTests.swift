import XCTest
@testable import AnixCore

final class LocalStoreTests: XCTestCase {
    func testProgressOrderingDeduplicationAndPersistence() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("anixcore-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = LocalStore(directoryURL: tempDir)
        let p1 = WatchProgress(
            releaseId: 1, releaseTitle: "A", releaseImage: "",
            voiceoverId: 10, voiceoverName: "V1", sourceId: 100, sourceName: "S1",
            episodePosition: 1, episodeName: "1", seconds: 60, duration: 1200, updatedAt: 100
        )
        let p2 = WatchProgress(
            releaseId: 2, releaseTitle: "B", releaseImage: "",
            voiceoverId: 10, voiceoverName: "V1", sourceId: 100, sourceName: "S1",
            episodePosition: 2, episodeName: "2", seconds: 300, duration: 1200, updatedAt: 200
        )
        let p1Updated = WatchProgress(
            releaseId: 1, releaseTitle: "A", releaseImage: "",
            voiceoverId: 10, voiceoverName: "V1", sourceId: 100, sourceName: "S1",
            episodePosition: 2, episodeName: "2", seconds: 500, duration: 1200, updatedAt: 300
        )

        _ = store.upsertProgress(p1)
        _ = store.upsertProgress(p2)
        let list = store.upsertProgress(p1Updated)
        XCTAssertEqual(list.count, 2)
        XCTAssertEqual(list.first?.releaseId, 1)
        XCTAssertEqual(list.first?.seconds, 500)

        let reloaded = LocalStore(directoryURL: tempDir)
        XCTAssertEqual(reloaded.loadProgress().first?.episodePosition, 2)
    }

    private func entry(_ releaseId: Int, at updatedAt: TimeInterval) -> WatchProgress {
        WatchProgress(
            releaseId: releaseId, releaseTitle: "T\(releaseId)", releaseImage: "",
            voiceoverId: 10, voiceoverName: "V1", sourceId: 100, sourceName: "S1",
            episodePosition: 1, episodeName: "1", seconds: 60, duration: 1200, updatedAt: updatedAt
        )
    }

    func testRemovingTheLastWatchedReleaseHidesContinueWatchingAcrossLaunches() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("anixcore-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = LocalStore(directoryURL: tempDir)
        _ = store.upsertProgress(entry(1, at: 100.25))
        _ = store.upsertProgress(entry(2, at: 200.123456789))
        XCTAssertEqual(store.continueWatchingProgress()?.releaseId, 2)

        XCTAssertEqual(store.removeProgress(releaseId: 2).map(\.releaseId), [1])
        XCTAssertNil(store.continueWatchingProgress())

        let relaunched = LocalStore(directoryURL: tempDir)
        XCTAssertEqual(relaunched.loadProgress().map(\.releaseId), [1])
        XCTAssertNil(relaunched.continueWatchingProgress())

        _ = relaunched.upsertProgress(entry(2, at: 300))
        XCTAssertEqual(relaunched.continueWatchingProgress()?.releaseId, 2)
    }

    func testRemovingAnOlderReleaseKeepsContinueWatching() {
        let store = LocalStore()
        _ = store.upsertProgress(entry(1, at: 100))
        _ = store.upsertProgress(entry(2, at: 200))
        XCTAssertEqual(store.removeProgress(releaseId: 1).map(\.releaseId), [2])
        XCTAssertEqual(store.removeProgress(releaseId: 99).map(\.releaseId), [2])
        XCTAssertEqual(store.continueWatchingProgress()?.releaseId, 2)
    }

    func testHiddenContinueWatchingStaysHiddenUntilTheNextViewing() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("anixcore-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = LocalStore(directoryURL: tempDir)
        _ = store.upsertProgress(entry(1, at: 1_766_000_000.123456))
        store.hideContinueWatching()
        XCTAssertNil(store.continueWatchingProgress())

        let relaunched = LocalStore(directoryURL: tempDir)
        XCTAssertNil(relaunched.continueWatchingProgress())
        XCTAssertEqual(relaunched.loadProgress().count, 1)
        _ = relaunched.upsertProgress(entry(1, at: 1_766_000_010))
        XCTAssertEqual(relaunched.continueWatchingProgress()?.releaseId, 1)
    }

    func testStateSavedByAnOlderVersionStillLoads() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("anixcore-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        _ = LocalStore(directoryURL: tempDir).upsertProgress(entry(1, at: 100))
        let file = tempDir.appendingPathComponent("anixia_state.json")
        XCTAssertFalse(try String(contentsOf: file, encoding: .utf8).contains("continueWatchingHiddenUntil"))
        XCTAssertEqual(LocalStore(directoryURL: tempDir).continueWatchingProgress()?.releaseId, 1)
    }

    func testSearchHistoryAndSettingsPersistence() {
        let store = LocalStore()
        _ = store.addSearchQuery("Наруто")
        _ = store.addSearchQuery("Фрирен")
        let history = store.addSearchQuery("наруто")
        XCTAssertEqual(history, ["наруто", "Фрирен"])

        var settings = store.loadSettings()
        settings.theme = .amoled
        settings.player.preferredQuality = .q1080
        store.saveSettings(settings)
        XCTAssertEqual(store.loadSettings().theme, .amoled)
        XCTAssertEqual(store.loadSettings().player.preferredQuality, .q1080)
        XCTAssertEqual(store.clearSearchHistory(), [])
    }

    func testSelectionMemory() {
        let store = LocalStore()
        store.saveSelection(EpisodeSelection(voiceoverId: 5, sourceId: 99), for: 777)
        XCTAssertEqual(store.selection(for: 777), EpisodeSelection(voiceoverId: 5, sourceId: 99))
        XCTAssertNil(store.selection(for: 888))
    }
}
