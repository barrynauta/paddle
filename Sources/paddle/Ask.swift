import Foundation

/// The user's answer to a question from Paddle.
enum Answer: Equatable {
    case yes, no
    /// No answer: the dialog was closed, the time ran out, or the client went away. Never a yes.
    case none(String)
}

/// The question in the dialog. Labels come from the screen and could try to look like part of the question,
/// so they are always between quotes, on one line, without control characters, and cut to a fixed length.
enum Question {
    static let field = "answer"
    static let yes = "Yes, do it", no = "No"

    static func quoted(_ s: String, _ n: Int = 120) -> String {
        let safe = Log.escaped(clip(s, n)).replacingOccurrences(of: "\"", with: "'")
        return "\"\(safe)\"" + (s.count > n ? " (\(s.count) characters in all)" : "")
    }

    static func text(_ what: String, why: String) -> String {
        "Paddle asks: \(what)?\nIt asks because: \(Log.escaped(why)).\nText between quotes comes from the screen or from Claude."
    }

    /// Two choices and no default: a stray Return cannot say yes.
    static var schema: [String: Any] {
        ["type": "object", "required": [field],
         "properties": [field: ["type": "string", "title": "Your answer", "enum": [no, yes]] as [String: Any]]]
    }

    /// Only an accepted form that holds the yes choice is a yes.
    static func answer(_ message: [String: Any]) -> Answer {
        guard let r = message["result"] as? [String: Any] else { return .none("the question could not be shown") }
        switch r["action"] as? String {
        case "accept": return (r["content"] as? [String: Any])?[field] as? String == yes ? .yes : .no
        case "decline": return .no
        default: return .none("the question was closed without an answer")
        }
    }

    /// Whether the client can show a form: `elicitation: {}` (older clients) or `elicitation: {form: {}}`.
    static func supported(_ capabilities: [String: Any]?) -> Bool {
        guard let e = capabilities?["elicitation"] as? [String: Any] else { return false }
        return e.isEmpty || e["form"] != nil
    }
}

/// JSON-RPC over stdin and stdout, one message per line. While a question is open, other requests wait their
/// turn, so no second action can happen behind the dialog.
final class Connection {
    /// Longer than this and the screen is not what it was when Paddle asked.
    static let patience: TimeInterval = 300

    /// The tool call Paddle is working on, to notice when the client takes it back.
    var current: Any?
    private var waiting: [[String: Any]] = []
    private var buffer = Data()
    private var ended = false
    private var asked = 0

    func next() -> [String: Any]? { waiting.isEmpty ? read(until: nil) : waiting.removeFirst() }

    /// The next message, or nil at the end of the input or when the time is up.
    private func read(until end: Date?) -> [String: Any]? {
        while true {
            while let cut = buffer.firstIndex(of: 0x0A) {
                let line = buffer[buffer.startIndex..<cut]
                buffer = Data(buffer[(cut + 1)...])
                if let m = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any] { return m }
            }
            guard !ended else { return nil }
            var wait: Int32 = -1
            if let end {
                let left = end.timeIntervalSinceNow
                guard left > 0 else { return nil }
                wait = Int32(min(left * 1000, 60_000)) + 1
            }
            var p = pollfd(fd: 0, events: Int16(POLLIN), revents: 0)
            guard poll(&p, 1, wait) > 0 else { continue }
            var bytes = [UInt8](repeating: 0, count: 65_536)
            let n = Darwin.read(0, &bytes, bytes.count)
            if n > 0 { buffer.append(contentsOf: bytes[0..<n]) } else if n == 0 || errno != EINTR {
                ended = true
                if !buffer.isEmpty { buffer.append(0x0A) }
            }
        }
    }

    func ask(_ text: String) -> Answer {
        asked += 1
        let id = "paddle-\(asked)"
        send(["jsonrpc": "2.0", "id": id, "method": "elicitation/create",
              "params": ["mode": "form", "message": text, "requestedSchema": Question.schema] as [String: Any]])
        let end = Date().addingTimeInterval(Self.patience)
        while let m = read(until: end) {
            guard let method = m["method"] as? String else {
                if m["id"] as? String == id { return Question.answer(m) }
                continue
            }
            if takesBack(m, method) { withdraw(id); return .none("Claude Code took the request back") }
        }
        if ended { return .none("Claude Code closed the connection") }
        withdraw(id)
        return .none("nobody answered within \(Int(Self.patience / 60)) minutes")
    }

    /// Deals with a message that comes in during a call. True when it takes that call back.
    private func takesBack(_ m: [String: Any], _ method: String) -> Bool {
        if method == "ping", let ping = m["id"] { reply(ping, result: [:]); return false }
        if method == "notifications/cancelled", let gone = (m["params"] as? [String: Any])?["requestId"] {
            if let current, "\(gone)" == "\(current)" { return true }
            waiting.removeAll { $0["id"].map { "\($0)" == "\(gone)" } ?? false }
            return false
        }
        waiting.append(m)
        return false
    }

    /// Between two steps of one call: whether the client took the call back or is gone. Does not wait.
    func isWithdrawn() -> Bool {
        while let m = read(until: Date().addingTimeInterval(0.005)) {
            if let method = m["method"] as? String, takesBack(m, method) { return true }
        }
        return ended
    }

    private func withdraw(_ id: String) {
        send(["jsonrpc": "2.0", "method": "notifications/cancelled", "params": ["requestId": id, "reason": "no longer needed"]])
    }
}
