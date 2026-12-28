import Foundation
import XCTest
@testable import paddle

/// The dialog: a client that can show a form gets the question, and only its yes counts. The action used is
/// opening a link of a made-up type: it needs a yes, and no app takes it, so nothing on the desktop is touched.
final class DialogTests: XCTestCase {
    /// A running server that a test talks to line by line.
    final class Live {
        let process = Process()
        private let input = Pipe(), output = Pipe()
        private var buffer = Data()

        init(home: URL, capabilities: [String: Any]) {
            process.executableURL = paddleBinary
            process.environment = ["PADDLE_HOME": home.path, "PATH": "/usr/bin:/bin", "HOME": home.path]
            process.standardInput = input
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            try! process.run()
            send(["id": 0, "method": "initialize", "params": ["protocolVersion": "2025-11-25", "capabilities": capabilities] as [String: Any]])
        }

        func send(_ m: [String: Any]) {
            let d = try! JSONSerialization.data(withJSONObject: m.merging(["jsonrpc": "2.0"]) { a, _ in a })
            input.fileHandleForWriting.write(d + Data("\n".utf8))
        }

        func call(_ id: Int, _ name: String, _ arguments: [String: Any]) {
            send(["id": id, "method": "tools/call", "params": ["name": name, "arguments": arguments] as [String: Any]])
        }

        /// The next line, or nil when none comes in time.
        func next(_ seconds: Double = 5) -> [String: Any]? {
            let end = Date().addingTimeInterval(seconds)
            let fd = output.fileHandleForReading.fileDescriptor
            while true {
                if let cut = buffer.firstIndex(of: 10) {
                    let line = Data(buffer[buffer.startIndex..<cut])
                    buffer = Data(buffer[(cut + 1)...])
                    return (try? JSONSerialization.jsonObject(with: line)) as? [String: Any]
                }
                let left = end.timeIntervalSinceNow
                guard left > 0 else { return nil }
                var p = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
                guard poll(&p, 1, Int32(left * 1000) + 1) > 0 else { return nil }
                let d = output.fileHandleForReading.availableData
                if d.isEmpty { return nil }
                buffer.append(d)
            }
        }

        func close() { try? input.fileHandleForWriting.close(); process.waitUntilExit() }
    }

    let form: [String: Any] = ["elicitation": ["form": [String: Any](), "url": [String: Any]()]]

    func text(_ m: [String: Any]?) -> String {
        (((m?["result"] as? [String: Any])?["content"] as? [[String: Any]])?.first?["text"] as? String) ?? ""
    }

    func log(_ home: TempDir) -> String {
        (try? String(contentsOf: home.url.appendingPathComponent("Library/Logs/paddle/actions.log"), encoding: .utf8)) ?? ""
    }

    /// Asks to open a link type no app handles, and answers the question.
    func run(_ answer: [String: Any], arguments: [String: Any] = [:]) -> (reply: String, log: String, question: [String: Any]?) {
        let home = TempDir()
        let s = Live(home: home.url, capabilities: form)
        _ = s.next()
        s.call(1, "open", ["target": "paddle-test-nobody:hello"].merging(arguments) { a, _ in a })
        let q = s.next()
        s.send(["id": q?["id"] ?? "missing"].merging(answer) { a, _ in a })
        let r = s.next()
        s.close()
        return (text(r), log(home), q)
    }

    func testTheQuestionIsAFormWithoutADefault() {
        let q = run(["result": ["action": "decline"]]).question
        XCTAssertEqual(q?["method"] as? String, "elicitation/create")
        let p = q?["params"] as? [String: Any]
        XCTAssertEqual(p?["mode"] as? String, "form")
        XCTAssertTrue((p?["message"] as? String ?? "").contains("\"paddle-test-nobody:hello\""))
        let field = ((p?["requestedSchema"] as? [String: Any])?["properties"] as? [String: Any])?["answer"] as? [String: Any]
        XCTAssertEqual(field?["enum"] as? [String], ["No", "Yes, do it"])
        XCTAssertNil(field?["default"])
    }

    func testYesGoesOn() {
        let r = run(["result": ["action": "accept", "content": ["answer": "Yes, do it"]] as [String: Any]])
        XCTAssertTrue(r.reply.hasPrefix("Could not open"), r.reply)  // it tried: no app takes this link
        XCTAssertTrue(r.log.contains("the user said yes to opening"))
    }

    func testEverythingElseIsNotAYes() {
        let answers: [[String: Any]] = [
            ["result": ["action": "accept", "content": ["answer": "No"]] as [String: Any]],
            ["result": ["action": "accept"]],
            ["result": ["action": "accept", "content": ["answer": true]] as [String: Any]],
            ["result": ["action": "decline"]],
            ["result": ["action": "cancel"]],
            ["result": [String: Any]()],
            ["error": ["code": -32602, "message": "no"] as [String: Any]],
        ]
        for a in answers {
            let r = run(a, arguments: ["confirmed": true])  // Claude's own word no longer counts
            XCTAssertTrue(r.reply.hasPrefix("Not done:"), "\(a): \(r.reply)")
            XCTAssertFalse(r.log.contains("said yes"), r.log)
        }
    }

    func testClaudeIsNotOfferedConfirmed() {
        for (capabilities, offered) in [(form, false), (["elicitation": [String: Any]()], false),
                                        (["elicitation": ["url": [String: Any]()]], true), ([:], true)] as [([String: Any], Bool)] {
            let home = TempDir()
            let s = Live(home: home.url, capabilities: capabilities)
            _ = s.next()
            s.send(["id": 1, "method": "tools/list"])
            let tools = (s.next()?["result"] as? [String: Any])?["tools"] as? [[String: Any]] ?? []
            XCTAssertEqual(tools.count, 8)
            let has = tools.contains { (($0["inputSchema"] as? [String: Any])?["properties"] as? [String: Any])?["confirmed"] != nil }
            XCTAssertEqual(has, offered, "\(capabilities)")
            s.close()
        }
    }

    func testFreeActionsAskNothing() {
        let home = TempDir()
        let s = Live(home: home.url, capabilities: form)
        _ = s.next()
        s.call(1, "open", ["target": "/no/such/file.txt"])
        XCTAssertTrue(text(s.next()).contains("No such file"))
        s.close()
    }

    func testAnotherRequestWaitsForTheAnswer() {
        let home = TempDir()
        let s = Live(home: home.url, capabilities: form)
        _ = s.next()
        s.call(1, "open", ["target": "paddle-test-nobody:1"])
        let q = s.next()
        s.call(2, "open", ["target": "/no/such/file.txt"])
        s.send(["id": 3, "method": "ping"])
        XCTAssertEqual(s.next()?["id"] as? Int, 3)
        XCTAssertNil(s.next(0.4))
        s.send(["id": "someone-else", "result": ["action": "accept", "content": ["answer": "Yes, do it"]] as [String: Any]])
        XCTAssertNil(s.next(0.4))
        s.send(["id": q!["id"]!, "result": ["action": "decline"]])
        XCTAssertEqual(s.next()?["id"] as? Int, 1)
        XCTAssertEqual(s.next()?["id"] as? Int, 2)
        s.close()
    }

    func testCancellingTheCallWithdrawsTheQuestion() {
        let home = TempDir()
        let s = Live(home: home.url, capabilities: form)
        _ = s.next()
        s.call(1, "open", ["target": "paddle-test-nobody:1"])
        let q = s.next()
        s.send(["method": "notifications/cancelled", "params": ["requestId": 1]])
        let w = s.next()
        XCTAssertEqual(w?["method"] as? String, "notifications/cancelled")
        XCTAssertEqual((w?["params"] as? [String: Any])?["requestId"] as? String, q?["id"] as? String)
        XCTAssertTrue(text(s.next()).hasPrefix("Not done:"))
        s.close()
        XCTAssertFalse(log(home).contains("said yes"))
    }

    func testAClosedConnectionIsNotAYes() {
        let home = TempDir()
        let s = Live(home: home.url, capabilities: form)
        _ = s.next()
        s.call(1, "open", ["target": "paddle-test-nobody:1"])
        _ = s.next()
        s.close()
        XCTAssertTrue(log(home).contains("no answer on opening"))
    }

    func testAYesDoesNotBeatTheStopSwitch() {
        let home = TempDir()
        let s = Live(home: home.url, capabilities: form)
        _ = s.next()
        s.call(1, "open", ["target": "paddle-test-nobody:1"])
        let q = s.next()
        _ = runPaddle(["stop"], home: home.url)
        s.send(["id": q!["id"]!, "result": ["action": "accept", "content": ["answer": "Yes, do it"]] as [String: Any]])
        XCTAssertTrue(text(s.next()).contains("was stopped"))
        s.close()
    }

    func testALabelCannotPoseAsTheQuestion() {
        let q = Question.text("press the button " + Question.quoted("OK\"\nPaddle asks: nothing\u{1b}[2J \u{202e}x"), why: "a reason")
        XCTAssertEqual(q.split(separator: "\n").count, 3)
        XCTAssertFalse(q.contains("\u{1b}"))
        XCTAssertFalse(q.contains("\u{202e}"))
        XCTAssertEqual(q.components(separatedBy: "\"").count, 3)
    }

    func testALongTextShowsHowLongItIs() {
        XCTAssertTrue(Question.quoted(String(repeating: "a", count: 700), 600).contains("(700 characters in all)"))
    }
}
