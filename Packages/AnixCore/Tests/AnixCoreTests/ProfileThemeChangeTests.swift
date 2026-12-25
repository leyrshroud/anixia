import XCTest
@testable import AnixCore

/// «Оформление витрины»: whatever the server replies, the profile must end up with the chosen look.
final class ProfileThemeChangeTests: XCTestCase {
    private let red = ##""theme_gradient_start_color": "#33FF0000", "theme_icon_url": "https://s.example/red.png""##
    private let yellow = ##""theme_gradient_start_color": "#33FFCC00", "theme_icon_url": "https://s.example/yellow.png""##
    private let comedyId = 5

    private func profile(_ fields: String, enabled: Bool = true) throws -> Profile {
        try JSONDecoder().decode(Profile.self, from: Data(
            #"{"id": 1, "login": "a", "theme_enabled": \#(enabled), \#(fields)}"#.utf8
        ))
    }

    private func blankProfile() throws -> Profile {
        try profile(#""theme_gradient_start_color": null"#, enabled: false)
    }

    /// Sends the choice through the real client and returns the theme from the reply.
    private func reply(_ json: String) async throws -> ProfileTheme? {
        let mock = MockHTTPTransport { req in
            let body = req.url.path == "/auth/signIn"
                ? #"{"code": 0, "profile": {"id": 1}, "profileToken": {"id": 1, "token": "t"}}"#
                : json
            return HTTPResponse(statusCode: 200, url: req.url, body: Data(body.utf8))
        }
        let client = AnixClient(transport: mock)
        _ = try await client.signIn(login: "a", password: "b")
        return try await client.selectProfileTheme(themeId: comedyId)
    }

    /// What the screen shows when the profile arrives, the way `AppState` decides it.
    private func shown(_ change: ProfileThemeChange, server: Profile) -> Profile {
        change.isPending(for: server) ? change.applied(to: server) : server
    }

    func testCompleteReplyIsShownAtOnceAndSurvivesAStaleProfile() async throws {
        let old = try profile(red), new = try profile(yellow)
        for flag in [#""theme_enabled": true, "#, ""] {
            let theme = try await reply(#"{"code": 0, "theme": {"id": 5, \#(flag)\#(yellow)}}"#)
            let change = ProfileThemeChange(chosenId: comedyId, reply: theme, shown: old)
            XCTAssertEqual(change.applied(to: old).theme, new.theme)
            XCTAssertNotEqual(change.applied(to: old), old)
            XCTAssertEqual(shown(change, server: old).theme, new.theme)
            XCTAssertEqual(shown(change, server: new).theme, new.theme)
        }
    }

    func testUselessReplyNeverBlanksTheShowcase() async throws {
        let old = try profile(red), new = try profile(yellow)
        let replies = [
            #"{"code": 0}"#,
            #"{"code": 0, "theme": null}"#,
            #"{"code": 0, "theme": []}"#,
            #"{"code": 0, "theme": 5}"#,
            #"{"code": 0, "theme": {"id": 5, "name": "Комедия"}}"#,
            #"{"code": 0, "theme": {"id": 5, "theme_enabled": false, \#(yellow)}}"#,
        ]
        for json in replies {
            let change = ProfileThemeChange(chosenId: comedyId, reply: try await reply(json), shown: old)
            XCTAssertNil(change.theme, json)
            XCTAssertEqual(change.applied(to: old), old, json)
            XCTAssertTrue(change.isPending(for: old), json)
            XCTAssertFalse(change.isPending(for: new), json)
            XCTAssertEqual(shown(change, server: new).theme, new.theme, json)
        }
    }

    func testPartialReplyGivesWayToTheServerProfile() async throws {
        let old = try profile(red), new = try profile(yellow)
        let theme = try await reply(##"{"code": 0, "theme": {"theme_gradient_start_color": "#33FFCC00"}}"##)
        let change = ProfileThemeChange(chosenId: comedyId, reply: theme, shown: old)
        XCTAssertEqual(shown(change, server: new).theme, new.theme)
    }

    func testNoThemeIsBlankWhateverTheReply() async throws {
        let old = try profile(red)
        for json in [#"{"code": 0}"#, #"{"code": 0, "theme": {"id": 2, \#(red)}}"#] {
            let change = ProfileThemeChange(
                chosenId: AvailableProfileTheme.noneId, reply: try await reply(json), shown: old
            )
            XCTAssertFalse(change.applied(to: old).theme.isVisible)
            XCTAssertFalse(shown(change, server: old).theme.isVisible)
            XCTAssertFalse(change.isPending(for: try blankProfile()))
        }
    }

    func testLeavingNoThemeShowsTheChosenOne() async throws {
        let old = try blankProfile(), new = try profile(yellow)
        let theme = try await reply(#"{"code": 0, "theme": {\#(yellow)}}"#)
        let change = ProfileThemeChange(chosenId: comedyId, reply: theme, shown: old)
        XCTAssertEqual(shown(change, server: old).theme, new.theme)
    }

    func testQuickChangesIgnoreEveryEarlierLook() throws {
        let first = try profile(red), second = try profile(yellow)
        let toYellow = ProfileThemeChange(chosenId: 5, reply: second.theme, shown: first)
        let toNone = ProfileThemeChange(chosenId: 2, reply: nil, shown: toYellow.applied(to: first), after: toYellow)
        XCTAssertFalse(shown(toNone, server: first).theme.isVisible)
        XCTAssertFalse(shown(toNone, server: second).theme.isVisible)

        let back = ProfileThemeChange(chosenId: 3, reply: first.theme, shown: toNone.applied(to: second), after: toNone)
        XCTAssertEqual(shown(back, server: first).theme, first.theme)
        XCTAssertEqual(shown(back, server: second).theme, first.theme)
    }

    func testChoiceIsForgottenLaterAndForOtherProfiles() throws {
        let old = try profile(red), new = try profile(yellow)
        let change = ProfileThemeChange(chosenId: 5, reply: new.theme, shown: old)
        XCTAssertFalse(change.isPending(for: old, now: Date().addingTimeInterval(301)))
        let stranger = Profile(id: 2, login: "b")
        XCTAssertFalse(change.isPending(for: stranger))
        XCTAssertEqual(change.applied(to: stranger), stranger)
    }
}
