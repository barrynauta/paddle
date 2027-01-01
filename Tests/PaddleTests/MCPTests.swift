import XCTest

/// The MCP server over stdio: JSON-RPC in, JSON-RPC out. Only refused or read-free calls are made, so
/// nothing on the desktop is touched.
final class MCPTests: XCTestCase {
    func session(_ messages: [[String: Any]], home: URL) -> [[String: Any]] {
        let lines = messages.map { String(data: try! JSONSerialization.data(withJSONObject: $0), encoding: .utf8)! }
        let r = runPaddle([], home: home, stdin: (lines + ["not json", ""]).joined(separator: "\n") + "\n")
        return r.out.split(separator: "\n").compactMap {
            (try? JSONSerialization.jsonObject(with: Data($0.utf8))) as? [String: Any]
        }
    }

    func result(_ replies: [[String: Any]], id: Int) -> [String: Any]? {
        replies.first { ($0["id"] as? Int) == id }?["result"] as? [String: Any]
    }

    func text(_ r: [String: Any]?) -> String {
        ((r?["content"] as? [[String: Any]])?.first?["text"] as? String) ?? ""
    }

    func testInitializeListAndNotifications() {
        let home = TempDir()
        let replies = session([
            ["jsonrpc": "2.0", "id": 1, "method": "initialize", "params": ["protocolVersion": "2025-06-18"]],
            ["jsonrpc": "2.0", "method": "notifications/initialized"],
            ["jsonrpc": "2.0", "id": 2, "method": "tools/list"],
            ["jsonrpc": "2.0", "id": 3, "method": "ping"],
        ], home: home.url)
        XCTAssertEqual(replies.count, 3, "\(replies)")  // the notification and the bad line get no answer
        let info = result(replies, id: 1)
        XCTAssertEqual((info?["serverInfo"] as? [String: Any])?["name"] as? String, "paddle")
        XCTAssertTrue((info?["instructions"] as? String ?? "").contains("expect"))
        let tools = (result(replies, id: 2)?["tools"] as? [[String: Any]]) ?? []
        XCTAssertEqual(Set(tools.compactMap { $0["name"] as? String }),
                       ["where_am_i", "read_window", "press", "type_into", "choose_menu", "shortcut", "show_menu", "open", "steps"])
        let press = tools.first { $0["name"] as? String == "press" }
        let props = ((press?["inputSchema"] as? [String: Any])?["properties"] as? [String: Any]) ?? [:]
        XCTAssertNotNil(props["expect"])
        XCTAssertNotNil(props["confirmed"])
    }

    func testRefusedOpenIsAnErrorAndLogged() throws {
        let home = TempDir()
        let replies = session([
            ["jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": ["name": "open", "arguments": ["target": "tel:+3220000000"]]],
            ["jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": ["name": "open", "arguments": ["target": "Terminal"]]],
            ["jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": ["name": "open", "arguments": ["target": "mailto:x@example.org?body=\u{1b}]0;X\u{07}secret"]]],
            ["jsonrpc": "2.0", "id": 4, "method": "tools/call", "params": ["name": "open", "arguments": ["target": "/no/such/file.txt"]]],
            ["jsonrpc": "2.0", "id": 5, "method": "tools/call", "params": ["name": "nope", "arguments": [:]]],
        ], home: home.url)
        for id in 1...3 {
            let r = result(replies, id: id)
            XCTAssertEqual(r?["isError"] as? Bool, true, "\(id)")
            XCTAssertTrue(text(r).hasPrefix("Not done:"), text(r))
            XCTAssertTrue(text(r).contains("Do not try this again"))
        }
        XCTAssertTrue(text(result(replies, id: 4)).contains("No such file"))
        XCTAssertNotNil(replies.first { ($0["id"] as? Int) == 5 })

        let log = try String(contentsOf: home.url.appendingPathComponent("Library/Logs/paddle/actions.log"), encoding: .utf8)
        XCTAssertEqual(log.split(separator: "\n").filter { $0.contains("refused opening") }.count, 3)
        XCTAssertFalse(log.contains("\u{1b}"))
        XCTAssertFalse(log.contains("\u{07}"))
    }

    func testEveryActionIsRefusedWhileStopped() {
        let home = TempDir()
        _ = runPaddle(["stop"], home: home.url)
        let calls: [(String, [String: Any])] = [
            ("open", ["target": "https://example.org"]),
            ("press", ["id": "e1", "confirmed": true, "expect": "OK"]),
            ("type_into", ["text": "hi"]),
            ("choose_menu", ["path": "Edit > Copy"]),
            ("shortcut", ["keys": "cmd+c"]),
            ("show_menu", ["id": "e1"]),
            ("show_menu", ["id": "e1", "choose": "Copy"]),
            ("steps", ["steps": [["tool": "open", "target": "https://example.org"]]]),
        ]
        let replies = session(calls.enumerated().map { i, c in
            ["jsonrpc": "2.0", "id": i + 1, "method": "tools/call", "params": ["name": c.0, "arguments": c.1]]
        }, home: home.url)
        for i in 1...calls.count {
            let r = result(replies, id: i)
            XCTAssertEqual(r?["isError"] as? Bool, true)
            XCTAssertTrue(text(r).contains("Paddle is stopped"), text(r))
        }
    }
}
