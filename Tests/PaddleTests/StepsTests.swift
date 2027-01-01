import XCTest
@testable import paddle

/// Several steps in one call. The live ones open links of a made-up type, which no app takes.
final class StepsTests: XCTestCase {
    func parse(_ list: [[String: Any]]) throws -> [Steps.Step] { try Steps.parse(list) }

    func message(_ run: () throws -> String) -> String {
        do { return "NO ERROR: " + (try run()) } catch let e as ToolError { return e.message } catch { return "\(error)" }
    }

    func testAListWithAMistakeDoesNothing() {
        let ok: [String: Any] = ["tool": "press", "label": "Next"]
        let bad: [Any?] = [nil, "press", [Any](), [ok, ["label": "Next"]], [ok, ["tool": "steps", "steps": [ok]]], [ok, ["tool": "read_window"]],
                           [ok, "press"], Array(repeating: ok, count: Steps.limit + 1)]
        for b in bad {
            XCTAssertThrowsError(try Steps.parse(b)) { XCTAssertTrue(($0 as? ToolError)?.message.contains("Nothing was done") ?? false) }
        }
        XCTAssertEqual(try Steps.parse(Array(repeating: ok, count: Steps.limit)).count, Steps.limit)
    }

    func testAShortcutCanBeAStepAndIsNamed() throws {
        XCTAssertEqual(try parse([["tool": "shortcut", "keys": "cmd+s", "app": "TextEdit"]])[0].summary, "shortcut \"cmd+s\"")
    }

    func testAllStepsInOrder() throws {
        var order: [String] = []
        let out = try Steps.run(try parse([["tool": "press", "label": "A"], ["tool": "open", "target": "B"]]), stopped: { nil }) { _, s in
            order.append(s.tool)
            return (Tools.screenNote + "\ndid \(s.tool)", false)
        }
        XCTAssertEqual(order, ["press", "open"])
        XCTAssertTrue(out.hasPrefix(Tools.screenNote))
        XCTAssertEqual(out.components(separatedBy: Tools.screenNote).count, 2)  // once
        XCTAssertTrue(out.contains("All 2 steps done.\n1. did press\n2. did open"))
    }

    func testStopsAtTheFirstRefusal() throws {
        let list = try parse([["tool": "press", "label": "A"], ["tool": "press", "label": "Send"], ["tool": "type_into", "id": "e3", "text": "secret"]])
        var n = 0
        let m = message { try Steps.run(list, stopped: { nil }) { i, _ in
            n += 1
            if i == 1 { throw ToolError(message: "the user said no") }
            return ("ok", false)
        } }
        XCTAssertEqual(n, 2)
        XCTAssertTrue(m.contains("Stopped at step 2 of 3.\nDone:\n1. ok\nStopped here:\n2. press \"Send\": the user said no\nNot done:\n3. type_into \"e3\" (6 characters)"), m)
        XCTAssertFalse(m.contains("secret"))
    }

    func testStopsWhenAStepVisiblyDoesNothingUnlessItIsTheLast() throws {
        let list = try parse([["tool": "press", "label": "A"], ["tool": "press", "label": "B"]])
        var n = 0
        XCTAssertTrue(message { try Steps.run(list, stopped: { nil }) { _, _ in n += 1; return ("nothing changed", true) } }.contains("Not done:\n2."))
        XCTAssertEqual(n, 1)
        XCTAssertNoThrow(try Steps.run(list, stopped: { nil }) { i, _ in ("x", i == 1) })
    }

    func testTheStopSwitchCountsBeforeEveryStep() throws {
        let list = try parse([["tool": "press", "label": "A"], ["tool": "press", "label": "B"]])
        var n = 0
        let m = message { try Steps.run(list, stopped: { n == 1 ? "Paddle was stopped" : nil }) { _, _ in n += 1; return ("ok", false) } }
        XCTAssertEqual(n, 1)
        XCTAssertTrue(m.contains("Done:\n1. ok\nReason: Paddle was stopped.\nNot done:\n2. press \"B\""), m)
    }

    // MARK: with the real server

    let dialogs = DialogTests()
    func open(_ t: String) -> [String: Any] { ["tool": "open", "target": t] }

    func testEveryStepThatNeedsAYesAsksAndANoEndsIt() {
        let home = TempDir()
        let s = DialogTests.Live(home: home.url, capabilities: dialogs.form)
        _ = s.next()
        // Claude's own confirmed does not count in a step either.
        s.call(1, "steps", ["steps": [open("paddle-test-nobody:1").merging(["confirmed": true]) { a, _ in a }, open("paddle-test-nobody:2")]])
        let q = s.next()
        XCTAssertEqual(q?["method"] as? String, "elicitation/create")
        s.send(["id": q?["id"] ?? "missing", "result": ["action": "decline"]])
        let reply = dialogs.text(s.next())
        XCTAssertTrue(reply.contains("Stopped at step 1 of 2"), reply)
        XCTAssertTrue(reply.contains("Not done:\n2. open \"paddle-test-nobody:2\""), reply)
        XCTAssertNil(s.next(0.3))  // no second question
        s.close()
        let log = dialogs.log(home)
        XCTAssertTrue(log.contains("the user said no to opening paddle-test-nobody:1"))
        XCTAssertFalse(log.contains("nobody:2"))
    }

    func testWithoutADialogAStepNeedsItsOwnYes() {
        let home = TempDir()
        let s = DialogTests.Live(home: home.url, capabilities: [:])
        _ = s.next()
        s.call(1, "steps", ["confirmed": true, "steps": [open("tel:+3220000000")]])
        XCTAssertTrue(dialogs.text(s.next()).contains("needs the user's yes first"))
        s.close()
    }

    func testStoppingWhileTheQuestionIsOpenEndsTheSteps() {
        let home = TempDir()
        let s = DialogTests.Live(home: home.url, capabilities: dialogs.form)
        _ = s.next()
        s.call(1, "steps", ["steps": [open("paddle-test-nobody:1"), open("paddle-test-nobody:2")]])
        let q = s.next()
        _ = runPaddle(["stop"], home: home.url)
        s.send(["id": q?["id"] ?? "missing", "result": ["action": "accept", "content": ["answer": "Yes, do it"]] as [String: Any]])
        XCTAssertTrue(dialogs.text(s.next()).contains("was stopped"))
        s.close()
        XCTAssertFalse(dialogs.log(home).contains("nobody:2"))
    }

    func testACallTakenBackStopsBeforeTheNextStep() {
        let home = TempDir()
        let s = DialogTests.Live(home: home.url, capabilities: dialogs.form)
        _ = s.next()
        // Taken back before the first step, or while its question is open: either way nothing goes on.
        s.call(1, "steps", ["steps": [open("paddle-test-nobody:1")]])
        s.send(["method": "notifications/cancelled", "params": ["requestId": 1]])
        var last: [String: Any]?
        while let m = s.next(0.5) { last = m }
        XCTAssertTrue(dialogs.text(last).contains("Claude Code took the request back"), "\(last ?? [:])")
        s.close()
        XCTAssertFalse(dialogs.log(home).contains("said yes"))
    }
}
