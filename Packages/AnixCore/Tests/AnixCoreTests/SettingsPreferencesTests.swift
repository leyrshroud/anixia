import XCTest
@testable import AnixCore

final class SettingsPreferencesTests: XCTestCase {
    func testNotificationPreferencesDecoding() throws {
        let json = """
        {
          "code": 0,
          "profileStatusNotificationPreferences": [
            {"status": "STATUS_WATCHING"},
            {"status": "FAVORITE_STATUS"},
            {"status": "STATUS_WATCHING"},
            {"status": "SOMETHING_NEW"}
          ],
          "profileTypeNotificationPreferences": [
            {"type": {"id": 12, "name": "AniLibria", "workers": "Ancord"}},
            {"type": null}
          ],
          "is_release_type_notifications_enabled": true,
          "is_episode_notifications_enabled": true,
          "is_first_episode_notification_enabled": 1,
          "is_related_release_notifications_enabled": false,
          "is_report_process_notifications_enabled": true,
          "is_comment_notifications_enabled": false,
          "is_my_collection_comment_notifications_enabled": true,
          "is_article_notifications_enabled": true,
          "is_my_article_comment_notifications_enabled": false
        }
        """.data(using: .utf8)!

        let prefs = try JSONDecoder().decode(NotificationPreferences.self, from: json)
        XCTAssertEqual(prefs.listStatuses, [.favorite, .watching])
        XCTAssertEqual(prefs.voiceovers.map(\.id), [12])
        XCTAssertEqual(prefs.voiceovers.first?.name, "AniLibria")
        XCTAssertTrue(prefs.isOn(.selectedReleases))
        XCTAssertTrue(prefs.isOn(.firstEpisode))
        XCTAssertFalse(prefs.isOn(.relatedRelease))
        XCTAssertFalse(prefs.isOn(.comment))
        XCTAssertFalse(prefs.isOn(.myArticleComment))

        var edited = prefs
        edited.set(.comment, true)
        XCTAssertTrue(edited.isOn(.comment))
    }

    func testNotificationToggleAndStatusRequests() async throws {
        let mock = MockHTTPTransport { req in
            HTTPResponse(statusCode: 200, url: req.url, body: Data(#"{"code": 0}"#.utf8))
        }
        let client = AnixClient(token: "tok", transport: mock)

        try await client.toggleNotificationPreference(.myCollectionComment)
        var req = try XCTUnwrap(mock.lastRequest)
        XCTAssertEqual(req.method, "GET")
        XCTAssertEqual(req.url.path, "/profile/preference/notification/my/collection/comment/edit")

        try await client.updateNotificationListStatuses([.watching, .holdOn])
        req = try XCTUnwrap(mock.lastRequest)
        XCTAssertEqual(req.method, "POST")
        XCTAssertEqual(req.url.path, "/profile/preference/notification/status/edit")
        let body = try XCTUnwrap(req.body)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: [Int]])
        XCTAssertEqual(object["profileStatusNotificationPreferences"], [1, 4])
    }

    func testVoiceoverCatalogGroupsAndSearch() async throws {
        let mock = MockHTTPTransport { req in
            let json = #"""
            {"code": 0, "popular_type_ids": [2, 9, 777], "types": [
              {"id": 9, "name": "AnimeVost", "icon": "https://example.com/a.jpg"},
              {"id": 5, "name": "юмитеру"},
              {"id": 2, "name": "AniLibria"},
              {"id": 4, "name": "Субтитры | AniLibria", "is_sub": true},
              {"id": 3, "name": "2x2"}
            ]}
            """#
            return HTTPResponse(statusCode: 200, url: req.url, body: Data(json.utf8))
        }
        let catalog = try await AnixClient(token: "tok", transport: mock).allVoiceovers()
        XCTAssertEqual(try XCTUnwrap(mock.lastRequest).url.path, "/type/all")
        XCTAssertEqual(catalog.voiceovers.count, 5)

        let all = catalog.groups(excluding: [])
        XCTAssertEqual(all.popular.map(\.id), [2, 9])
        XCTAssertEqual(Set(all.other.map(\.id)), [3, 4, 5])
        XCTAssertEqual(all.other.first?.id, 3)

        let rest = catalog.groups(excluding: [2, 3])
        XCTAssertEqual(rest.popular.map(\.id), [9])
        XCTAssertEqual(Set(rest.other.map(\.id)), [4, 5])

        XCTAssertEqual(Set(catalog.matching("anilib").map(\.id)), [2, 4])
        XCTAssertEqual(catalog.matching("ЮМИ").map(\.id), [5])
        XCTAssertTrue(catalog.matching("нет такой").isEmpty)
    }

    func testBookmarkExportSendsListsAndDecodesReleases() async throws {
        let mock = MockHTTPTransport { req in
            let json = #"{"code": 0, "releases": [{"id": 5, "title_ru": "Тест", "profile_list_status": 3}]}"#
            return HTTPResponse(statusCode: 200, url: req.url, body: Data(json.utf8))
        }
        let client = AnixClient(token: "tok", transport: mock)
        let releases = try await client.exportBookmarks(lists: [.watching, .completed])
        XCTAssertEqual(releases.map(\.id), [5])

        let req = try XCTUnwrap(mock.lastRequest)
        XCTAssertEqual(req.url.path, "/export/bookmarks")
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: req.body ?? Data()) as? [String: [Int]])
        XCTAssertEqual(object["bookmarksExportProfileLists"], [1, 3])
    }

    func testOldPlayerSettingsKeepValuesAndGainDefaults() throws {
        let legacy = """
        {"theme": "dark", "player": {"preferredQuality": 1080, "autoPlayNext": false,
         "autoSkipOpening": true, "skipForwardSeconds": 15, "playbackSpeed": 1.5, "rememberSelection": false}}
        """.data(using: .utf8)!
        let settings = try JSONDecoder().decode(AppSettings.self, from: legacy)
        XCTAssertEqual(settings.player.preferredQuality, .q1080)
        XCTAssertFalse(settings.player.autoPlayNext)
        XCTAssertTrue(settings.player.autoSkipOpening)
        XCTAssertEqual(settings.player.skipForwardSeconds, 15)
        XCTAssertEqual(settings.player.playbackSpeed, 1.5)
        XCTAssertEqual(settings.player.rewindSeconds, PlayerSettings.automaticRewind)
        XCTAssertFalse(settings.player.startInLandscape)
        XCTAssertEqual(settings.appearance, AppearanceSettings())
        XCTAssertTrue(settings.appearance.showContinueWatching)
    }

    func testAppearanceRoundTrip() throws {
        var settings = AppSettings()
        settings.appearance.homeDefaultTab = HomeTabPreset.ongoing.rawValue
        settings.appearance.compactDock = true
        settings.appearance.watchTimeFormat = .hours
        settings.player.preferredQuality = .highest
        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: data)
        XCTAssertEqual(decoded, settings)
    }

    func testHighestAndLowestQualityPickExtremes() {
        let url = URL(string: "https://cdn.example/v.mp4")!
        let playback = ResolvedPlayback(
            streams: [
                ResolvedStream(url: url, quality: StreamQuality(height: 480), isHLS: false),
                ResolvedStream(url: url, quality: StreamQuality(height: nil), isHLS: true),
                ResolvedStream(url: url, quality: StreamQuality(height: 1080), isHLS: false),
                ResolvedStream(url: url, quality: StreamQuality(height: 720), isHLS: false),
            ],
            resolverName: "test"
        )
        XCTAssertEqual(playback.bestStream(preferredQuality: .highest)?.quality.height, 1080)
        XCTAssertEqual(playback.bestStream(preferredQuality: .lowest)?.quality.height, 480)
        XCTAssertEqual(playback.bestStream(preferredQuality: .q2160)?.quality.height, 1080)
    }

    func testAppearanceViewTypeDefaultsAndRoundTrip() throws {
        let old = try JSONDecoder().decode(AppearanceSettings.self, from: Data(#"{"compactDock":true}"#.utf8))
        XCTAssertEqual(old.releaseViewType, .cards)
        XCTAssertFalse(old.searchInHeader)
        XCTAssertTrue(old.compactDock)

        var settings = AppearanceSettings()
        settings.releaseViewType = .list
        let data = try JSONEncoder().encode(settings)
        XCTAssertEqual(try JSONDecoder().decode(AppearanceSettings.self, from: data).releaseViewType, .list)
    }

    func testProfilePreferencesWidgetsHidden() throws {
        let snake = try JSONDecoder().decode(
            ProfilePreferences.self,
            from: Data(#"{"code":0,"episode_channel_widgets_hidden":true}"#.utf8)
        )
        XCTAssertTrue(snake.episodeChannelWidgetsHidden)
        let camel = try JSONDecoder().decode(
            ProfilePreferences.self,
            from: Data(#"{"code":0,"episodeChannelWidgetsHidden":true}"#.utf8)
        )
        XCTAssertTrue(camel.episodeChannelWidgetsHidden)
        let missing = try JSONDecoder().decode(ProfilePreferences.self, from: Data(#"{"code":0}"#.utf8))
        XCTAssertFalse(missing.episodeChannelWidgetsHidden)
    }

    func testLoginInfoUsesServerSpelling() throws {
        let available = try JSONDecoder().decode(
            ProfileLoginInfoResponse.self,
            from: Data(#"{"code":0,"login":"leyr","is_change_available":true,"last_change_at":0,"next_change_available_at":0}"#.utf8)
        )
        XCTAssertTrue(available.isChangeAvailable)

        let locked = try JSONDecoder().decode(
            ProfileLoginInfoResponse.self,
            from: Data(#"{"code":0,"is_change_available":false,"next_change_available_at":1702592000}"#.utf8)
        )
        XCTAssertFalse(locked.isChangeAvailable)
        XCTAssertEqual(locked.nextChangeAvailableAt, 1702592000)

        let unknown = try JSONDecoder().decode(ProfileLoginInfoResponse.self, from: Data(#"{"code":0}"#.utf8))
        XCTAssertTrue(unknown.isChangeAvailable)
    }

    func testBadgeEditResponseCarriesBadge() throws {
        let json = #"{"code":0,"badge":{"id":7,"name":"Привет, я – Аникса!","image_url":"https://s.anixmirai.com/b/7.png","is_selected":false}}"#
        let res = try JSONDecoder().decode(ProfileBadgeEditResponse.self, from: Data(json.utf8))
        XCTAssertEqual(res.code, 0)
        XCTAssertEqual(res.badge?.id, 7)
        XCTAssertEqual(res.badge?.name, "Привет, я – Аникса!")

        let bare = try JSONDecoder().decode(ProfileBadgeEditResponse.self, from: Data(#"{"code":0}"#.utf8))
        XCTAssertNil(bare.badge)
    }
}
