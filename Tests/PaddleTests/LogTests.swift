import XCTest
@testable import paddle

final class LogTests: XCTestCase {
    func testControlCharactersAreEscaped() {
        XCTAssertEqual(Log.escaped("plain text, ü and 😀"), "plain text, ü and 😀")
        XCTAssertEqual(Log.escaped("a\nb"), "a\\u{a}b")
        XCTAssertEqual(Log.escaped("a\r\nb"), "a\\u{d}\\u{a}b")
        XCTAssertEqual(Log.escaped("\u{1b}]0;X\u{07}"), "\\u{1b}]0;X\\u{7}")
        XCTAssertEqual(Log.escaped("x\u{2028}y\u{2029}z"), "x\\u{2028}y\\u{2029}z")
        XCTAssertEqual(Log.escaped("rtl\u{202e}txt"), "rtl\\u{202e}txt")
        XCTAssertFalse(Log.escaped("Next\n2026-12-18T10:00:00Z press button \"Send\" confirmed").contains("\n"))
    }
}
