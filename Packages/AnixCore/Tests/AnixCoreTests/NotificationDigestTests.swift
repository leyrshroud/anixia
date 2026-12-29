import XCTest
@testable import AnixCore

final class NotificationDigestTests: XCTestCase {
    private func item(_ id: Int, _ time: Int, type: String = "episode", isNew: Bool = true) -> AppNotificationItem {
        AppNotificationItem(id: id, type: type, timestamp: time, isNew: isNew)
    }

    func testAnnouncesEachNewItemOnceAndOldestFirst() {
        var digest = NotificationDigest(profileId: 1, known: [item(2, 10_000), item(1, 9_000)])
        XCTAssertTrue(digest.takeNew(from: [item(2, 10_000), item(1, 9_000)]).isEmpty)
        let list = [item(4, 12_000), item(3, 11_000), item(2, 10_000)]
        XCTAssertEqual(digest.takeNew(from: list).map(\.id), [3, 4])
        XCTAssertTrue(digest.takeNew(from: list).isEmpty)
    }

    func testSkipsReadItems() {
        var digest = NotificationDigest(profileId: 1, known: [])
        XCTAssertEqual(digest.takeNew(from: [item(2, 20_000, isNew: false), item(1, 19_000)]).map(\.id), [1])
    }

    func testSkipsOldItemsThatMovedUpAfterDeletion() {
        var digest = NotificationDigest(profileId: 1, known: [item(9, 100_000)])
        XCTAssertTrue(digest.takeNew(from: [item(5, 50_000)]).isEmpty)
    }

    func testAcceptsSlightlyLateItemAndSameIdOfAnotherKind() {
        var digest = NotificationDigest(profileId: 1, known: [item(9, 100_000)])
        let fresh = digest.takeNew(from: [item(9, 100_000), item(9, 99_000, type: "friend"), item(8, 99_500)])
        XCTAssertEqual(fresh.map(\.type), ["friend", "episode"])
    }

    func testSurvivesSavingAndEmptyBell() throws {
        var digest = NotificationDigest(profileId: 7, known: [])
        XCTAssertEqual(digest.takeNew(from: [item(1, 5_000)]).count, 1)
        XCTAssertTrue(digest.takeNew(from: []).isEmpty)
        var restored = try JSONDecoder().decode(NotificationDigest.self, from: JSONEncoder().encode(digest))
        XCTAssertEqual(restored, digest)
        XCTAssertTrue(restored.takeNew(from: [item(1, 5_000)]).isEmpty)
    }

    /// The real client and every kind of notification the server sends.
    func testAnnouncesEveryKindFromServerAnswer() async throws {
        let body = #"""
        {"code": 0, "total_count": 5, "total_page_count": 1, "current_page": 0, "content": [
          {"@id": 1, "id": 7, "type": "episode", "timestamp": 1798000500, "is_new": true, "is_pushed": false,
           "episode": {"@id": 2, "name": "", "position": 12, "release": {"id": 5, "title_ru": "Синяя шкатулка", "image": ""},
                       "source": {"name": "Kodik", "type": {"name": "AniLibria"}}}},
          {"id": 7, "type": "friend", "timestamp": 1798000400, "is_new": true, "status": "none", "by_profile": {"id": 9, "login": "kate"}},
          {"id": 8, "type": "relatedRelease", "timestamp": 1798000300, "is_new": true, "release": {"id": 6, "title_ru": "Ао Аси 3"}},
          {"id": 9, "type": "article", "timestamp": 1798000200, "is_new": true, "article": {"id": 3, "title": "Новости", "channel": {"title": "Блог"}}},
          {"id": 10, "type": "somethingNew", "timestamp": 1798000100, "is_new": true}
        ]}
        """#.data(using: .utf8)!
        let client = AnixClient(token: "tok", transport: MockHTTPTransport { HTTPResponse(statusCode: 200, url: $0.url, body: body) })
        let page = try await client.notifications()
        var digest = NotificationDigest(profileId: 1, known: [])
        let fresh = digest.takeNew(from: page.content)
        XCTAssertEqual(fresh.map(\.type), ["somethingNew", "article", "relatedRelease", "friend", "episode"])
        XCTAssertEqual(fresh.last?.message, "Вышла 12 серия · AniLibria")
        XCTAssertTrue(fresh.allSatisfy { !$0.title.isEmpty })
        XCTAssertEqual(fresh.compactMap(\.releaseId), [6, 5])
    }
}
