import XCTest
@testable import paddle

/// type_into: which text and which targets need a yes or are refused.
final class TypingGateTests: XCTestCase {
    func testKeyboardText() {
        XCTAssertNil(Gate.keyboardText("hello"))
        XCTAssertNil(Gate.keyboardText("Ce faci? Șterge 😀 emoji"))
        XCTAssertNil(Gate.keyboardText(""))
        for t in ["hi\nthere", "hi\r", "a\tb", "x\u{2028}y", "x\u{2029}y", "esc\u{1b}[0m", "bell\u{07}", "nul\u{0}"] {
            XCTAssertNotNil(Gate.keyboardText(t), t.debugDescription)
        }
    }

    func testOnlyTextRoles() {
        for r in ["AXTextField", "AXTextArea", "AXSearchField", "AXComboBox"] {
            XCTAssertNil(Gate.typeTarget(role: r, hasTextRange: false, bundle: "com.apple.notes", host: nil, ancestor: false), r)
        }
        for r in ["AXButton", "AXCheckBox", "AXSlider", "AXRadioButton", "AXPopUpButton", "AXRow", "AXLink"] {
            XCTAssertNotNil(Gate.typeTarget(role: r, hasTextRange: false, bundle: "com.apple.notes", host: nil, ancestor: false), r)
        }
        // A web view's editable area that reports a text selection counts as text.
        XCTAssertNil(Gate.typeTarget(role: "AXGroup", hasTextRange: true, bundle: "com.google.chrome", host: nil, ancestor: false))
    }

    func testNeverIntoTerminalsEditorsOrClaudesHost() {
        for b in ["com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "com.mitchellh.ghostty",
                  "com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92", "dev.zed.Zed", "com.openai.codex",
                  "com.anthropic.claudefordesktop", "com.jetbrains.pycharm"] {
            XCTAssertNotNil(Gate.typeTarget(role: "AXTextArea", hasTextRange: true, bundle: b, host: nil, ancestor: false), b)
        }
        XCTAssertNotNil(Gate.typeTarget(role: "AXTextArea", hasTextRange: true, bundle: "com.example.newterm", host: "com.example.newterm", ancestor: false))
        XCTAssertNotNil(Gate.typeTarget(role: "AXTextArea", hasTextRange: true, bundle: "com.example.other", host: nil, ancestor: true))
        XCTAssertNil(Gate.typeTarget(role: "AXTextArea", hasTextRange: true, bundle: "com.apple.mail", host: "com.apple.terminal", ancestor: false))
    }

    func testHostBundleFromTheEnvironment() {
        // Whatever runs the tests (Terminal, Xcode, CI), the answer is lowercased or nil.
        if let h = Gate.hostBundle { XCTAssertEqual(h, h.lowercased()) }
    }

    func testExpectBindsTheYesToALabel() {
        XCTAssertTrue(Gate.matches(expect: "Send", labels: ["Send", nil]))
        XCTAssertTrue(Gate.matches(expect: "send…", labels: [nil, "  Send  "]))
        XCTAssertTrue(Gate.matches(expect: "Delete", labels: ["Trash", "Delete"]))
        XCTAssertFalse(Gate.matches(expect: "Send", labels: ["Delete", "Remove"]))
        XCTAssertFalse(Gate.matches(expect: "Send", labels: ["Send later"]))
        XCTAssertFalse(Gate.matches(expect: "", labels: [""]))
        XCTAssertFalse(Gate.matches(expect: "Send", labels: [nil]))
    }

    func testIsAncestorOfOwnParent() {
        XCTAssertTrue(Gate.isAncestor(getppid()))
        XCTAssertFalse(Gate.isAncestor(getpid()))
        XCTAssertFalse(Gate.isAncestor(999_999))
    }
}
