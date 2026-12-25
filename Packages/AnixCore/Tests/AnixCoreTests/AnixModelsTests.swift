import XCTest
@testable import AnixCore

final class AnixModelsTests: XCTestCase {
    /// Cards redraw only when the release stops being equal to the previous one.
    func testReleaseWithAnotherListIsNotEqual() throws {
        let release = try JSONDecoder().decode(Release.self, from: Data(#"{"id": 7, "profile_list_status": 3}"#.utf8))
        XCTAssertEqual(release.bookmarkType, .completed)

        var moved = release
        XCTAssertEqual(moved, release)
        moved.profileListStatus = BookmarkType.watching.rawValue
        XCTAssertNotEqual(moved, release)
        XCTAssertEqual(moved.bookmarkType, .watching)
        XCTAssertEqual(moved.hashValue, release.hashValue)
    }

    func testNotificationListsMatchBookmarkLists() {
        let lists = NotificationListStatus.allCases.filter { $0 != .favorite }
        XCTAssertEqual(lists.map { BookmarkType(rawValue: $0.rawValue)?.title }, lists.map(\.title))
        XCTAssertNil(BookmarkType(rawValue: NotificationListStatus.favorite.rawValue))
    }

    private let decoder = JSONDecoder()

    func testDecodeReleaseWithObjectCategoryAndStatus() throws {
        let json = """
        {
          "code": 0,
          "release": {
            "id": 12345,
            "title_ru": "Провожающая в последний путь Фрирен",
            "title_original": "Sousou no Frieren",
            "genres": "Приключения, Драма, Фэнтези",
            "year": 2023,
            "grade": 4.92,
            "vote_count": 15000,
            "episodes_released": 28,
            "episodes_total": 28,
            "is_favorite": true,
            "profile_list_status": 3,
            "status": { "id": 1, "name": "Вышел" },
            "category": { "id": 1, "name": "Сериал" },
            "screenshot_images": ["https://s.anixmirai.com/screenshots/1.jpg"]
          }
        }
        """.data(using: .utf8)!

        let res = try decoder.decode(ReleaseResponse.self, from: json)
        let release = try XCTUnwrap(res.release)
        XCTAssertEqual(release.id, 12345)
        XCTAssertEqual(release.displayTitle, "Провожающая в последний путь Фрирен")
        XCTAssertEqual(release.year, "2023")
        XCTAssertEqual(release.grade, 4.92, accuracy: 0.001)
        XCTAssertEqual(release.status?.kind, .finished)
        XCTAssertEqual(release.category?.kind, .series)
        XCTAssertEqual(release.bookmarkType, .completed)
        XCTAssertEqual(release.genreList, ["Приключения", "Драма", "Фэнтези"])
        XCTAssertEqual(release.episodesProgressText, "28 / 28 эп.")
    }

    func testDecodeReleaseWithIntCategoryAndMissingFields() throws {
        let json = """
        {
          "id": 77,
          "title_ru": "Тестовый фильм",
          "category": 2,
          "status": 3,
          "episodes_total": null,
          "genres": null,
          "grade": "4.5"
        }
        """.data(using: .utf8)!

        let release = try decoder.decode(Release.self, from: json)
        XCTAssertEqual(release.id, 77)
        XCTAssertEqual(release.category?.kind, .movie)
        XCTAssertEqual(release.status?.kind, .announced)
        XCTAssertNil(release.episodesTotal)
        XCTAssertEqual(release.grade, 4.5, accuracy: 0.001)
        XCTAssertEqual(release.genreList, [])
    }

    func testDecodeSearchV2AndV1() throws {
        let v2 = """
        {
          "code": 0,
          "related": { "id": 5, "name_ru": "Наруто", "release_count": 4 },
          "releases": [{ "id": 1, "title_ru": "Наруто" }]
        }
        """.data(using: .utf8)!
        let r2 = try decoder.decode(ReleaseSearchResponse.self, from: v2)
        XCTAssertEqual(r2.related?.displayName, "Наруто")
        XCTAssertEqual(r2.releases.count, 1)

        let v1 = """
        {
          "code": 0,
          "content": [{ "id": 2, "title_ru": "Блич" }],
          "total_count": 1,
          "total_page_count": 1,
          "current_page": 0
        }
        """.data(using: .utf8)!
        let r1 = try decoder.decode(ReleaseSearchResponse.self, from: v1)
        XCTAssertNil(r1.related)
        XCTAssertEqual(r1.releases.first?.titleRu, "Блич")
        XCTAssertFalse(r1.hasMorePages)
    }

    func testDecodeEpisodeAndVoiceoversAndSchedule() throws {
        let epJSON = """
        {
          "code": 0,
          "episodes": [
            {
              "position": 1,
              "name": "1 серия",
              "url": "https://kodik.info/seria/1/abc/720p",
              "iframe": true,
              "is_filler": false,
              "is_watched": true,
              "release_id": 100,
              "source_id": 200
            }
          ]
        }
        """.data(using: .utf8)!
        let epRes = try decoder.decode(EpisodesResponse.self, from: epJSON)
        XCTAssertEqual(epRes.episodes.count, 1)
        XCTAssertEqual(epRes.episodes[0].id, "100-200-1")
        XCTAssertTrue(epRes.episodes[0].isWatched)

        let schedJSON = """
        {
          "code": 0,
          "monday": [{ "id": 10, "title_ru": "Пн релиз" }],
          "tuesday": [],
          "wednesday": [],
          "thursday": [],
          "friday": [],
          "saturday": [],
          "sunday": []
        }
        """.data(using: .utf8)!
        let sched = try decoder.decode(ScheduleResponse.self, from: schedJSON)
        XCTAssertEqual(sched.releases(for: 0).first?.id, 10)
        XCTAssertTrue(sched.releases(for: 1).isEmpty)
    }

    func testInterestingTargetReleaseIdExtraction() {
        let direct = InterestingItem(id: 1, action: "54321")
        XCTAssertEqual(direct.targetReleaseId, 54321)
        let urlAction = InterestingItem(id: 2, action: "anixart://release/9876")
        XCTAssertEqual(urlAction.targetReleaseId, 9876)
    }

    func testCardFactsTextAndPresetTabs() {
        let r1 = Release(id: 1, titleRu: "A", grade: 4.8, episodesReleased: 29, episodesTotal: 52)
        XCTAssertEqual(r1.cardFactsText, "29 из 52 эп. · 4.8 ★")

        let r2 = Release(id: 2, titleRu: "B", grade: 0, episodesReleased: 184, episodesTotal: 202)
        XCTAssertEqual(r2.cardFactsText, "184 из 202 эп.")

        let r3 = Release(id: 3, titleRu: "C", grade: 2.7, episodesReleased: 12, episodesTotal: nil)
        XCTAssertEqual(r3.cardFactsText, "12 эп. · 2.7 ★")

        XCTAssertEqual(CatalogPresetTab.allCases.map(\.title), ["Последнее", "Онгоинги", "Анонсы", "Завершённые", "Фильмы", "Все релизы"])
        XCTAssertEqual(CatalogPresetTab.ongoing.defaultFilter.statusId, ReleaseStatusKind.airing.rawValue)
        XCTAssertEqual(CatalogPresetTab.movies.defaultFilter.categoryId, ReleaseCategoryKind.movie.rawValue)

        XCTAssertEqual(PopularPresetTab.allCases.map(\.title), ["Онгоинги", "Завершённые", "Фильмы", "OVA"])
        XCTAssertEqual(PopularPresetTab.ova.defaultFilter.categoryId, ReleaseCategoryKind.ova.rawValue)
        XCTAssertEqual(PopularPresetTab.finished.defaultFilter.sort, .popularDesc)
    }

    func testProfileInfoAndLoginInfoDecoding() throws {
        let infoJSON = """
        {
          "code": 0,
          "channel_id": 99123,
          "privilege_level": 2,
          "rating_score": 450,
          "is_sponsor": true,
          "is_banned": false,
          "is_perm_banned": false
        }
        """.data(using: .utf8)!
        let info = try decoder.decode(ProfileInfoResponse.self, from: infoJSON)
        XCTAssertEqual(info.code, 0)
        XCTAssertEqual(info.channelId, 99123)
        XCTAssertEqual(info.privilegeLevel, 2)
        XCTAssertEqual(info.ratingScore, 450)
        XCTAssertTrue(info.isSponsor)
        XCTAssertFalse(info.isBanned)
        XCTAssertFalse(info.isPermBanned)

        let noChannelJSON = """
        {
          "code": 0,
          "channel_id": null
        }
        """.data(using: .utf8)!
        let noChannel = try decoder.decode(ProfileInfoResponse.self, from: noChannelJSON)
        XCTAssertNil(noChannel.channelId)

        let loginInfoJSON = """
        {
          "code": 0,
          "login": "my_real_login",
          "avatar": "https://example.com/a.jpg",
          "is_change_avaliable": true
        }
        """.data(using: .utf8)!
        let loginInfo = try decoder.decode(ProfileLoginInfoResponse.self, from: loginInfoJSON)
        XCTAssertEqual(loginInfo.code, 0)
        XCTAssertEqual(loginInfo.login, "my_real_login")
        XCTAssertEqual(loginInfo.avatar, "https://example.com/a.jpg")
        XCTAssertTrue(loginInfo.isChangeAvailable)
    }

    func testProfileResponseIsMyProfileFlag() throws {
        let ownJSON = """
        {
          "code": 0,
          "is_my_profile": true,
          "profile": {
            "id": 123456,
            "login": "me"
          }
        }
        """.data(using: .utf8)!
        let own = try decoder.decode(ProfileResponse.self, from: ownJSON)
        XCTAssertTrue(own.isMyProfile)
        XCTAssertEqual(own.profile.id, 123456)

        let strangerJSON = """
        {
          "code": 0,
          "is_my_profile": false,
          "profile": {
            "id": 481290,
            "login": "sadykov ildiz-2006"
          }
        }
        """.data(using: .utf8)!
        let stranger = try decoder.decode(ProfileResponse.self, from: strangerJSON)
        XCTAssertFalse(stranger.isMyProfile)
        XCTAssertEqual(stranger.profile.id, 481290)
    }
}
