import XCTest
@testable import AnixCore

final class ProfileBadgeTests: XCTestCase {
    private let decoder = JSONDecoder()

    func testBadgeListDecodesSectionsShowcaseAndDetails() throws {
        let json = """
        {
          "code": 0,
          "total_count": 49,
          "showcased": [
            { "id": 7, "name": "Привет, я – Аникса!", "type": 0, "is_showcased": true,
              "image_medium_url": "https://s.example/badges/7.png" }
          ],
          "recent": [],
          "sections": [
            {
              "id": 1,
              "title": "Просмотр аниме",
              "count": 42,
              "content": [
                {
                  "id": 101,
                  "name": "Тёплая встреча",
                  "type": 0,
                  "timestamp": 1791331200,
                  "description": "Иногда незнакомец понимает тебя быстрее.",
                  "rarity": "UNCOMMON",
                  "ownership_percentage": 4.64,
                  "is_available": true,
                  "is_selected": true,
                  "category": { "id": 1, "title": "Просмотр аниме" },
                  "image_small_url": "https://s.example/badges/101_s.png",
                  "image_medium_url": "https://s.example/badges/101_m.png",
                  "badge_url": "https://s.example/badges/101.json",
                  "award": {
                    "trigger": "EPISODE_WATCHED",
                    "episode_name": "25 серия",
                    "profile_list_status": null,
                    "release_id": 1953,
                    "release_image": "https://s.example/posters/1953.jpg",
                    "release_title": "Евангелион"
                  }
                }
              ]
            },
            { "id": 0, "title": "", "count": 5, "content": [
                { "id": 900, "name": "Аниксарт на macOS", "type": 0,
                  "ownership_percentage": null,
                  "award": { "trigger": "manual", "release_id": 0 } }
            ] }
          ]
        }
        """.data(using: .utf8)!

        let res = try decoder.decode(ProfileBadgeListResponse.self, from: json)
        XCTAssertEqual(res.totalCount, 49)
        XCTAssertEqual(res.showcased.map(\.id), [7])
        XCTAssertTrue(res.showcased[0].isShowcased)

        let anime = try XCTUnwrap(res.sections.first)
        XCTAssertEqual(anime.count, 42)
        XCTAssertEqual(anime.hiddenCount, 41)
        XCTAssertEqual(anime.displayTitle, "Просмотр аниме")

        let badge = try XCTUnwrap(anime.content.first)
        XCTAssertEqual(badge.imageUrl, "https://s.example/badges/101_m.png")
        XCTAssertEqual(badge.lottieUrl, "https://s.example/badges/101.json")
        XCTAssertEqual(badge.rarity, "UNCOMMON")
        XCTAssertEqual(badge.ownershipPercentage ?? 0, 4.64, accuracy: 0.0001)
        XCTAssertEqual(badge.timestamp, 1791331200)
        XCTAssertEqual(badge.categoryId, 1)
        XCTAssertEqual(badge.isAvailable, true)
        XCTAssertTrue(badge.isSelected)
        XCTAssertTrue(badge.isOwned)
        XCTAssertEqual(badge.award?.trigger, "EPISODE_WATCHED")
        XCTAssertEqual(badge.award?.episodeName, "25 серия")
        XCTAssertNil(badge.award?.profileListStatus)
        XCTAssertEqual(badge.award?.releaseId, 1953)
        XCTAssertEqual(badge.award?.releaseTitle, "Евангелион")

        let other = res.sections[1]
        XCTAssertEqual(other.displayTitle, "Прочие")
        XCTAssertEqual(other.hiddenCount, 4)
        XCTAssertNil(other.content[0].ownershipPercentage)
        XCTAssertNil(other.content[0].isAvailable)
        XCTAssertEqual(other.content[0].award?.trigger, "MANUAL")
        XCTAssertNil(other.content[0].award?.releaseId)
    }

    func testTotalCountFallsBackToSectionCounts() throws {
        let json = """
        { "code": 0, "sections": [
            { "id": 1, "title": "A", "count": 3, "content": [] },
            { "id": 2, "title": "B", "content": [ { "id": 1, "name": "x" } ] }
        ] }
        """.data(using: .utf8)!
        let res = try decoder.decode(ProfileBadgeListResponse.self, from: json)
        XCTAssertEqual(res.totalCount, 4)
        XCTAssertEqual(res.sections[1].count, 1)
    }

    func testBadgeRoundTripKeepsDetails() throws {
        let badge = ProfileBadge(
            id: 5,
            name: "Глубже огня",
            imageUrl: "https://s.example/5.png",
            lottieUrl: "https://s.example/5.json",
            rarity: "RARE",
            isShowcased: true,
            description: "Описание",
            timestamp: 100,
            categoryId: 1,
            categoryTitle: "Просмотр аниме",
            award: ProfileBadgeAward(trigger: "PROFILE_LIST_STATUS", profileListStatus: 3, releaseId: 9),
            isAvailable: false,
            ownershipPercentage: 0.005
        )
        let data = try JSONEncoder().encode(badge)
        let decoded = try decoder.decode(ProfileBadge.self, from: data)
        XCTAssertEqual(decoded, badge)
        XCTAssertFalse(decoded.withShowcased(false).isShowcased)
        XCTAssertEqual(decoded.withShowcased(false).award, badge.award)
    }

    func testShowcaseErrorMessages() {
        XCTAssertEqual(
            AnixError.message(forCode: 3, path: "/profile/preference/badge/showcase/pin/5"),
            "На витрине можно закрепить не более 3 значков"
        )
        XCTAssertEqual(
            AnixError.message(forCode: 2, path: "/profile/preference/badge/showcase/unpin/5"),
            "Этот значок нельзя закрепить"
        )
    }

    func testChosenThemeComesFromTheReply() async throws {
        let mock = MockHTTPTransport { req in
            let json = req.url.path == "/auth/signIn"
                ? #"{"code": 0, "profile": {"id": 1}, "profileToken": {"id": 1, "token": "t"}}"#
                : ##"{"code": 0, "theme": {"id": 5, "name": "Комедия", "theme_enabled": true, "theme_gradient_start_color": "#33FFCC00", "theme_icon_alpha": 0.4, "theme_animation_enabled": true}}"##
            return HTTPResponse(statusCode: 200, url: req.url, body: Data(json.utf8))
        }
        let client = AnixClient(transport: mock)
        _ = try await client.signIn(login: "a", password: "b")
        let reply = try await client.selectProfileTheme(themeId: 5)
        let theme = try XCTUnwrap(reply)

        let stale = try decoder.decode(Profile.self, from: Data(
            ##"{"id": 1, "login": "a", "theme_enabled": true, "theme_gradient_start_color": "#33FF0000", "theme_icon_url": "https://s.example/old.png"}"##.utf8
        ))
        XCTAssertNotEqual(stale.theme, theme)
        let updated = stale.updatingTheme(theme)
        XCTAssertEqual(updated.theme, theme)
        XCTAssertEqual(updated.themeGradientStartColor, "#33FFCC00")
        XCTAssertEqual(updated.themeIconAlpha, 0.4)
        XCTAssertNil(updated.themeIconUrl)
        XCTAssertEqual(updated.login, "a")
    }

    /// SwiftUI redraws the profile only when the new value differs from the old one.
    func testThemeAndBadgeChangesMakeProfilesDifferent() throws {
        let profile = try decoder.decode(Profile.self, from: Data(
            ##"{"id": 1, "login": "a", "theme_enabled": true, "theme_gradient_start_color": "#33FF0000"}"##.utf8
        ))
        let comedy = try decoder.decode(ProfileTheme.self, from: Data(
            ##"{"theme_enabled": true, "theme_gradient_start_color": "#33FFCC00"}"##.utf8
        ))
        let badged = profile.updatingBadge(ProfileBadge(id: 5, name: "Глубже огня"))
        XCTAssertNotEqual(profile, profile.updatingTheme(comedy))
        XCTAssertNotEqual(profile, badged)
        XCTAssertNotEqual(badged, badged.updatingBadge(nil))
        XCTAssertEqual(profile, profile.updatingTheme(profile.theme))
    }

    func testThemeWithoutTheFlagIsEnabled() throws {
        func theme(_ json: String) throws -> ProfileTheme {
            try decoder.decode(ProfileTheme.self, from: Data(json.utf8))
        }
        XCTAssertTrue(try theme(##"{"id": 5, "theme_gradient_start_color": "#33FFCC00"}"##).enabled)
        XCTAssertFalse(try theme(#"{"id": 5, "theme_enabled": false}"#).enabled)
    }
}
