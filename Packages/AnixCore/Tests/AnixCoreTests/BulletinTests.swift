import XCTest
@testable import AnixCore

final class BulletinTests: XCTestCase {
    private let decoder = JSONDecoder()

    func testTogglesDecodeSnowfallAndBulletins() throws {
        let json = """
        {"minVersionCode": 21060120, "snowfall": true, "searchBarIconUrl": "",
         "bulletins": [{"id": 3, "title": "Итоги года", "text": "Смотрите, что вы посмотрели"}]}
        """
        let toggles = try decoder.decode(ConfigTogglesResponse.self, from: Data(json.utf8))
        XCTAssertTrue(toggles.snowfall)
        let list = Bulletin.parseList(toggles.bulletins)
        XCTAssertEqual(list.map(\.id), [3])
        XCTAssertEqual(list.first?.title, "Итоги года")
    }

    func testBulletinsResponseDecodesRefreshSeconds() throws {
        let json = #"{"bulletins":[],"refresh_seconds":60,"code":0}"#
        let response = try decoder.decode(ConfigBulletinsResponse.self, from: Data(json.utf8))
        XCTAssertEqual(response.refreshSeconds, 60)
        XCTAssertEqual(Bulletin.parseList(response.bulletins), [])
    }

    func testParseFullCardLikeAnixart() throws {
        let json = """
        [{
          "id": 12,
          "title": "  Итоги 2026  ",
          "text": "Ваш год в аниме",
          "icon": {"url": "https://s.example/icon.png", "tint": true, "badge": false},
          "accent_light": "#6750A4", "accent_dark": "D0BCFF",
          "surface": "glass", "surface_dark": "solid",
          "stroke": {"width": 40, "color": "#FFFFFF", "style": "dotted", "dash": 0.1},
          "action": {"type": 5, "value": "https://anixart-app.com/recap"},
          "buttons": [
            {"text": "Смотреть", "style": "tonal", "action": {"type": 5, "value": "https://a"}},
            {"text": "Без действия"},
            {"text": "Позже", "action": {"type": 6}},
            {"text": "Лишняя", "action": {"type": 1, "value": "x"}}
          ],
          "dismiss_hours": 24,
          "ends_at": 1798761600
        }, {"id": 0, "title": "Без id"}, {"id": 5}]
        """
        let list = Bulletin.parseList(JSONValue.parse(json))
        XCTAssertEqual(list.count, 1)
        let card = try XCTUnwrap(list.first)
        XCTAssertEqual(card.title, "Итоги 2026")
        XCTAssertEqual(card.icon, Bulletin.Icon(url: "https://s.example/icon.png", tint: true, badge: false))
        XCTAssertEqual(card.surface, "tonal")
        XCTAssertEqual(card.surfaceDark, "solid")
        XCTAssertEqual(card.stroke?.width, 12)
        XCTAssertEqual(card.stroke?.style, "dotted")
        XCTAssertEqual(card.stroke?.dash, 0.5)
        XCTAssertEqual(card.stroke?.gap, 4)
        XCTAssertEqual(card.action, Bulletin.Action(type: 5, value: "https://anixart-app.com/recap"))
        XCTAssertEqual(card.buttons.map(\.text), ["Смотреть", "Позже"])
        XCTAssertEqual(card.buttons.map(\.style), ["tonal", "filled"])
        XCTAssertTrue(card.isDismissible)
        XCTAssertEqual(card.dismissHours, 24)
        XCTAssertEqual(card.endsAt, 1_798_761_600)
    }

    func testUnknownActionTypeIsDropped() {
        let card = Bulletin.parse(JSONValue.parse(#"{"id":1,"text":"t","action":{"type":9}}"#)!)
        XCTAssertNotNil(card)
        XCTAssertNil(card?.action)
    }

    func testActiveSkipsEndedAndHiddenCards() {
        let list = Bulletin.parseList(JSONValue.parse("""
        [{"id": 1, "text": "ended", "ends_at": 100},
         {"id": 2, "text": "hidden"},
         {"id": 3, "text": "shown"}]
        """))
        let now: Int64 = 200_000
        let active = BulletinSchedule.active(list, dismissals: [2: now + 1], nowMillis: now)
        XCTAssertEqual(active?.id, 3)
        XCTAssertEqual(BulletinSchedule.active(list, dismissals: [2: now], nowMillis: now)?.id, 2)
    }

    func testDismissStoresUntilAndRoundTrips() throws {
        let card = try XCTUnwrap(Bulletin.parse(JSONValue.parse(#"{"id":7,"text":"t","dismiss_hours":2}"#)!))
        let forever = try XCTUnwrap(Bulletin.parse(JSONValue.parse(#"{"id":8,"text":"t"}"#)!))
        let now: Int64 = 1_000
        var dismissals = BulletinSchedule.dismiss(card, in: [1: 500, 2: 5_000], nowMillis: now)
        dismissals = BulletinSchedule.dismiss(forever, in: dismissals, nowMillis: now)
        XCTAssertEqual(dismissals, [2: 5_000, 7: now + 7_200_000, 8: Int64.max])
        let text = BulletinSchedule.encodeDismissals(dismissals)
        XCTAssertEqual(text, "8:\(Int64.max);7:\(now + 7_200_000);2:5000")
        XCTAssertEqual(BulletinSchedule.decodeDismissals(text), dismissals)
    }

    func testDismissKeepsFiftyNewest() throws {
        var dismissals: [Int64: Int64] = [:]
        for id in 1...60 { dismissals[Int64(id)] = Int64.max }
        let card = try XCTUnwrap(Bulletin.parse(JSONValue.parse(#"{"id":61,"text":"t"}"#)!))
        let result = BulletinSchedule.dismiss(card, in: dismissals, nowMillis: 0)
        XCTAssertEqual(result.count, 50)
        XCTAssertEqual(result.keys.min(), 12)
    }

    func testCanonicalStringIsStable() {
        let a = JSONValue.parse(#"{"b":1,"a":[true,null,"x"]}"#)
        let b = JSONValue.parse(#"{"a":[true,null,"x"],"b":1}"#)
        XCTAssertEqual(a?.canonicalString, b?.canonicalString)
    }
}
