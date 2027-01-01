import ApplicationServices
import XCTest
@testable import paddle

/// Comparing a window before and after an action.
final class ScreenTests: XCTestCase {
    func screen(_ items: [Screen.Item], window: Int = 1, page: String? = nil) -> Screen {
        var s = Screen()
        s.window = element(window)
        s.active = s.window
        s.page = page
        s.items = items
        s.frontPid = 10
        s.windows = 1
        return s
    }

    func testAppearedAndGone() {
        let a = [item(1, "button \"New\""), item(2, "text \"Empty\""), item(3, "field = \"a\"")]
        let b = [item(1, "button \"New\""), item(4, "text \"Page\""), item(3, "field = \"b\"")]
        let d = Screen.difference(a, b)
        XCTAssertEqual(d.appeared, [1, 2])
        XCTAssertEqual(d.gone, ["text \"Empty\"", "field = \"a\""])
    }

    func testNothingChanged() {
        let a = [item(1, "x"), item(2, "x"), item(3, "y")]
        XCTAssertFalse(screen(a).change(to: screen(a), pid: 10).any)
        // The page built the same things again, in another order.
        XCTAssertFalse(screen(a).change(to: screen([item(7, "y"), item(8, "x"), item(9, "x")]), pid: 10).any)
    }

    func testOneOfTwoWithTheSameText() {
        let a = [item(1, "row"), item(2, "row")]
        XCTAssertEqual(Screen.difference(a, [item(2, "row")]).gone, ["row"])
        // The new one is the element that was not there before, not simply the last.
        XCTAssertEqual(Screen.difference(a, [item(1, "row"), item(9, "row"), item(2, "row")]).appeared, [1])
    }

    func testAnotherWindowOrPageIsNotCompared() {
        let a = screen([item(1, "x")], page: "https://a.example/one")
        let w = a.change(to: screen([item(2, "y")], window: 2, page: "https://a.example/one"), pid: 10)
        XCTAssertTrue(w.otherWindow)
        XCTAssertEqual(w.appeared, [])
        let p = a.change(to: screen([item(2, "y")], page: "https://a.example/two"), pid: 10)
        XCTAssertTrue(p.otherPage)
        XCTAssertEqual(p.appeared, [])
    }

    func testAWindowReadOnlyInPartProvesNothing() {
        let a = screen([item(1, "x")])
        var b = screen([item(2, "y")])
        b.complete = false
        let c = a.change(to: b, pid: 10)
        XCTAssertFalse(c.compared)
        XCTAssertFalse(c.any)
    }

    func testFocusAndFront() {
        let a = screen([])
        var b = a
        b.focus = element(5)
        XCTAssertTrue(a.change(to: b, pid: 10).focusMoved)
        XCTAssertFalse(a.change(to: b, pid: 10) { CFEqual($0, element(5)) }.any)  // only onto the pressed element
        b = a
        b.frontPid = 77
        XCTAssertTrue(a.change(to: b, pid: 10).leftFront)
        XCTAssertFalse(a.change(to: b, pid: 77).any)  // the app acted on came to the front
        b = a
        b.clipboard = 3
        XCTAssertTrue(a.change(to: b, pid: 10).copied)
    }

    // MARK: the text after an action

    func testTheReportHasALimit() {
        XCTAssertEqual(Report.fitting(Array(repeating: "x", count: 500)), Report.maxItems)
        XCTAssertEqual(Report.fitting(Array(repeating: String(repeating: "x", count: 300), count: 50), items: 50, chars: 1000), 3)
        XCTAssertEqual(Report.fitting([]), 0)
        XCTAssertEqual(Report.list("Gone", [], of: 0), "")
        XCTAssertEqual(Report.list("Gone", ["a", "b"], of: 2), "Gone (2):\na\nb")
        XCTAssertTrue(Report.list("Appeared", ["a"], of: 9).hasSuffix("(and 8 more; read_window shows the whole window)"))
    }
}
