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
