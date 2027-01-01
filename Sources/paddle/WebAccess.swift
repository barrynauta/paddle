import AppKit
import ApplicationServices

/// Chrome and Electron apps build the accessibility tree of their pages only when asked. Until then a window
/// shows its toolbar at most. Paddle asks only the app it is reading, only when that window shows no page yet,
/// and takes back on exit what it set.
///
/// Adapted from WebAccessibility.swift in Pirx (MIT, see THIRD_PARTY_NOTICES).
final class WebAccess: @unchecked Sendable {
    static let shared = WebAccess()

    static let chromium = "AXEnhancedUserInterface", electron = "AXManualAccessibility"

    /// How long a page may take to appear after the flag is set.
    static let patience: TimeInterval = 3

    static let browsers = [
        "com.google.chrome", "org.chromium.chromium", "com.microsoft.edgemac", "com.brave.browser",
        "company.thebrowser.browser", "company.thebrowser.dia", "com.vivaldi.vivaldi", "com.operasoftware.opera",
    ]

    /// One run of an app: a pid alone can come back as another app.
    struct Launch: Hashable { let pid: pid_t; let date: Date? }

    /// What this class does to an app, apart so that the tests can stand in for one.
    struct Hands {
        var isOn: (pid_t, String) -> Bool = { pid, flag in
            AX.attr(WebAccess.element(pid), flag) as? Bool == true
        }
        var set: (pid_t, String, Bool) -> Void = { pid, flag, on in
            // The answer is not used: Chrome and Electron can report an error and still do it.
            AXUIElementSetAttributeValue(WebAccess.element(pid), flag as CFString, on ? kCFBooleanTrue : kCFBooleanFalse)
        }
        var isRunning: (Launch) -> Bool = { l in
            NSRunningApplication(processIdentifier: l.pid).map { $0.launchDate == l.date } ?? false
        }
        /// Make sure restore() runs when Paddle ends.
        var atExit: () -> Void = { WebAccess.restoreAtExit() }
    }

    private let hands: Hands
    private let lock = NSLock()
    private var set: [Launch: String] = [:]
    private var tried: Set<Launch> = []

    init(hands: Hands = Hands()) { self.hands = hands }

    /// The flag that makes this app show its pages, or nil for every other kind of app.
    static func flag(bundle: String?, url: URL?) -> String? {
        if let id = bundle?.lowercased(), browsers.contains(where: { id == $0 || id.hasPrefix($0 + ".") }) { return chromium }
        guard let framework = url?.appendingPathComponent("Contents/Frameworks/Electron Framework.framework"),
              FileManager.default.fileExists(atPath: framework.path) else { return nil }
        return electron
    }

    /// Ask one app for its pages. True when Paddle set the flag just now, so a page may still come.
    /// Once per run of the app: one that shows nothing the first time does not cost three seconds every time.
    func wake(_ launch: Launch, flag: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard tried.insert(launch).inserted else { return false }
        // On already, for VoiceOver or another tool: not Paddle's to turn off.
        guard !hands.isOn(launch.pid, flag) else { return false }
        if set.isEmpty { hands.atExit() }
        set[launch] = flag
        hands.set(launch.pid, flag, true)
        return true
    }

    /// Take back the flags Paddle set, and no others.
    func restore() {
        lock.lock()
        let mine = set
        set = [:]
        lock.unlock()
        for (launch, flag) in mine where hands.isRunning(launch) { hands.set(launch.pid, flag, false) }
    }

    /// Before reading a window: when it belongs to such an app and shows no page, ask for the page and wait
    /// until it is there and no longer grows.
    func prepare(_ app: NSRunningApplication, window: AXUIElement) {
        // Setting the flag changes something in the app, so not while Paddle is stopped.
        guard !Switch.stopped, let flag = Self.flag(bundle: app.bundleIdentifier, url: app.bundleURL),
              !AX.page(in: window).there else { return }
        guard wake(Launch(pid: app.processIdentifier, date: app.launchDate), flag: flag) else { return }
        Log.write("asked \(app.localizedName ?? "an app") to show its pages to accessibility (\(flag))")
        Self.wait(for: Self.patience) { AX.page(in: window) }
    }

    /// Look again until a page is there and two looks in a row find the same size, or the time is up.
    static func wait(for limit: TimeInterval, pause: TimeInterval = 0.15, look: () -> (size: Int, there: Bool)) {
        let end = Date().addingTimeInterval(limit)
        var before = look()
        while Date() < end {
            Thread.sleep(forTimeInterval: pause)
            let now = look()
            if now.there && now.size == before.size { return }
            before = now
        }
    }

    // MARK: - exit

    private static func element(_ pid: pid_t) -> AXUIElement {
        let el = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(el, 0.5)  // a hanging app must not hold up the exit
        return el
    }

    private static var signals: [DispatchSourceSignal] = []

    /// Claude Code ends a server by closing its input or with a signal. Only SIGKILL and a crash leave the flag on,
    /// until the app itself quits.
    private static func restoreAtExit() {
        guard signals.isEmpty else { return }
        atexit { WebAccess.shared.restore() }
        for sig in [SIGTERM, SIGINT, SIGHUP, SIGPIPE] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .global())
            source.setEventHandler {
                WebAccess.shared.restore()
                signal(sig, SIG_DFL)
                kill(getpid(), sig)
            }
            source.resume()
            signals.append(source)
        }
    }
}

extension AX {
    /// Whether a window shows a web page with something in it, and how many elements the window has.
    static func page(in window: AXUIElement) -> (size: Int, there: Bool) {
        var size = 0, there = false
        let end = Date().addingTimeInterval(1.5)
        func walk(_ el: AXUIElement, _ depth: Int) {
            guard size < 6000, depth < 60, Date() < end else { return }
            size += 1
            let inside = children(el)
            if !there, !inside.isEmpty, role(el) == "AXWebArea" { there = true }
            for c in inside { walk(c, depth + 1) }
        }
        walk(window, 0)
        return (size, there)
    }
}
