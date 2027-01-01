import ApplicationServices
import XCTest
@testable import paddle

/// The same element is not pressed a fourth time when three presses changed nothing.
final class StuckPressesTests: XCTestCase {
    let here = StuckPresses.Place(window: element(1), page: "https://a.example/")
    var dead: [AXUIElement] = []

    func alive(_ e: AXUIElement) -> Bool { !dead.contains { CFEqual($0, e) } }
    func refuses(_ s: StuckPresses, _ n: Int, _ what: String = "button \"New\"", at place: StuckPresses.Place? = nil) -> Bool {
        s.refuses(element(n), pid: 10, what: what, isAlive: alive) { place ?? here }
    }
    func press(_ s: inout StuckPresses, _ n: Int, times: Int = 1, _ what: String = "button \"New\"") {
        for _ in 0..<times { s.nothing(element(n), pid: 10, what: what, place: here, isAlive: alive) }
    }

    func testRefusesTheFourthPress() {
        var s = StuckPresses()
        for _ in 0..<3 {
            XCTAssertFalse(refuses(s, 5))
            press(&s, 5)
        }
        XCTAssertTrue(refuses(s, 5))
        XCTAssertFalse(refuses(s, 6))  // another button with the same label
    }

    func testAChangeInTheAppStartsAgain() {
        var s = StuckPresses()
        press(&s, 5, times: 3)
        s.changed(99)
        XCTAssertTrue(refuses(s, 5))
        s.changed(10)
        XCTAssertFalse(refuses(s, 5))
    }

    func testAnotherPageStartsAgain() {
        var s = StuckPresses()
        press(&s, 5, times: 3)
        let there = StuckPresses.Place(window: element(1), page: "https://a.example/two")
        XCTAssertFalse(refuses(s, 5, at: there))
        s.nothing(element(5), pid: 10, what: "button \"New\"", place: there, isAlive: alive)
        XCTAssertFalse(refuses(s, 5, at: there))
    }

    func testAnElementThatWasBuiltAgainKeepsItsCount() {
        var s = StuckPresses()
        press(&s, 5, times: 2)
        dead = [element(5)]
        press(&s, 7)
        XCTAssertTrue(refuses(s, 7))
        XCTAssertFalse(refuses(s, 8, "button \"Other\""))
    }
}
