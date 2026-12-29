import XCTest
@testable import AnixCore

final class WatchAccessTests: XCTestCase {
    private func release(_ fields: String) throws -> Release {
        try JSONDecoder().decode(Release.self, from: Data(#"{"id":18626\#(fields)}"#.utf8))
    }

    func testServerFlagsDecideTheAccess() throws {
        XCTAssertEqual(try release("").watchAccess, .available)
        XCTAssertEqual(try release(#","is_view_blocked":true"#).watchAccess, .blocked)
        XCTAssertEqual(try release(#","is_play_disabled":true"#).watchAccess, .disabled)
        XCTAssertEqual(try release(#","is_tpp_disabled":true"#).watchAccess, .officialOnly)
        XCTAssertEqual(try release(#","is_view_blocked":false,"is_play_disabled":false,"is_tpp_disabled":false"#).watchAccess, .available)
    }

    func testOrderOfTheChecks() throws {
        let all = #","is_view_blocked":true,"is_play_disabled":true,"is_tpp_disabled":true"#
        XCTAssertEqual(try release(all + #","status":{"id":3,"name":"Анонс"}"#).watchAccess, .announcement)
        XCTAssertEqual(try release(all).watchAccess, .blocked)
        XCTAssertEqual(try release(#","is_play_disabled":true,"is_tpp_disabled":true"#).watchAccess, .disabled)
    }

    func testOnlyRealRestrictionsStopPlayback() {
        XCTAssertTrue([WatchAccess.blocked, .disabled, .officialOnly].allSatisfy(\.isRestricted))
        XCTAssertFalse(WatchAccess.available.isRestricted)
        XCTAssertFalse(WatchAccess.announcement.isRestricted)
    }

    func testFlagSurvivesSaving() throws {
        let saved = try JSONEncoder().encode(release(#","is_tpp_disabled":true"#))
        XCTAssertEqual(try JSONDecoder().decode(Release.self, from: saved).watchAccess, .officialOnly)
    }

    func testPlatforms() async throws {
        let json = #"""
        {"code":0,"content":[
          {"id":1,"name":"Кинопоиск","icon":"https://s3.example/k.jpg","url":"https://hd.kinopoisk.ru/film/1","position":1},
          {"id":2,"name":"Без ссылки","icon":null,"url":null},
          {"id":3,"name":"Чужая схема","url":"javascript:alert(1)"},
          {"id":5,"name":"Иви","url":" https://www.ivi.ru/watch/1 "}],
         "total_count":4,"total_page_count":0,"current_page":0}
        """#
        let client = AnixClient(transport: MockHTTPTransport { request in
            XCTAssertEqual(request.url.path, "/release/streaming/platform/18626")
            return HTTPResponse(statusCode: 200, url: request.url, body: Data(json.utf8))
        })
        let platforms = try await client.streamingPlatforms(releaseId: 18626)
        XCTAssertEqual(platforms.map(\.name), ["Кинопоиск", "Иви"])
        XCTAssertEqual(platforms.last?.link?.host, "www.ivi.ru")
    }
}
