import XCTest
@testable import AnixCore

final class PlayerComfortTests: XCTestCase {
    // MARK: - Jump over unmarked openings and endings

    private func jump(
        _ time: TimeInterval,
        of duration: TimeInterval,
        marks: SkipMarks? = nil,
        isChinese: Bool = false,
        setting: Int = PlayerSettings.automaticRewind
    ) -> Int? {
        RewindJump.seconds(at: time, duration: duration, marks: marks, isChinese: isChinese, setting: setting)
    }

    func testJumpAppearsOnlyAroundOpeningAndEnding() {
        let duration: TimeInterval = 24 * 60
        XCTAssertEqual(jump(0, of: duration), 85)
        XCTAssertEqual(jump(359, of: duration), 85)
        XCTAssertNil(jump(360, of: duration))
        XCTAssertNil(jump(1199, of: duration))
        XCTAssertEqual(jump(1200, of: duration), 85)
        XCTAssertEqual(jump(1379, of: duration), 85)
        XCTAssertNil(jump(1380, of: duration))
    }

    func testJumpLengthDependsOnEpisode() {
        XCTAssertNil(jump(10, of: 0))
        XCTAssertNil(jump(10, of: 6 * 60))
        XCTAssertEqual(jump(10, of: 12 * 60), 55)
        XCTAssertNil(jump(241, of: 12 * 60))
        XCTAssertEqual(jump(500, of: 12 * 60), 85)
        XCTAssertEqual(jump(10, of: 20 * 60, isChinese: true), 95)
        XCTAssertNil(jump(240, of: 20 * 60, isChinese: true))
        XCTAssertEqual(jump(10, of: 50 * 60, isChinese: true), 85)
        XCTAssertEqual(jump(41 * 60, of: 50 * 60), 150)
    }

    func testOwnJumpLengthKeepsTheSameWindows() {
        XCTAssertEqual(jump(10, of: 24 * 60, setting: 120), 120)
        XCTAssertNil(jump(700, of: 24 * 60, setting: 120))
        XCTAssertNil(jump(10, of: 24 * 60, setting: 0))
    }

    func testJumpGivesWayToMarksOfTheSameKind() {
        let marks = SkipMarks(opening: SkipRange(start: 60, end: 150))
        XCTAssertNil(jump(10, of: 24 * 60, marks: marks))
        XCTAssertEqual(jump(1250, of: 24 * 60, marks: marks), 85)
    }

    func testRewindSettingMigration() throws {
        func decode(_ json: String) throws -> Int {
            try JSONDecoder().decode(PlayerSettings.self, from: Data(json.utf8)).rewindSeconds
        }
        XCTAssertEqual(try decode("{}"), -1)
        XCTAssertEqual(try decode(#"{"openingSkipSeconds": 85}"#), -1)
        XCTAssertEqual(try decode(#"{"openingSkipSeconds": 90}"#), 90)
        XCTAssertEqual(try decode(#"{"openingSkipSeconds": 0}"#), 0)
        XCTAssertEqual(try decode(#"{"openingSkipSeconds": 90, "rewindSeconds": 85}"#), 85)
        XCTAssertEqual(try decode(#"{"rewindSeconds": 900}"#), 180)
        for preset in PlayerSettings.rewindPresets {
            let data = try JSONEncoder().encode(PlayerSettings(rewindSeconds: preset))
            XCTAssertEqual(try JSONDecoder().decode(PlayerSettings.self, from: data).rewindSeconds, preset)
        }
    }

    // MARK: - Skipping without a press

    func testAutoSkipRules() throws {
        let json = """
        {"position": 1, "url": "https://example.com", "segments": {
          "opening": {"start": 10, "end": 20, "auto_skip": "never"},
          "opening_2": {"start": 30, "end": 40, "auto_skip": "setting"},
          "skip": {"start": 50, "end": 60},
          "skip_2": {"start": 70, "end": 80, "auto_skip": "always"},
          "skip_3": {"start": 90, "end": 95, "auto_skip": "setting"},
          "ending": {"start": 100, "end": 110, "auto_skip": "later"}
        }}
        """
        let marks = try XCTUnwrap(JSONDecoder().decode(Episode.self, from: Data(json.utf8)).skipMarks)
        func skipped(_ settings: PlayerSettings) -> [Bool] {
            marks.segments.map { $0.isSkippedAutomatically(settings) }
        }
        XCTAssertEqual(skipped(PlayerSettings()), [false, false, false, true, false, false])
        XCTAssertEqual(skipped(PlayerSettings(autoSkipOpening: true)), [false, true, false, true, false, false])
        XCTAssertEqual(
            skipped(PlayerSettings(autoSkipOpening: true, autoSkipEnding: true)),
            [false, true, false, true, true, true]
        )
        XCTAssertEqual(marks.segment(at: 72, duration: 200)?.autoSkip, .always)
    }

    // MARK: - Next episode

    func testNextEpisodeIsPreparedBeforeTheEnding() {
        let duration: TimeInterval = 24 * 60
        let marks = SkipMarks(ending: SkipRange(start: 1300, end: 1390))
        XCTAssertFalse(NextEpisodePreparation.isDue(at: 1239, duration: duration, marks: marks))
        XCTAssertTrue(NextEpisodePreparation.isDue(at: 1240, duration: duration, marks: marks))
        XCTAssertFalse(NextEpisodePreparation.isDue(at: 1139, duration: duration, marks: nil))
        XCTAssertTrue(NextEpisodePreparation.isDue(at: 1140, duration: duration, marks: nil))
        let early = SkipMarks(ending: SkipRange(start: 100, end: 190))
        XCTAssertFalse(NextEpisodePreparation.isDue(at: 700, duration: duration, marks: early))
        let late = SkipMarks(ending: SkipRange(start: 5000, end: 5100))
        XCTAssertTrue(NextEpisodePreparation.isDue(at: 1380, duration: duration, marks: late))
        XCTAssertFalse(NextEpisodePreparation.isDue(at: 10, duration: 0, marks: nil))
    }

    // MARK: - Preview frames

    private let storyboard = Storyboard(
        url: "https://example.com/a:1/tiles{index}.jpg",
        firstIndex: 1, indexDigits: 4, intervalMs: 5000, columns: 5, rows: 5
    )

    func testStoryboardFrames() {
        XCTAssertEqual(storyboard.frame(at: 0, duration: 1455), .init(sheet: 0, column: 0, row: 0))
        XCTAssertEqual(storyboard.frame(at: 34.9, duration: 1455), .init(sheet: 0, column: 1, row: 1))
        XCTAssertEqual(storyboard.frame(at: 125, duration: 1455), .init(sheet: 1, column: 0, row: 0))
        XCTAssertEqual(storyboard.frame(at: 1455, duration: 1455), .init(sheet: 11, column: 0, row: 3))
        XCTAssertEqual(storyboard.frame(at: 1000, duration: 0), .init(sheet: 8, column: 0, row: 0))
        XCTAssertNil(storyboard.frame(at: .nan, duration: 1455))
        XCTAssertEqual(storyboard.sheetURL(11)?.absoluteString, "https://example.com/a:1/tiles0012.jpg")
    }

    func testStoryboardRequest() async throws {
        var body = """
        {"code":0,"storyboard":{"url":"https://example.com/tiles{index}.jpg","first_index":1,"index_digits":4,
        "interval_ms":5000,"columns":5,"rows":5}}
        """
        let transport = MockHTTPTransport { HTTPResponse(statusCode: 200, url: $0.url, body: Data(body.utf8)) }
        let client = AnixClient(transport: transport)
        let value = try await client.storyboard(releaseId: 20601, sourceId: 3, position: 7)
        XCTAssertEqual(value?.columns, 5)
        XCTAssertEqual(transport.lastRequest?.url.path, "/episode/storyboard/20601/3/7")

        for empty in [
            #"{"code":0,"storyboard":null}"#, #"{"code":0}"#,
            #"{"code":0,"storyboard":{"url":"https://example.com/a.jpg","interval_ms":5000,"columns":5,"rows":5}}"#,
        ] {
            body = empty
            let none = try await client.storyboard(releaseId: 1, sourceId: 1, position: 1)
            XCTAssertNil(none)
        }
    }

    // MARK: - Errors

    func testFailureReasons() {
        func system(_ domain: String, _ code: Int, under: NSError? = nil) -> NSError {
            NSError(domain: domain, code: code, userInfo: under.map { [NSUnderlyingErrorKey: $0] } ?? [:])
        }
        let av = "AVFoundationErrorDomain"
        XCTAssertEqual(PlaybackFailure(nil), .unknown)
        XCTAssertEqual(PlaybackFailure(AnixError.networkError("", code: -1009)), .offline)
        XCTAssertEqual(PlaybackFailure(AnixError.networkError("", code: -1001)), .serverNotResponding)
        XCTAssertEqual(PlaybackFailure(AnixError.networkError("")), .noConnection)
        XCTAssertEqual(PlaybackFailure(AnixError.httpError(statusCode: 503, message: "")), .serverNotResponding)
        XCTAssertEqual(PlaybackFailure(AnixError.httpError(statusCode: 404, message: "")), .unavailable)
        XCTAssertEqual(PlaybackFailure(AnixError.resolverError("")), .unavailable)
        XCTAssertEqual(PlaybackFailure(system(NSURLErrorDomain, -1202)), .wrongDate)
        XCTAssertEqual(PlaybackFailure(system(av, -11800, under: system(NSURLErrorDomain, -1009))), .offline)
        XCTAssertEqual(PlaybackFailure(system(av, -11800, under: system("CoreMediaErrorDomain", -12660))), .unavailable)
        XCTAssertEqual(PlaybackFailure(system(av, -11821, under: system(NSOSStatusErrorDomain, -12909))), .damaged)
        XCTAssertEqual(PlaybackFailure(system(av, -11800, under: system(NSOSStatusErrorDomain, -1))), .unknown)
    }

    func testKodikReportsLostConnectionInsteadOfMissingLinks() async {
        let page = """
        <script>var urlParams = '{"d":"anixia"}';
        videoInfo.type = 'seria'; videoInfo.id = '1'; videoInfo.hash = 'aa';</script>
        """
        let transport = MockHTTPTransport { request in
            guard request.url.path.contains("seria") else { throw AnixError.networkError("", code: -1009) }
            return HTTPResponse(statusCode: 200, url: request.url, body: Data(page.utf8))
        }
        do {
            _ = try await KodikResolver(transport: transport).resolve(url: URL(string: "https://kodikplayer.com/seria/1/aa/720p")!)
            XCTFail("must fail")
        } catch {
            XCTAssertEqual(PlaybackFailure(error), .offline)
        }
    }

    // MARK: - Quality fallback

    func testLowerAndMatchingStreams() {
        func stream(_ height: Int?) -> ResolvedStream {
            ResolvedStream(url: URL(string: "https://example.com/\(height ?? 0)")!, quality: StreamQuality(height: height), isHLS: true)
        }
        let playback = ResolvedPlayback(streams: [360, 720, 480, nil].map(stream), resolverName: "")
        func lower(_ height: Int?) -> Int? {
            ResolvedPlayback.lowerStream(than: StreamQuality(height: height), in: playback.streams)?.quality.height
        }
        XCTAssertEqual(lower(720), 480)
        XCTAssertEqual(lower(480), 360)
        XCTAssertNil(lower(360))
        XCTAssertEqual(lower(nil), 480)
        XCTAssertEqual(playback.stream(matching: StreamQuality(height: 480))?.quality.height, 480)
        XCTAssertEqual(playback.stream(matching: StreamQuality(height: 1080))?.quality.height, 720)
        XCTAssertNil(playback.stream(matching: StreamQuality(height: nil))?.quality.height)
    }
}
