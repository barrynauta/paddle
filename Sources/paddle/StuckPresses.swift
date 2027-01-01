import ApplicationServices
import Foundation

/// Counts presses that changed nothing, so that Claude does not go on pressing the same dead button.
struct StuckPresses {
    static let limit = 3

    /// Where the element was: the same button on another page starts again.
    struct Place: Equatable {
        var window: AXUIElement?
        var page: String?
        static func == (a: Place, b: Place) -> Bool { Screen.same(a.window, b.window) && a.page == b.page }
    }

    private struct Entry {
        var element: AXUIElement
        let pid: pid_t
        let what: String
        let place: Place
        var times: Int
    }

    private var entries: [Entry] = []

    /// A page can throw an element away and build the same one again. isAlive tells that apart from two buttons
    /// with the same label.
    private func index(_ el: AXUIElement, what: String, isAlive: (AXUIElement) -> Bool) -> Int? {
        entries.firstIndex { CFEqual($0.element, el) } ?? entries.firstIndex { $0.what == what && !isAlive($0.element) }
    }

    /// Whether this element may not be pressed any more. place is asked only when the count is full.
    func refuses(_ el: AXUIElement, pid: pid_t, what: String, isAlive: (AXUIElement) -> Bool, place: () -> Place) -> Bool {
        guard let i = index(el, what: what, isAlive: isAlive), entries[i].pid == pid, entries[i].times >= Self.limit else { return false }
        return entries[i].place == place()
    }

    /// A press on this element changed nothing.
    mutating func nothing(_ el: AXUIElement, pid: pid_t, what: String, place: Place, isAlive: (AXUIElement) -> Bool) {
        var times = 1
        if let i = index(el, what: what, isAlive: isAlive), entries[i].pid == pid {
            if entries[i].place == place { times += entries[i].times }
            entries.remove(at: i)
        }
        entries.append(Entry(element: el, pid: pid, what: what, place: place, times: times))
        if entries.count > 50 { entries.removeFirst() }
    }

    /// An action of Paddle changed something in this app, so a press there may work now (a form that is filled in).
    mutating func changed(_ pid: pid_t) { entries.removeAll { $0.pid == pid } }
}
