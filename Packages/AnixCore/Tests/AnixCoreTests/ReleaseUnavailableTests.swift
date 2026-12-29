import XCTest
@testable import AnixCore

final class ReleaseUnavailableTests: XCTestCase {
    private func load(_ json: String) async -> Result<Release, Error> {
        let client = AnixClient(transport: MockHTTPTransport {
            HTTPResponse(statusCode: 200, url: $0.url, body: Data(json.utf8))
        })
        do { return .success(try await client.release(id: 8400)) } catch { return .failure(error) }
    }

    func testMissingTitleIsRecognised() async {
        guard case .failure(let error) = await load(#"{"code":2,"release":null}"#) else { return XCTFail("must fail") }
        XCTAssertEqual((error as? AnixError)?.isReleaseNotFound, true)
        XCTAssertFalse(error.localizedDescription.contains("API"))
    }

    func testOtherErrorsAreNotMistakenForAMissingTitle() async {
        guard case .failure(let error) = await load(#"{"code":3,"release":null}"#) else { return XCTFail("must fail") }
        XCTAssertEqual((error as? AnixError)?.isReleaseNotFound, false)
        XCTAssertFalse(AnixError.apiError(code: 2, path: "/release/vote/add/1/5", message: "").isReleaseNotFound)
        XCTAssertFalse(AnixError.apiError(code: 2, path: "/profile/8400", message: "").isReleaseNotFound)
        XCTAssertFalse(AnixError.networkError("", code: -1009).isReleaseNotFound)
    }

    func testDeletedFlag() async throws {
        let deleted = try await load(#"{"code":0,"release":{"id":8400,"is_deleted":true,"profile_list_status":1}}"#).get()
        XCTAssertTrue(deleted.isDeleted)
        XCTAssertEqual(deleted.bookmarkType, .watching)
        XCTAssertTrue(try JSONDecoder().decode(Release.self, from: JSONEncoder().encode(deleted)).isDeleted)
        let usual = try await load(#"{"code":0,"release":{"id":8400}}"#).get()
        XCTAssertFalse(usual.isDeleted)
    }
}
