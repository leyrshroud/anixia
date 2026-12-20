import XCTest
@testable import AnixCore

final class HTMLTextTests: XCTestCase {
    func testLineBreaksAndEntities() {
        XCTAssertEqual(
            HTMLText.plain("Премьера в апреле.<br>Больше подробностей сообщат позже."),
            "Премьера в апреле.\nБольше подробностей сообщат позже."
        )
        XCTAssertEqual(HTMLText.plain("a<br/>b<BR />c"), "a\nb\nc")
        XCTAssertEqual(HTMLText.plain("&laquo;Тест&raquo; &amp; &#171;ещё&#187; &#x2014; ок"), "«Тест» & «ещё» — ок")
        XCTAssertEqual(HTMLText.plain("Без&nbsp;разрыва"), "Без разрыва")
    }

    func testParagraphsListsAndFormattingTags() {
        XCTAssertEqual(HTMLText.plain("<p>Первый</p><p>Второй</p>"), "Первый\n\nВторой")
        XCTAssertEqual(HTMLText.plain("Список:<ul><li>один</li><li>два</li></ul>"), "Список:\n\n• один\n• два")
        XCTAssertEqual(HTMLText.plain("<b>Жирный</b> и <i>курсив</i>"), "Жирный и курсив")
    }

    func testUserTextWithAngleBracketsSurvives() {
        XCTAssertEqual(HTMLText.plain("Я <3 это аниме"), "Я <3 это аниме")
        XCTAssertEqual(HTMLText.plain("a < b > c"), "a < b > c")
        XCTAssertEqual(HTMLText.plain("<unknown>тег</unknown>"), "<unknown>тег</unknown>")
        XCTAssertEqual(HTMLText.plain("Tom & Jerry"), "Tom & Jerry")
    }

    func testLinksAreTokenized() {
        let tokens = HTMLText.tokenize(#"Смотрите <a href="https://anixart-app.com/rules/">правила</a>."#)
        XCTAssertEqual(tokens, [
            .text("Смотрите "),
            .tag(name: "a", isClosing: false, href: URL(string: "https://anixart-app.com/rules/")),
            .text("правила"),
            .tag(name: "a", isClosing: true, href: nil),
            .text("."),
        ])
    }

    func testContainsMarkup() {
        XCTAssertTrue(HTMLText.containsMarkup("a<br>b"))
        XCTAssertTrue(HTMLText.containsMarkup("&quot;x&quot;"))
        XCTAssertFalse(HTMLText.containsMarkup("Я <3 & ты"))
        XCTAssertFalse(HTMLText.containsMarkup("просто текст"))
    }
}
