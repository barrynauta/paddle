import ApplicationServices
import XCTest
@testable import paddle

/// Stand-ins for elements: made for a process number that need not exist, and never asked anything.
func element(_ n: Int) -> AXUIElement { AXUIElementCreateApplication(pid_t(900_000 + n)) }
func item(_ n: Int, _ text: String) -> Screen.Item { Screen.Item(text: text, element: element(n)) }

/// When a press may be followed by a real click, and when that click is held back. No test makes a click.
final class RealClickTests: XCTestCase {
    // MARK: did the press work?

    func judge(_ error: AXError = .success, offers: Bool = true, web: Bool = true, may: Bool = true,
               _ edit: (inout Screen.Change) -> Void = { _ in }) -> PressVerdict {
        var c = Screen.Change()
        edit(&c)
        return PressVerdict.judge(error: error, offersPress: offers, change: c, inWebPage: web, mayRepeat: may)
    }

    func testAnyChangeMeansThePressWorked() {
        let edits: [(inout Screen.Change) -> Void] = [
            { $0.appeared = [0] }, { $0.gone = ["x"] }, { $0.otherWindow = true }, { $0.otherPage = true },
            { $0.focusMoved = true }, { $0.windowsChanged = true }, { $0.leftFront = true }, { $0.copied = true },
        ]
        for e in edits {
            XCTAssertEqual(judge(.success, e), .worked)
            XCTAssertEqual(judge(.cannotComplete, e), .worked)
        }
    }

    func testClicksOnlyWhenThePressCertainlyDidNothing() {
        XCTAssertEqual(judge(), .clickInstead)
        XCTAssertEqual(judge(.actionUnsupported, offers: false, web: false, may: false), .clickInstead)
    }

    func testWhenItCannotTellItDoesNotClick() {
        let unclear = [judge(web: false), judge(may: false), judge(.success, { $0.compared = false }), judge(.cannotComplete), judge(.failure),
                       judge(.invalidUIElement), judge(.actionUnsupported, offers: true)]
        for v in unclear { if case .unsure = v {} else { XCTFail("\(v)") } }
    }

    func testWhichElementsMayBeTriedTwice() {
        func may(_ role: String, _ label: String?, inner: String? = nil, free: Bool = false) -> Bool {
            Gate.mayRepeat(role: role, subrole: nil, label: label, inner: inner, why: free ? nil : "a reason")
        }
        XCTAssertTrue(may("AXButton", "New"))
        XCTAssertTrue(may("AXButton", "Open…"))
        XCTAssertTrue(may("AXLink", "Pricing", free: true))
        for l in ["Save", "Send", "Copy", "Next", "Submit", "Create", "Add", "Pay", "OK", "Nieuw", "New order", "", nil] {
            XCTAssertFalse(may("AXButton", l), l ?? "nil")
        }
        XCTAssertFalse(may("AXButton", "New", inner: "Delete everything"))
        XCTAssertFalse(may("AXCheckBox", "Dark mode"))
        XCTAssertFalse(may("AXLink", "Run"))  // a link that needed a yes
        XCTAssertFalse(may("AXLink", "Delete", free: true))
    }

    // MARK: the click itself

    /// A click with everything in order; each test puts one thing wrong.
    func click(_ edit: (inout RealClick) -> Void = { _ in }) -> (why: String?, at: [CGPoint]) {
        var at: [CGPoint] = []
        var c = RealClick(frame: { CGRect(x: 100, y: 200, width: 40, height: 20) }, isOnTop: { _ in true }, appInFront: { true },
                          unchanged: { true }, stopped: { false }, mouseIsDown: { false }, click: { at.append($0); return true })
        edit(&c)
        let why = c.run()
        return (why, at)
    }

    func testClicksOnceInTheMiddle() {
        let r = click()
        XCTAssertNil(r.why)
        XCTAssertEqual(r.at, [CGPoint(x: 120, y: 210)])
    }

    func testEveryDoubtHoldsTheClickBack() {
        let wrong: [(String, (inout RealClick) -> Void)] = [
            ("stopped", { $0.stopped = { true } }),
            ("not in front", { $0.appInFront = { false } }),
            ("no frame", { $0.frame = { nil } }),
            ("empty frame", { $0.frame = { CGRect(x: 1, y: 1, width: 0, height: 0) } }),
            ("endless frame", { $0.frame = { CGRect(x: 0, y: 0, width: CGFloat.infinity, height: 5) } }),
            ("covered", { $0.isOnTop = { _ in false } }),
            ("dragging", { $0.mouseIsDown = { true } }),
            ("changed", { $0.unchanged = { false } }),
        ]
        for (name, edit) in wrong {
            let r = click(edit)
            XCTAssertNotNil(r.why, name)
            XCTAssertEqual(r.at, [], name)
        }
    }

    func testThePlaceIsAskedAgainRightBeforeTheClick() {
        var n: CGFloat = 0
        let moving = click { $0.frame = { n += 1; return CGRect(x: 100 + n, y: 0, width: 10, height: 10) } }
        XCTAssertEqual(moving.why, "it is moving")
        XCTAssertEqual(moving.at, [])
    }

    func testStoppedOrLeftBehindWhileChecking() {
        var asked = 0
        let left = click { $0.appInFront = { asked += 1; return asked == 1 } }
        XCTAssertEqual(left.at, [])
        var looked = 0
        let stopped = click { $0.stopped = { looked += 1; return looked > 1 } }
        XCTAssertEqual(stopped.why, "Paddle was stopped")
        XCTAssertEqual(stopped.at, [])
    }
}
