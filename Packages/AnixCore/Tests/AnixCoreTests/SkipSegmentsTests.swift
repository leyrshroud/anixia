import XCTest
@testable import AnixCore

final class SkipSegmentsTests: XCTestCase {
    private func episode(_ segments: String) throws -> Episode {
        let json = #"{"position": 1, "name": "1 серия", "url": "https://example.com", "segments": \#(segments)}"#
        return try JSONDecoder().decode(Episode.self, from: Data(json.utf8))
    }

    func testServerSegments() throws {
        let marks = try XCTUnwrap(episode("""
        {"ending": {"start": 1284, "end": 1422, "title": "Пропустить эндинг", "is_skippable": true},
         "opening": {"start": 83, "end": 174, "title": "Пропустить опенинг"},
         "skip_2": {"start": 200, "end": 330, "title": " "},
         "recap": {"start": 0, "end": 20, "is_skippable": false}}
        """).skipMarks)
        XCTAssertEqual(marks.segments.map(\.kind), [.opening, .other, .ending])
        XCTAssertEqual(marks.opening, SkipRange(start: 83, end: 174))
        XCTAssertEqual(marks.segments[0].title, "Пропустить опенинг")
        XCTAssertNil(marks.segments[1].title)
    }

    func testMissingOrBrokenSegments() throws {
        XCTAssertNil(try episode("null").skipMarks)
        XCTAssertNil(try episode("[]").skipMarks)
        XCTAssertNil(try episode("{}").skipMarks)
        XCTAssertNil(try episode(#"{"opening": {"start": 90, "end": 90}}"#).skipMarks)
    }

    func testSegmentsSurviveRoundTrip() throws {
        let original = try episode(#"{"opening": {"start": 83, "end": 174}}"#)
        let copy = try JSONDecoder().decode(Episode.self, from: JSONEncoder().encode(original))
        XCTAssertEqual(copy.skipMarks, original.skipMarks)
    }

    func testActiveSegmentStopsBeforeVideoEnd() {
        let marks = SkipMarks(opening: SkipRange(start: 80, end: 170), ending: SkipRange(start: 1300, end: 1420))
        XCTAssertNil(marks.segment(at: 79, duration: 1420))
        XCTAssertEqual(marks.segment(at: 80, duration: 1420)?.kind, .opening)
        XCTAssertNil(marks.segment(at: 170, duration: 1420))
        XCTAssertEqual(marks.segment(at: 1310, duration: 1420)?.range.end, 1419)
        XCTAssertNil(marks.segment(at: 1419.5, duration: 1420))
        XCTAssertEqual(marks.segment(at: 1310, duration: 0)?.range.end, 1420)
    }

    func testPromptHidesAfterFiveSecondsOfPlayback() {
        let opening = SkipSegment(kind: .opening, range: SkipRange(start: 80, end: 170))
        let ending = SkipSegment(kind: .ending, range: SkipRange(start: 1300, end: 1420))
        var tracker = SkipPromptTracker()
        tracker.update(segment: opening, played: 0.5)
        XCTAssertTrue(tracker.showsWithoutControls)
        tracker.update(segment: opening, played: 0)
        tracker.update(segment: opening, played: 4.9)
        XCTAssertTrue(tracker.showsWithoutControls)
        tracker.update(segment: opening, played: 0.5)
        XCTAssertFalse(tracker.showsWithoutControls)
        XCTAssertEqual(tracker.segment, opening)
        tracker.update(segment: ending, played: 0.5)
        XCTAssertTrue(tracker.showsWithoutControls)
        tracker.update(segment: nil, played: 0.5)
        XCTAssertNil(tracker.segment)
    }

    private func kodikMarks(_ script: String) async throws -> SkipMarks? {
        let html = """
        <script>
        var urlParams = '{"d":"anixia"}';
        videoInfo.type = 'seria'; videoInfo.id = '1'; videoInfo.hash = 'aa';
        \(script)
        </script>
        """
        let links = #"{"links": {"720": [{"src": "https://example.com/720.m3u8"}]}}"#
        let transport = MockHTTPTransport { request in
            let body = request.url.path == "/ftor" ? links : html
            return HTTPResponse(statusCode: 200, url: request.url, body: Data(body.utf8))
        }
        let url = URL(string: "https://kodik.info/seria/1/aa/720p")!
        return try await KodikResolver(transport: transport).resolve(url: url).skipMarks
    }

    func testKodikSkipButton() async throws {
        let both = try await kodikMarks(#"playerSettings.skipButton = parseSkipButton("01:23-02:54,21:24-23:42", "anime");"#)
        XCTAssertEqual(both?.opening, SkipRange(start: 83, end: 174))
        XCTAssertEqual(both?.ending, SkipRange(start: 1284, end: 1422))

        let endingOnly = try await kodikMarks(#"playerSettings.skipButton = parseSkipButton("21:24-23:42", "anime");"#)
        XCTAssertNil(endingOnly?.opening)
        XCTAssertEqual(endingOnly?.ending, SkipRange(start: 1284, end: 1422))

        let long = try await kodikMarks(#"playerSettings.skipButton = parseSkipButton("00:00-01:30, 1:40:10-1:44:00", "anime");"#)
        XCTAssertEqual(long?.ending, SkipRange(start: 6010, end: 6240))

        let logo = try await kodikMarks(#"playerSettings.skipButton = parseSkipButton("00-00:11,23:55-25:47", "anime");"#)
        XCTAssertEqual(logo?.segments.map(\.kind), [.other, .ending])
        XCTAssertEqual(logo?.segments.first?.range, SkipRange(start: 0, end: 11))

        let none = try await kodikMarks(#"playerSettings.skipButton = parseSkipButton("", "anime"); var t = "01:23-02:54";"#)
        XCTAssertNil(none)
    }

    func testNewPlayerSettings() throws {
        let legacy = try JSONDecoder().decode(PlayerSettings.self, from: Data(#"{"autoSkipOpening": true}"#.utf8))
        XCTAssertTrue(legacy.autoSkipOpening)
        XCTAssertFalse(legacy.autoSkipEnding)
        XCTAssertFalse(legacy.videoEnhancement)

        let changed = PlayerSettings(autoSkipEnding: true, videoEnhancement: true)
        let copy = try JSONDecoder().decode(PlayerSettings.self, from: JSONEncoder().encode(changed))
        XCTAssertEqual(copy, changed)
    }
}
