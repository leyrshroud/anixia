import XCTest
@testable import AnixCore

final class MockHTTPTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var requests: [HTTPRequest] = []
    var handler: (HTTPRequest) throws -> HTTPResponse

    init(handler: @escaping (HTTPRequest) throws -> HTTPResponse) {
        self.handler = handler
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        lock.lock()
        requests.append(request)
        lock.unlock()
        return try handler(request)
    }

    var lastRequest: HTTPRequest? {
        lock.lock()
        defer { lock.unlock() }
        return requests.last
    }
}

final class AnixClientTests: XCTestCase {
    func testSignInSendsFormEncodedBodyAndStoresToken() async throws {
        let mock = MockHTTPTransport { req in
            let json = """
            {
              "code": 0,
              "profile": { "id": 42, "login": "dmitry" },
              "profileToken": { "id": 42, "token": "secret-tok-123" }
            }
            """.data(using: .utf8)!
            return HTTPResponse(statusCode: 200, url: req.url, body: json)
        }
        let client = AnixClient(transport: mock)
        let res = try await client.signIn(login: "dmitry", password: "pw with space")
        XCTAssertEqual(res.profile.login, "dmitry")
        let token = await client.currentToken
        XCTAssertEqual(token, "secret-tok-123")

        let req = try XCTUnwrap(mock.lastRequest)
        XCTAssertEqual(req.method, "POST")
        XCTAssertEqual(req.url.path, "/auth/signIn")
        XCTAssertEqual(req.headers["Content-Type"], "application/x-www-form-urlencoded")
        let body = String(data: req.body ?? Data(), encoding: .utf8) ?? ""
        XCTAssertTrue(body.contains("login=dmitry"))
        XCTAssertTrue(body.contains("password=pw+with+space"))
    }

    func testAPIErrorCodeThrowsLocalizedAnixError() async {
        let mock = MockHTTPTransport { req in
            let json = #"{"code": 3}"#.data(using: .utf8)!
            return HTTPResponse(statusCode: 200, url: req.url, body: json)
        }
        let client = AnixClient(transport: mock)
        do {
            _ = try await client.signIn(login: "u", password: "bad")
            XCTFail("Expected apiError")
        } catch let error as AnixError {
            XCTAssertEqual(error, .apiError(code: 3, path: "/auth/signIn", message: "Неверный пароль"))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testSearchUsesAPIVersionV2AndTokenQuery() async throws {
        let mock = MockHTTPTransport { req in
            let json = #"{"code": 0, "related": null, "releases": []}"#.data(using: .utf8)!
            return HTTPResponse(statusCode: 200, url: req.url, body: json)
        }
        let client = AnixClient(token: "abc", transport: mock)
        _ = try await client.searchReleases(query: "Frieren", page: 1)

        let req = try XCTUnwrap(mock.lastRequest)
        XCTAssertEqual(req.url.path, "/search/releases/1")
        XCTAssertEqual(req.headers["API-Version"], "v2")
        XCTAssertTrue(req.url.query?.contains("token=abc") ?? false)
    }

    func testProfileBookmarkListUsesProfilePathWithoutAuth() async throws {
        let mock = MockHTTPTransport { req in
            let json = #"{"code": 0, "content": [{"id": 7, "title_ru": "Тест"}], "total_count": 1, "total_page_count": 1, "current_page": 0}"#
                .data(using: .utf8)!
            return HTTPResponse(statusCode: 200, url: req.url, body: json)
        }
        let client = AnixClient(transport: mock)
        let page = try await client.profileBookmarkList(
            profileId: 481290,
            status: .completed,
            page: 2,
            sort: .alphabetAToZ
        )
        XCTAssertEqual(page.content.map(\.id), [7])

        let req = try XCTUnwrap(mock.lastRequest)
        XCTAssertEqual(req.method, "GET")
        XCTAssertEqual(req.url.path, "/profile/list/all/481290/3/2")
        let query = URLComponents(url: req.url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(query.first { $0.name == "sort" }?.value, "5")
    }

    func testRelatedReleasesUsesFranchisePathAndDecodesPage() async throws {
        let mock = MockHTTPTransport { req in
            let json = #"{"code": 0, "content": [{"id": 3077, "title_ru": "Мобильный воин Гандам", "year": "1979"}], "total_count": 68, "total_page_count": 0, "current_page": 2}"#
                .data(using: .utf8)!
            return HTTPResponse(statusCode: 200, url: req.url, body: json)
        }
        let client = AnixClient(transport: mock)
        let page = try await client.relatedReleases(relatedId: 122, page: 2)
        XCTAssertEqual(page.content.map(\.id), [3077])
        XCTAssertEqual(page.totalCount, 68)

        let req = try XCTUnwrap(mock.lastRequest)
        XCTAssertEqual(req.method, "GET")
        XCTAssertEqual(req.url.path, "/related/122/2")
    }

    func testBookmarkListRequiresAuth() async {
        let mock = MockHTTPTransport { req in
            HTTPResponse(statusCode: 200, url: req.url, body: Data("{}".utf8))
        }
        let client = AnixClient(transport: mock)
        do {
            _ = try await client.bookmarkList(status: .watching)
            XCTFail("Expected unauthorized")
        } catch let error as AnixError {
            XCTAssertEqual(error, .unauthorized)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testFilterReleasesEncodesJSONBody() async throws {
        let mock = MockHTTPTransport { req in
            let json = #"{"code": 0, "content": [], "total_count": 0, "total_page_count": 1, "current_page": 0}"#.data(using: .utf8)!
            return HTTPResponse(statusCode: 200, url: req.url, body: json)
        }
        let client = AnixClient(token: "tok", transport: mock)
        let filter = FilterRequest(categoryId: 1, startYear: 2020, endYear: 2025, sort: .gradeDesc, genres: ["Экшен"])
        _ = try await client.filterReleases(filter, page: 0)

        let req = try XCTUnwrap(mock.lastRequest)
        XCTAssertEqual(req.url.path, "/filter/0")
        XCTAssertEqual(req.headers["Content-Type"], "application/json")
        let decoded = try JSONSerialization.jsonObject(with: req.body ?? Data()) as? [String: Any]
        XCTAssertEqual(decoded?["category_id"] as? Int, 1)
        XCTAssertEqual(decoded?["sort"] as? Int, 1)
        XCTAssertEqual(decoded?["genres"] as? [String], ["Экшен"])
    }
}
