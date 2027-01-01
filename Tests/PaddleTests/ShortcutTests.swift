import XCTest
@testable import paddle

/// Keyboard shortcuts: reading what Claude gives, and finding the menu item that has it.
final class ShortcutTests: XCTestCase {
    func testWaysToWriteOne() {
        let save = Shortcut(key: .character("S"), modifiers: 0)
        for t in ["cmd+s", "Command + S", "⌘S", "⌘+s", " CMD+S "] { XCTAssertEqual(Shortcut.parse(t), save, t) }
        let saveAs = Shortcut(key: .character("S"), modifiers: Shortcut.shift)
        for t in ["cmd+shift+s", "shift+cmd+S", "⇧⌘S"] { XCTAssertEqual(Shortcut.parse(t), saveAs, t) }
        XCTAssertEqual(Shortcut.parse("ctrl+alt+cmd+space"), Shortcut(key: .code(49), modifiers: Shortcut.option + Shortcut.control))
        XCTAssertEqual(Shortcut.parse("cmd++"), Shortcut(key: .character("+"), modifiers: 0))
        XCTAssertEqual(Shortcut.parse("⌘+"), Shortcut(key: .character("+"), modifiers: 0))
        XCTAssertEqual(Shortcut.parse("cmd+-"), Shortcut(key: .character("-"), modifiers: 0))
        XCTAssertEqual(Shortcut.parse("cmd+backspace"), Shortcut(key: .code(51), modifiers: 0))
        XCTAssertEqual(Shortcut.parse("ctrl+tab"), Shortcut(key: .code(48), modifiers: Shortcut.control + Shortcut.noCommand))
        XCTAssertEqual(Shortcut.parse("F5"), Shortcut(key: .code(96), modifiers: Shortcut.noCommand))
    }

    func testWhatIsNotOne() {
        for t in ["", "s", "shift+s", "+", "cmd", "cmd+", "cmd+save", "cmd+cmd+s", "⌘⌘S", "cmd+k cmd+s", "hello", "cmd+s+x"] {
            XCTAssertNil(Shortcut.parse(t), t)
        }
    }

    func testMatchingAMenuItem() throws {
        let save = try XCTUnwrap(Shortcut.parse("cmd+s"))
        XCTAssertTrue(save.matches(character: "S", code: nil, modifiers: 0))
        XCTAssertTrue(save.matches(character: "s", code: 1, modifiers: nil))
        XCTAssertFalse(save.matches(character: "S", code: nil, modifiers: 1))   // Save As
        XCTAssertFalse(save.matches(character: "S", code: nil, modifiers: 8))   // S without command
        XCTAssertFalse(save.matches(character: nil, code: nil, modifiers: 0))   // no shortcut at all
        XCTAssertFalse(save.matches(character: "", code: 0, modifiers: 0))
        let bin = try XCTUnwrap(Shortcut.parse("cmd+delete"))
        XCTAssertTrue(bin.matches(character: "\u{8}", code: 51, modifiers: 0))
        XCTAssertTrue(bin.matches(character: nil, code: 51, modifiers: 0))
        XCTAssertFalse(bin.matches(character: "S", code: 51, modifiers: 0))
    }
}
