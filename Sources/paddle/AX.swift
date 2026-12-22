import AppKit
import ApplicationServices

/// Thin helpers over the macOS accessibility API.
enum AX {
    static func attr(_ el: AXUIElement, _ name: String) -> AnyObject? {
        var value: AnyObject?
        return AXUIElementCopyAttributeValue(el, name as CFString, &value) == .success ? value : nil
    }

    static func element(_ el: AXUIElement, _ name: String) -> AXUIElement? {
        guard let v = attr(el, name), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }

    static func string(_ el: AXUIElement, _ name: String) -> String? {
        guard let s = attr(el, name) as? String else { return nil }
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    static func bool(_ el: AXUIElement, _ name: String) -> Bool? {
        attr(el, name) as? Bool
    }

    static func children(_ el: AXUIElement) -> [AXUIElement] {
        (attr(el, kAXChildrenAttribute) as? [AXUIElement]) ?? []
    }

    static func role(_ el: AXUIElement) -> String { string(el, kAXRoleAttribute) ?? "?" }
    static func subrole(_ el: AXUIElement) -> String? { string(el, kAXSubroleAttribute) }

    /// A human label: title, then description, then placeholder, then help.
    static func label(_ el: AXUIElement) -> String? {
        string(el, kAXTitleAttribute) ?? string(el, kAXDescriptionAttribute)
            ?? string(el, kAXPlaceholderValueAttribute) ?? string(el, kAXHelpAttribute)
    }

    static func value(_ el: AXUIElement) -> String? {
        guard let v = attr(el, kAXValueAttribute) else { return nil }
        if let s = v as? String { return s.isEmpty ? nil : s }
        if let n = v as? NSNumber { return n.stringValue }
        return nil
    }

    static func isSecure(_ el: AXUIElement) -> Bool {
        role(el) == "AXSecureTextField" || subrole(el) == "AXSecureTextField"
    }

    static func actions(_ el: AXUIElement) -> [String] {
        var names: CFArray?
        guard AXUIElementCopyActionNames(el, &names) == .success, let list = names as? [String] else { return [] }
        return list
    }

    static func press(_ el: AXUIElement) -> AXError {
        AXUIElementPerformAction(el, kAXPressAction as CFString)
    }

    static func app(_ pid: pid_t) -> AXUIElement {
        let a = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(a, 1.5)
        return a
    }

    static func window(of app: AXUIElement) -> AXUIElement? {
        element(app, kAXFocusedWindowAttribute) ?? element(app, kAXMainWindowAttribute)
            ?? ((attr(app, kAXWindowsAttribute) as? [AXUIElement])?.first)
    }

    static func focused() -> AXUIElement? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 1.5)
        if let f = element(system, kAXFocusedUIElementAttribute) { return f }
        // The system-wide lookup is often empty; ask the front app itself.
        guard let front = NSWorkspace.shared.frontmostApplication else { return nil }
        return element(app(front.processIdentifier), kAXFocusedUIElementAttribute)
    }
}

extension AX {
    /// The pid of the app in front, asked live through accessibility. NSWorkspace can be stale
    /// in a process without a run loop, like this server.
    static func frontPid() -> pid_t? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 1.5)
        var pid: pid_t = 0
        if let app = element(system, kAXFocusedApplicationAttribute), AXUIElementGetPid(app, &pid) == .success {
            return pid
        }
        return NSWorkspace.shared.frontmostApplication?.processIdentifier
    }

    /// True when el is target or one of its descendants.
    static func isSameOrInside(_ el: AXUIElement, _ target: AXUIElement) -> Bool {
        var current: AXUIElement? = el
        for _ in 0..<40 {
            guard let c = current else { return false }
            if CFEqual(c, target) { return true }
            current = element(c, kAXParentAttribute)
        }
        return false
    }
}

// MARK: - menus

extension AX {
    /// The items of a menu or a menu bar, or of the submenu under a menu item.
    static func menuItems(_ el: AXUIElement) -> [AXUIElement] {
        let items = children(el)
        return items.count == 1 && role(items[0]) == "AXMenu" ? children(items[0]) : items
    }

    /// The element that can show the context menu for el: el itself, or something inside it (in a Finder
    /// list the row cannot, but the name in it can). Never a parent: a list's own menu is about the
    /// selection or the background, not about this element.
    static func menuOwner(_ el: AXUIElement) -> AXUIElement? {
        var level = [el]
        for _ in 0..<4 {
            if let hit = level.first(where: { actions($0).contains(kAXShowMenuAction) }) { return hit }
            level = Array(level.flatMap(children).prefix(50))
        }
        return nil
    }

    /// How many items of the list around el are selected, when el is one of them; otherwise 0.
    static func selectedWith(_ el: AXUIElement) -> Int {
        var current: AXUIElement? = el
        for _ in 0..<12 {
            guard let c = current else { return 0 }
            for name in [kAXSelectedRowsAttribute, kAXSelectedChildrenAttribute] {
                if let sel = attr(c, name) as? [AXUIElement], !sel.isEmpty {
                    return sel.contains { isSameOrInside(el, $0) } ? sel.count : 0
                }
            }
            current = element(c, kAXParentAttribute)
        }
        return 0
    }
}

/// Opens one context menu and closes it again. It listens for the app's own "menu opened" and "menu
/// closed" messages: an open context menu is often not in the element tree (in Finder it is not), and
/// this way a menu that was already open is never taken for the new one.
final class ContextMenu {
    private(set) var menu: AXUIElement?
    private var closed = false
    private var observer: AXObserver?

    /// Nil when no menu opens within three seconds.
    init?(owner: AXUIElement, app: AXUIElement, pid: pid_t) {
        let callback: AXObserverCallback = { _, el, name, ref in
            guard let ref else { return }
            let me = Unmanaged<ContextMenu>.fromOpaque(ref).takeUnretainedValue()
            if name as String == kAXMenuOpenedNotification {
                if me.menu == nil, AX.role(el) == "AXMenu", !AX.children(el).isEmpty { me.menu = el }
            } else if me.menu != nil {
                me.closed = true
            }
        }
        guard AXObserverCreate(pid, callback, &observer) == .success, let observer else { return nil }
        let me = Unmanaged.passUnretained(self).toOpaque()
        for name in [kAXMenuOpenedNotification, kAXMenuClosedNotification] {
            guard AXObserverAddNotification(observer, app, name as CFString, me) == .success else { return nil }
        }
        CFRunLoopAddSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(observer), .defaultMode)
        // Some apps answer only after the menu is closed, so do not wait long for the answer and do not
        // look at it: the message that the menu opened is what counts.
        AXUIElementSetMessagingTimeout(owner, 0.3)
        AXUIElementPerformAction(owner, kAXShowMenuAction as CFString)
        AXUIElementSetMessagingTimeout(owner, 1.5)
        wait(3) { self.menu != nil }
        if menu == nil { return nil }
    }

    /// True when the app says the menu is closed.
    @discardableResult
    func close() -> Bool {
        if !closed, let menu {
            AXUIElementPerformAction(menu, kAXCancelAction as CFString)
            wait(2) { self.closed }
        }
        return closed
    }

    /// After choosing an item: wait until the menu is gone. While it fades out, the app ignores a request
    /// for a new one.
    func finish() {
        wait(1) { self.closed }
        CFRunLoopRunInMode(.defaultMode, 0.3, false)
    }

    private func wait(_ seconds: TimeInterval, until done: () -> Bool) {
        let end = Date().addingTimeInterval(seconds)
        while !done() && Date() < end { CFRunLoopRunInMode(.defaultMode, 0.05, true) }
    }

    deinit {
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(observer), .defaultMode) }
    }
}

/// Menu paths such as "File > Export as PDF…". Pure logic, so the tests can check it.
enum MenuPath {
    static func parts(_ path: String) -> [String] {
        path.split(separator: ">").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// The exact title (case ignored), or else the only title that starts with part. Nil when nothing or
    /// more than one title fits.
    static func index(of part: String, in titles: [String]) -> Int? {
        let want = part.lowercased()
        let lower = titles.map { $0.lowercased() }
        if let i = lower.firstIndex(of: want) { return i }
        let stem = want.replacingOccurrences(of: "…", with: "").replacingOccurrences(of: "...", with: "")
            .trimmingCharacters(in: .whitespaces)
        guard !stem.isEmpty else { return nil }
        let hits = lower.indices.filter { lower[$0].hasPrefix(stem) }
        return hits.count == 1 ? hits[0] : nil
    }
}
