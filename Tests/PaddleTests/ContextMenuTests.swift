import XCTest
@testable import paddle

/// show_menu: which items need the user's yes, and how a path finds its item.
final class ContextMenuTests: XCTestCase {
    func testItemsThatActNeedYes() {
        for l in ["Open", "Move to Bin", "Move to Trash", "Rename", "Duplicate", "Compress “alpha.txt”", "Get Info",
                  "Share…", "Paste", "Cut", "Delete…", "Make Alias", "Verplaats naar prullenmand", ""] {
            XCTAssertNotNil(Gate.menu(label: l), l)
        }
    }

    func testReadingItemsAreFreeButNotInATerminal() {
        for l in ["Copy", "Select All", "Find…", "Reload"] {
            XCTAssertNil(Gate.menu(label: l), l)
            XCTAssertNotNil(Gate.menu(label: l, inTerminal: true), l)
        }
        // Starts with a free word, but is another item.
        XCTAssertNotNil(Gate.menu(label: "Copy to Other Pane"))
    }

    func testPathParts() {
        XCTAssertEqual(MenuPath.parts("Open With > Preview"), ["Open With", "Preview"])
        XCTAssertEqual(MenuPath.parts(" Copy "), ["Copy"])
        XCTAssertEqual(MenuPath.parts(" > "), [])
    }

    func testFindingAnItem() {
        let titles = ["Open", "Open With", "", "Move to Bin", "Share…", "Copy", "Copy “a.txt” as Pathname"]
        XCTAssertEqual(MenuPath.index(of: "open", in: titles), 0)      // exact wins over prefix
        XCTAssertEqual(MenuPath.index(of: "Copy", in: titles), 5)
        XCTAssertEqual(MenuPath.index(of: "Share", in: titles), 4)     // the … may be left out
        XCTAssertEqual(MenuPath.index(of: "Move", in: titles), 3)
        XCTAssertNil(MenuPath.index(of: "Op", in: titles))             // two fit
        XCTAssertNil(MenuPath.index(of: "Delete", in: titles))
        XCTAssertNil(MenuPath.index(of: "…", in: titles))
    }
}
