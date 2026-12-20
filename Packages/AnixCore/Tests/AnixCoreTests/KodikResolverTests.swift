import XCTest
@testable import AnixCore

final class KodikResolverTests: XCTestCase {
    private func encodeCaesar(_ input: String, shift: Int) -> String {
        let b64 = Data(input.utf8).base64EncodedString()
        var out = String.UnicodeScalarView()
        for s in b64.unicodeScalars {
            let v = Int(s.value)
            if v >= 65 && v <= 90 {
                out.append(UnicodeScalar(((v - 65 + shift) % 26) + 65)!)
            } else if v >= 97 && v <= 122 {
                out.append(UnicodeScalar(((v - 97 + shift) % 26) + 97)!)
            } else {
                out.append(s)
            }
        }
        return String(out)
    }

    func testDecodeSourceLinkShift18AndArbitraryShift() {
        let raw = "//cloud.kodik-storage.com/useruploads/abc/720.mp4:hls:manifest.m3u8"
        let encoded18 = encodeCaesar(raw, shift: 8) // reverse of +18 is +8 mod 26
        XCTAssertEqual(KodikResolver.decodeSourceLink(encoded18), raw)

        let encodedOther = encodeCaesar(raw, shift: 19)
        XCTAssertEqual(KodikResolver.decodeSourceLink(encodedOther), raw)

        XCTAssertEqual(KodikResolver.decodeSourceLink("https://example.com/v.m3u8"), "https://example.com/v.m3u8")
    }

    func testFullResolveFlowWithSkipMarks() async throws {
        let encoded720 = encodeCaesar("//kodik-cdn.com/video/720.m3u8", shift: 8)
        let encoded480 = encodeCaesar("//kodik-cdn.com/video/480.m3u8", shift: 8)

        let html = """
        <html><script>
        var urlParams = '{"d":"anixia","pd":"kodikplayer.com","ref":""}';
        videoInfo.type = 'seria';
        videoInfo.id = '12345';
        videoInfo.hash = 'deadbeef';
        var skip_button = { data: "01:20-02:50" };
        </script></html>
        """
        let ftorJSON = """
        {
          "links": {
            "720": [{ "src": "\(encoded720)", "type": "application/x-mpegURL" }],
            "480": [{ "src": "\(encoded480)", "type": "application/x-mpegURL" }]
          }
        }
        """

        let mock = MockHTTPTransport { req in
            if req.url.path == "/ftor" {
                XCTAssertTrue(req.url.query?.contains("id=12345") ?? false)
                XCTAssertTrue(req.url.query?.contains("hash=deadbeef") ?? false)
                return HTTPResponse(statusCode: 200, url: req.url, body: Data(ftorJSON.utf8))
            }
            return HTTPResponse(statusCode: 200, url: req.url, body: Data(html.utf8))
        }

        let resolver = KodikResolver(transport: mock)
        let result = try await resolver.resolve(url: URL(string: "https://kodik.info/seria/12345/deadbeef/720p")!)
        XCTAssertEqual(result.resolverName, "Kodik")
        XCTAssertEqual(result.streams.count, 2)
        XCTAssertEqual(result.bestStream(preferredQuality: .q720)?.quality.height, 720)
        XCTAssertEqual(result.streams[0].headers["Referer"], "https://kodikplayer.com/")
        XCTAssertEqual(result.skipMarks?.opening, SkipRange(start: 80, end: 170))
    }

    func testFallbackEndpointDiscovery() async throws {
        let encoded720 = encodeCaesar("//kodik-cdn.com/v/720.m3u8", shift: 8)
        let html = """
        <script src="/assets/js/app.player_single.abc123.js"></script>
        <script>v.type = 'seria'; v.id = '1'; v.hash = 'h';</script>
        """
        let js = "$.ajax({ url: atob('L25ldy1mdG9y') });" // /new-ftor
        let ftorJSON = #"{"links":{"720":[{"src":"\#(encoded720)","type":"application/x-mpegURL"}]}}"#

        let mock = MockHTTPTransport { req in
            switch req.url.path {
            case "/ftor":
                return HTTPResponse(statusCode: 404, url: req.url, body: Data())
            case "/assets/js/app.player_single.abc123.js":
                return HTTPResponse(statusCode: 200, url: req.url, body: Data(js.utf8))
            case "/new-ftor":
                return HTTPResponse(statusCode: 200, url: req.url, body: Data(ftorJSON.utf8))
            default:
                return HTTPResponse(statusCode: 200, url: req.url, body: Data(html.utf8))
            }
        }

        let resolver = KodikResolver(transport: mock)
        let result = try await resolver.resolve(url: URL(string: "https://kodikplayer.com/seria/1/h/720p")!)
        XCTAssertEqual(result.streams.first?.url.absoluteString, "https://kodik-cdn.com/v/720.m3u8")
    }
}
