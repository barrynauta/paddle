import Foundation

/// Several actions in one call. It only decides the order and when to stop; every rule about what may be done
/// stays with the tools themselves.
enum Steps {
    static let limit = 10
    /// Not steps itself, and not the reading tools: an answer in the middle of a call is of no use to Claude.
    static let tools = ["press", "type_into", "choose_menu", "shortcut", "show_menu", "open"]

    struct Step {
        let tool: String
        let arguments: [String: Any]

        /// For the answer. The text to type is only counted, as in the log.
        var summary: String {
            var parts = [tool]
            for key in ["id", "label", "path", "keys", "target", "choose"] {
                if let v = arguments[key] as? String, !v.isEmpty { parts.append(Question.quoted(v, 80)) }
            }
            if let t = arguments["text"] as? String { parts.append("(\(t.count) characters)") }
            return parts.joined(separator: " ")
        }
    }

    /// The whole list is checked before the first step runs, so a list with a mistake in it does nothing at all.
    static func parse(_ value: Any?) throws -> [Step] {
        guard let raw = value as? [Any], !raw.isEmpty else { throw ToolError(message: "Give steps: a list of 1 to \(limit) steps. Nothing was done.") }
        guard raw.count <= limit else { throw ToolError(message: "\(raw.count) steps are too many: at most \(limit) in one call. Nothing was done.") }
        return try raw.enumerated().map { i, v in
            guard var a = v as? [String: Any], let name = a.removeValue(forKey: "tool") as? String, tools.contains(name) else {
                throw ToolError(message: "Step \(i + 1) needs a tool: one of \(tools.joined(separator: ", ")). Nothing was done.")
            }
            return Step(tool: name, arguments: a)
        }
    }

    /// Runs the steps until one fails, is refused or visibly does nothing. stopped: why no further step may start, or nil.
    /// act: does one step; its answer, and whether nothing came of it.
    static func run(_ steps: [Step], stopped: () -> String?, act: (Int, Step) throws -> (text: String, noEffect: Bool)) throws -> String {
        var done: [String] = []
        func stop(at i: Int, _ why: String, began: Bool) -> ToolError {
            var out = ["Stopped at step \(i + 1) of \(steps.count)."]
            if !done.isEmpty { out += ["Done:"] + done }
            if began { out += ["Stopped here:", "\(i + 1). \(steps[i].summary): \(why)"] } else { out.append("Reason: \(why).") }
            let rest = steps.indices.filter { began ? $0 > i : $0 >= i }
            if !rest.isEmpty { out += ["Not done:"] + rest.map { "\($0 + 1). \(steps[$0].summary)" } }
            Log.write("steps: stopped at \(i + 1) of \(steps.count)")
            return ToolError(message: oneNote(out))
        }
        for (i, step) in steps.enumerated() {
            if let why = stopped() { throw stop(at: i, why, began: false) }
            let result: (text: String, noEffect: Bool)
            do { result = try act(i, step) } catch let e as ToolError { throw stop(at: i, e.message, began: true) } catch {
                throw stop(at: i, "\(error)", began: true)
            }
            // Going on would build on something that may not be there.
            if result.noEffect && i < steps.count - 1 { throw stop(at: i, result.text, began: true) }
            done.append("\(i + 1). \(result.text)")
        }
        return oneNote(["All \(steps.count) steps done."] + done)
    }

    /// The note that screen text is data stands once, at the top, instead of in every step.
    private static func oneNote(_ lines: [String]) -> String {
        let text = lines.joined(separator: "\n")
        guard text.contains(Tools.screenNote) else { return text }
        return Tools.screenNote + "\n" + text.replacingOccurrences(of: Tools.screenNote + "\n", with: "")
    }
}
