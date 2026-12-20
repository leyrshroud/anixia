import XCTest
@testable import AnixCore

final class AniLibriaAndSibnetTests: XCTestCase {
    func testAniLibriaResolverExtractsQualitiesAndSkipMarks() async throws {
        let json = """
        {
          "episodes": [
            {
              "ordinal": 3,
              "hls_1080": "https://cache.libria.fun/1080.m3u8",
              "hls_720": "https://cache.libria.fun/720.m3u8",
              "hls_480": "https://cache.libria.fun/480.m3u8",
              "opening": { "start": 65, "stop": 155 },
              "ending": { "start": 1300, "stop": 1390 }
            }
          ]
        }
        """.data(using: .utf8)!
        let mock = MockHTTPTransport { req in
            XCTAssertEqual(req.url.path, "/api/v1/anime/releases/9999")
            return HTTPResponse(statusCode: 200, url: req.url, body: json)
        }
        let resolver = AniLibriaResolver(transport: mock)
        let url = URL(string: "https://aniliberty.top/player?id=9999&ep=3")!
        let result = try await resolver.resolve(url: url)
        XCTAssertEqual(result.streams.count, 3)
        XCTAssertEqual(result.bestStream(preferredQuality: .q1080)?.quality.height, 1080)
        XCTAssertEqual(result.bestStream(preferredQuality: .q720)?.quality.height, 720)
        XCTAssertEqual(result.skipMarks?.opening, SkipRange(start: 65, end: 155))
        XCTAssertEqual(result.skipMarks?.ending, SkipRange(start: 1300, end: 1390))
    }

    func testSibnetResolverFollowsRedirectAndSetsReferer() async throws {
        let html = #"<script>player.src([{src: "/v/12345.mp4", type: "video/mp4"}]);</script>"#
        let mock = MockHTTPTransport { req in
            if req.method == "HEAD" {
                XCTAssertEqual(req.headers["Referer"], "https://video.sibnet.ru/")
                return HTTPResponse(
                    statusCode: 200,
                    url: URL(string: "https://dv12.sibnet.ru/final/12345.mp4")!,
                    headers: ["Content-Type": "video/mp4"],
                    body: Data()
                )
            }
            return HTTPResponse(statusCode: 200, url: req.url, body: Data(html.utf8))
        }
        let resolver = SibnetResolver(transport: mock)
        let result = try await resolver.resolve(url: URL(string: "https://video.sibnet.ru/shell.php?videoid=12345")!)
        XCTAssertEqual(result.streams.first?.url.absoluteString, "https://dv12.sibnet.ru/final/12345.mp4")
        XCTAssertEqual(result.streams.first?.headers["Referer"], "https://video.sibnet.ru/")
    }

    func testHLSMasterParserResolvesRelativeURLs() throws {
        let playlist = """
        #EXTM3U
        #EXT-X-STREAM-INF:BANDWIDTH=800000,RESOLUTION=640x360
        360/index.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=2800000,RESOLUTION=1280x720
        720/index.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=5000000,RESOLUTION=1920x1080
        https://cdn.example.com/1080/index.m3u8
        """
        let base = URL(string: "https://cache.libria.fun/master.m3u8")!
        let parsed = try HLSMasterParser.parse(content: playlist, playlistURL: base)
        XCTAssertEqual(parsed.count, 3)
        XCTAssertEqual(parsed[0].quality.height, 1080)
        XCTAssertEqual(parsed[1].url.absoluteString, "https://cache.libria.fun/720/index.m3u8")
        XCTAssertEqual(parsed[2].url.absoluteString, "https://cache.libria.fun/360/index.m3u8")
    }

    func testRefererPolicyMatchesKnownHosts() {
        XCTAssertEqual(
            RefererPolicy.referer(for: URL(string: "https://sub.kodik-storage.com/a.m3u8")!),
            "https://kodikplayer.com/"
        )
        XCTAssertEqual(
            RefererPolicy.referer(for: URL(string: "https://video.sibnet.ru/x.mp4")!),
            "https://video.sibnet.ru/"
        )
        XCTAssertEqual(
            RefererPolicy.referer(for: URL(string: "https://cache.libria.fun/x.m3u8")!),
            "https://anilibria.top/"
        )
        XCTAssertNil(RefererPolicy.referer(for: URL(string: "https://unknown.example.org/x.mp4")!))
    }
}
