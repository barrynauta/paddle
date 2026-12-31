import ApplicationServices
import Foundation

/// What a window held at one moment, to compare before and after an action.
struct Screen {
    struct Item {
        let text: String
        let element: AXUIElement
        var focused = false
    }

    /// Lets an accessibility element be a key.
    struct Key: Hashable {
        let element: AXUIElement
        static func == (a: Key, b: Key) -> Bool { CFEqual(a.element, b.element) }
        func hash(into h: inout Hasher) { h.combine(CFHash(element)) }
    }

    var window: AXUIElement?
    /// The window the app itself says is in use: it can be another one than the window that was read.
    var active: AXUIElement?
    var title = "(no title)"
    /// The address of the web page in it, without the part after #.
    var page: String?
    var items: [Item] = []
    /// False when the window was too large or too slow to read to the end.
    var complete = true
    var windows = 0
    var focus: AXUIElement?
    var frontPid: pid_t?
    /// How often something was copied; the clipboard itself is not read.
    var clipboard = 0

    struct Change {
        var otherWindow = false, otherPage = false
        /// Positions in the items of the later screen.
        var appeared: [Int] = []
        var gone: [String] = []
        var focusMoved = false, windowsChanged = false, leftFront = false, copied = false
        /// False when the two could not be compared to the end. Then no change found means nothing.
        var compared = true

        var any: Bool {
            otherWindow || otherPage || !appeared.isEmpty || !gone.isEmpty || focusMoved || windowsChanged || leftFront || copied
        }
    }

    /// What is different in `after`. pid: the app acted on. related: whether a focused element belongs to the
    /// element that was pressed; focus going there says nothing about whether the press did its work.
    func change(to after: Screen, pid: pid_t, related: (AXUIElement) -> Bool = { _ in false }) -> Change {
        var c = Change()
        c.otherWindow = !Self.same(window, after.window)
        c.otherPage = !c.otherWindow && page != after.page
        c.focusMoved = after.focus.map { !Self.same(focus, $0) && !related($0) } ?? false
        c.windowsChanged = windows != after.windows
        c.leftFront = frontPid != after.frontPid && after.frontPid != pid
        c.copied = clipboard != after.clipboard
        c.compared = complete && after.complete
        // The end of a list that was cut off shifts with every change above it, so half a window is not compared.
        if !c.otherWindow, !c.otherPage, c.compared { (c.appeared, c.gone) = Self.difference(items, after.items) }
        return c
    }

    /// Items that are new in b, and the text of those that are no longer there. The same element with the same
    /// text is the same item; a page that builds an item again with the same text did not change it.
    static func difference(_ a: [Item], _ b: [Item]) -> (appeared: [Int], gone: [String]) {
        var old: [Key: [Int]] = [:]
        for (i, item) in a.enumerated() { old[Key(element: item.element), default: []].append(i) }
        var left = Set(a.indices)
        var rest: [Int] = []
        for (i, item) in b.enumerated() {
            if let j = old[Key(element: item.element)]?.first(where: { left.contains($0) && a[$0].text == item.text }) {
                left.remove(j)
            } else { rest.append(i) }
        }
        var byText: [String: Int] = [:]
        for i in left { byText[a[i].text, default: 0] += 1 }
        var appeared: [Int] = []
        for i in rest {
            if let n = byText[b[i].text], n > 0 { byText[b[i].text] = n - 1 } else { appeared.append(i) }
        }
        var gone: [String] = []
        for i in left.sorted(by: >) {
            if let n = byText[a[i].text], n > 0 { byText[a[i].text] = n - 1; gone.append(a[i].text) }
        }
        return (appeared, gone.reversed())
    }

    static func same(_ a: AXUIElement?, _ b: AXUIElement?) -> Bool {
        switch (a, b) {
        case (nil, nil): return true
        case let (a?, b?): return CFEqual(a, b)
        default: return false
        }
    }
}

/// The text Claude gets after an action: what is new and what is gone, never more than these limits.
enum Report {
    static let maxItems = 60, maxChars = 5000
    /// For a window or page that is another one and so is given in full.
    static let fullItems = 80, fullChars = 6000
    /// Between the steps of one call these limits are divided by this: Claude cannot act on them before the end anyway.
    static let between = 4

    /// How many of these lines fit.
    static func fitting(_ lines: [String], items: Int = maxItems, chars: Int = maxChars) -> Int {
        var n = 0, used = 0
        for l in lines {
            guard n < items, used + l.count <= chars else { break }
            n += 1
            used += l.count + 5
        }
        return n
    }

    static func list(_ head: String, _ shown: [String], of total: Int) -> String {
        guard total > 0 else { return "" }
        let more = total > shown.count ? "\n(and \(total - shown.count) more; read_window shows the whole window)" : ""
        return "\(head) (\(total)):" + shown.map { "\n" + $0 }.joined() + more
    }
}
