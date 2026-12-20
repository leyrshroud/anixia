import XCTest
@testable import AnixCore

final class StaticMirrorTests: XCTestCase {
    func testSubdomainGetsDashedMirror() {
        let url = URL(string: "https://s.anixmirai.com/posters/abc.jpg?x=1")!
        XCTAssertEqual(
            StaticMirror.rewrite(url, enabled: true).absoluteString,
            "https://mirror-s.anixmirai.com/posters/abc.jpg?x=1"
        )
    }

    func testBareDomainGetsDottedMirror() {
        XCTAssertEqual(StaticMirror.mirrorHost("anixmirai.com"), "mirror.anixmirai.com")
    }

    func testLegacyStaticHostAndCustomDomain() {
        let legacy = URL(string: "https://static.anixart.tv/a.png")!
        XCTAssertEqual(StaticMirror.rewrite(legacy, enabled: true).host, "mirror-static.anixart.tv")
        let custom = URL(string: "https://img.example.org/a.png")!
        XCTAssertEqual(StaticMirror.rewrite(custom, enabled: true, staticDomain: "example.org").host, "mirror-img.example.org")
    }

    func testOtherHostsDisabledModeAndMirrorsStayUntouched() {
        let other = URL(string: "https://i.ytimg.com/vi/x/0.jpg")!
        XCTAssertEqual(StaticMirror.rewrite(other, enabled: true), other)
        let poster = URL(string: "https://s.anixmirai.com/p.jpg")!
        XCTAssertEqual(StaticMirror.rewrite(poster, enabled: false), poster)
        let mirrored = URL(string: "https://mirror-s.anixmirai.com/p.jpg")!
        XCTAssertEqual(StaticMirror.rewrite(mirrored, enabled: true), mirrored)
    }

    func testModeFollowsServerOnlyInAuto() {
        XCTAssertTrue(AlternativeConnectionMode.auto.isActive(serverRecommends: true))
        XCTAssertFalse(AlternativeConnectionMode.auto.isActive(serverRecommends: false))
        XCTAssertTrue(AlternativeConnectionMode.on.isActive(serverRecommends: false))
        XCTAssertFalse(AlternativeConnectionMode.off.isActive(serverRecommends: true))
    }

    func testConfigUrlsDecodes() throws {
        let json = #"{"api_urls":["https://api-s.anixsekai.com/"],"should_use_mirror_urls":true,"vk_auth_available":true}"#
        let response = try JSONDecoder().decode(ConfigUrlsResponse.self, from: Data(json.utf8))
        XCTAssertTrue(response.shouldUseMirrorUrls)
        XCTAssertEqual(response.apiUrls.count, 1)
    }
}
