import AppKit
import ApplicationServices

/// What to make of a press, from what the app answered and what changed in the window.
enum PressVerdict: Equatable {
    case worked
    /// The press certainly or almost certainly did nothing, and doing it once more with the mouse does no harm.
    case clickInstead
    /// Paddle cannot tell. It then never acts a second time.
    case unsure(String)

    static func judge(error: AXError, offersPress: Bool, change: Screen.Change, inWebPage: Bool, mayRepeat: Bool) -> PressVerdict {
        if change.any { return .worked }
        // The element has no press action at all, so nothing was pressed.
        if !offersPress && (error == .actionUnsupported || error == .notImplemented) { return .clickInstead }
        guard error == .success else { return .unsure("the app answered with an error (\(error.rawValue))") }
        guard change.compared else { return .unsure("the window is too large to compare") }
        // A press in a native app runs the button's own action, the same one a click runs.
        guard inWebPage else { return .unsure("its effect may not show in this window") }
        guard mayRepeat else { return .unsure("a second try could do it twice") }
        return .clickInstead
    }
}

/// One click with the mouse on an element, for a page that does not listen to a press. Every fact is asked at the
/// moment of the click and nothing is remembered. The questions are apart from the rules, so the tests can answer them.
struct RealClick {
    var frame: () -> CGRect?
    /// Whether the element is what lies on top at this point.
    var isOnTop: (CGPoint) -> Bool
    var appInFront: () -> Bool
    /// Whether it is still the element that was judged (and that the user said yes to).
    var unchanged: () -> Bool
    var stopped: () -> Bool = { Switch.stopped }
    var mouseIsDown: () -> Bool = {
        [.left, .right, .center].contains { CGEventSource.buttonState(.combinedSessionState, button: $0) }
    }
    var click: (CGPoint) -> Bool = RealClick.post

    /// Clicks once and returns nil, or returns why it did not click.
    func run() -> String? {
        guard !stopped() else { return "Paddle was stopped" }
        guard appInFront() else { return "its app is not in front" }
        guard let f = frame(), [f.minX, f.minY, f.width, f.height].allSatisfy(\.isFinite), f.width >= 1, f.height >= 1 else {
            return "its place on the screen is not known"
        }
        let point = CGPoint(x: f.midX, y: f.midY)
        guard isOnTop(point) else { return "something else is at its place, or it is out of sight" }
        guard !mouseIsDown() else { return "a mouse button is held down" }
        guard unchanged() else { return "it changed" }
        // Last, because the answers above took time.
        guard frame() == f else { return "it is moving" }
        guard appInFront() else { return "its app is not in front" }
        guard !stopped() else { return "Paddle was stopped" }
        return click(point) ? nil : "macOS did not accept the click"
    }

    static func post(_ point: CGPoint) -> Bool {
        let source = CGEventSource(stateID: .hidSystemState)
        guard CGPreflightPostEventAccess(),
              let down = CGEvent(mouseEventSource: source, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left),
              let up = CGEvent(mouseEventSource: source, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left)
        else { return false }
        for e in [down, up] {
            e.flags = []  // a key you happen to hold must not turn it into another kind of click
            e.setIntegerValueField(.mouseEventClickState, value: 1)
        }
        down.post(tap: .cghidEventTap)
        usleep(40_000)
        up.post(tap: .cghidEventTap)
        return true
    }
}

extension AX {
    /// Where an element is now, in screen points from the top left.
    static func frame(_ el: AXUIElement) -> CGRect? {
        guard let p = attr(el, kAXPositionAttribute), CFGetTypeID(p) == AXValueGetTypeID(),
              let s = attr(el, kAXSizeAttribute), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &origin), AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }

    /// Controls that take a click for themselves when they lie inside another element.
    static let ownClick: Set<String> = [
        "AXButton", "AXMenuButton", "AXPopUpButton", "AXCheckBox", "AXRadioButton", "AXLink", "AXTab", "AXMenuItem",
        "AXDisclosureTriangle", "AXTextField", "AXTextArea", "AXSearchField", "AXComboBox", "AXSecureTextField", "AXSlider",
    ]

    /// Whether a click at this point lands on el: over all apps and windows, el or a plain part of it is on top.
    static func isOnTop(_ el: AXUIElement, at point: CGPoint) -> Bool {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 1.5)
        var hit: AXUIElement?
        // Chrome answers the first time from what it knew before, and only then looks: the second answer counts.
        for round in 0..<2 {
            if round > 0 { usleep(30_000) }
            hit = nil
            guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success else { return false }
        }
        var current = hit
        for _ in 0..<40 {
            guard let c = current else { return false }
            if CFEqual(c, el) { return true }
            if ownClick.contains(role(c)) { return false }  // a button of its own inside el
            current = element(c, kAXParentAttribute)
        }
        return false
    }

    static func isInWebPage(_ el: AXUIElement) -> Bool {
        var current = element(el, kAXParentAttribute)
        for _ in 0..<100 {
            guard let c = current else { return false }
            if role(c) == "AXWebArea" { return true }
            current = element(c, kAXParentAttribute)
        }
        return false
    }
}
