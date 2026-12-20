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
