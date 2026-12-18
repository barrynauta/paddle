import Foundation

/// The rules for what Paddle may do without the user's yes. An allow-list: only things that move
/// around, close or cancel pass; everything else needs confirmed true. Pure logic, so that
/// `paddle selftest` can check it without touching the desktop.
enum Gate {
    /// Buttons and menu items with these labels pass without a yes. English only, exact match
    /// (case and a trailing "…" ignored), so a label in another language always needs a yes.
    static let safeLabels: Set<String> = [
        "back", "forward", "next", "previous", "cancel", "close", "close window", "close tab",
        "search", "find", "more", "show more", "show less", "expand", "collapse",
        "zoom in", "zoom out", "actual size", "reload", "refresh", "copy", "select all",
        "minimize", "zoom", "bring all to front", "enter full screen", "exit full screen",
        "new tab", "new window", "show sidebar", "hide sidebar",
    ]

    /// Roles that only move around or open a list of choices.
    static let safeRoles: Set<String> = ["AXTab", "AXDisclosureTriangle", "AXPopUpButton", "AXMenuButton", "AXRow", "AXCell"]

    /// Icon-only window buttons that macOS marks with a subrole.
    static let safeSubroles: Set<String> = ["AXCloseButton", "AXMinimizeButton", "AXZoomButton", "AXFullScreenButton", "AXSortButton"]

    /// Words that make even a tab, row, pop-up or link need a yes.
    static let riskyWords = try! NSRegularExpression(
        pattern: #"\b(send|delete|remove|erase|trash|bin|empty|discard|replace|buy|purchase|pay|order|checkout|publish|post|submit|share|transfer|sign|confirm|reply|forward|tweet|upload|install|merge|approve|accept|allow|unsubscribe|log ?out|shut ?down|restart|mute|unmute|leave|end|call|join)\b"#,
        options: [.caseInsensitive])

    static func normalized(_ label: String) -> String {
        var s = label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for tail in ["…", "..."] where s.hasSuffix(tail) { s = String(s.dropLast(tail.count)).trimmingCharacters(in: .whitespaces) }
        return s
    }

    static func hasRiskyWord(_ label: String?) -> Bool {
        guard let label else { return false }
        return riskyWords.firstMatch(in: label, range: NSRange(label.startIndex..., in: label)) != nil
    }

    /// Why pressing this element needs the user's yes, or nil when it may go ahead.
    static func press(role: String, subrole: String?, label: String?, url: URL?) -> String? {
        if hasRiskyWord(label) { return "its label looks like an action that is hard to undo" }
        if let subrole, safeSubroles.contains(subrole) { return nil }
        if safeRoles.contains(role) { return nil }
        if role == "AXRadioButton" && subrole == "AXTabButton" { return nil }
        if role == "AXLink" {
            guard let scheme = url?.scheme?.lowercased(), ["http", "https", "file"].contains(scheme) else {
                return "a link that does not go to a web page"
            }
            return nil
        }
        if role == "AXCheckBox" || role == "AXRadioButton" { return "it changes a setting or a choice" }
        if role == "AXButton" || role == "AXMenuItem" {
            guard let label, !label.isEmpty else { return "a button with no label (icon only)" }
            return safeLabels.contains(normalized(label)) ? nil : "only Back, Next, Cancel, Close and similar buttons are free"
        }
        return "only navigation is free"
    }

    /// Why choosing this menu item needs the user's yes, or nil.
    static func menu(label: String) -> String? {
        safeLabels.contains(normalized(label)) && !hasRiskyWord(label) ? nil
            : "only menu items such as Copy, Find, Zoom In or Close Window are free"
    }

    /// Why typing this text with key events needs the user's yes, or nil. A line break presses
    /// Return (which sends in chat apps) and a tab moves to another control.
    static func keyboardText(_ text: String) -> String? {
        text.unicodeScalars.contains(where: { $0.properties.generalCategory == .control || $0 == "\u{2028}" || $0 == "\u{2029}" })
            ? "the text has a line break or tab, which presses Return or moves to another control" : nil
    }

    // MARK: - open

    /// Files that run something when opened, or bundles that are programs.
    static let runnableExtensions: Set<String> = [
        "app", "command", "sh", "bash", "zsh", "csh", "tool", "workflow", "shortcut", "terminal",
        "scpt", "scptd", "applescript", "action", "pkg", "mpkg", "prefpane", "mobileconfig",
        "jar", "py", "pl", "rb", "webloc", "inetloc", "fileloc", "url",
    ]

    struct OpenPlan { let arguments: [String]; let needsYes: String? }

    /// What `open` will run for this target and whether it needs the user's yes.
    /// Free: app names, http(s) URLs, mailto: (a draft only), ordinary documents and folders.
    static func open(_ target: String) throws -> OpenPlan {
        let t = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { throw ToolError(message: "Give target.") }
        let pathLike = t.hasPrefix("/") || t.hasPrefix("~") || t.hasPrefix("./") || t.hasPrefix("../")
        if !pathLike, let r = t.range(of: #"^[A-Za-z][A-Za-z0-9+.\-]*:"#, options: .regularExpression) {
            let scheme = t[r].dropLast().lowercased()
            if scheme == "file" {
                guard let path = URL(string: t)?.path, !path.isEmpty else { throw ToolError(message: "Bad file URL \(t).") }
                return try file(path)
            }
            if ["http", "https", "mailto"].contains(scheme) { return OpenPlan(arguments: [t], needsYes: nil) }
            return OpenPlan(arguments: [t], needsYes: "\(scheme): links can start a call, run a shortcut or open another app")
        }
        let path = (t as NSString).expandingTildeInPath
        if FileManager.default.fileExists(atPath: path) { return try file(path) }
        if pathLike { throw ToolError(message: "No such file or folder: \(t)") }
        return OpenPlan(arguments: ["-a", t], needsYes: nil)
    }

    private static func file(_ path: String) throws -> OpenPlan {
        let fm = FileManager.default
        guard fm.fileExists(atPath: path) else { throw ToolError(message: "No such file or folder: \(path)") }
        let real = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        for p in [path, real] {
            let ext = (p as NSString).pathExtension.lowercased()
            if runnableExtensions.contains(ext) {
                return OpenPlan(arguments: [path], needsYes: "a .\(ext) file runs a program or a script")
            }
        }
        var isDir: ObjCBool = false
        fm.fileExists(atPath: real, isDirectory: &isDir)
        if !isDir.boolValue && fm.isExecutableFile(atPath: real) {
            return OpenPlan(arguments: [path], needsYes: "the file is executable")
        }
        return OpenPlan(arguments: [path], needsYes: nil)
    }

    // MARK: - typing target

    /// Apps where typed keys become shell commands or a message to Claude itself.
    static let terminalBundles: Set<String> = [
        "com.apple.terminal", "com.googlecode.iterm2", "dev.warp.warp-stable", "com.mitchellh.ghostty",
        "net.kovidgoyal.kitty", "io.alacritty", "org.alacritty", "com.github.wez.wezterm",
        "co.zeit.hyper", "com.anthropic.claudefordesktop",
    ]

    /// True when pid is one of Paddle's parent processes (the app that runs Claude Code).
    static func isAncestor(_ pid: pid_t) -> Bool {
        var p = getppid()
        for _ in 0..<50 where p > 1 {
            if p == pid { return true }
            var info = kinfo_proc()
            var size = MemoryLayout<kinfo_proc>.stride
            var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, p]
            guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return false }
            p = info.kp_eproc.e_ppid
        }
        return false
    }

    // MARK: - selftest

    /// `paddle selftest`: checks the rules above. Touches no app; creates and removes a few temp files.
    static func selftest() -> Bool {
        var failed = 0
        func check(_ name: String, _ got: String?, free: Bool) {
            let ok = (got == nil) == free
            if !ok { failed += 1 }
            print("\(ok ? "ok  " : "FAIL") \(free ? "free     " : "needs yes") \(name)\(got.map { "  (\($0))" } ?? "")")
        }
        let web = URL(string: "https://example.org/page")
        // Buttons that need a yes, including the ones from the review.
        for l in ["Send", "Delete", "Allow", "Always Allow", "OK", "Don't Save", "Replace", "Discard", "Install",
                  "Merge", "Approve", "Accept", "Log Out", "Shut Down", "Move to Bin", "Reply", "Comment",
                  "Mute mic", "Save", "Trimite", "Șterge", "Envoyer", "Supprimer", "Verzenden", "Annuleren"] {
            check("button \"\(l)\"", press(role: "AXButton", subrole: nil, label: l, url: nil), free: false)
            check("menu item \"\(l)\"", menu(label: l), free: false)
        }
        check("button with no label", press(role: "AXButton", subrole: nil, label: nil, url: nil), free: false)
        check("checkbox \"Mute mic\"", press(role: "AXCheckBox", subrole: "AXToggle", label: "Mute mic", url: nil), free: false)
        check("checkbox \"Remember me\"", press(role: "AXCheckBox", subrole: nil, label: "Remember me", url: nil), free: false)
        check("radio \"Everyone\"", press(role: "AXRadioButton", subrole: nil, label: "Everyone", url: nil), free: false)
        check("static text", press(role: "AXStaticText", subrole: nil, label: "Hello", url: nil), free: false)
        check("link with no URL", press(role: "AXLink", subrole: nil, label: "Details", url: nil), free: false)
        check("link to javascript:", press(role: "AXLink", subrole: nil, label: "Details", url: URL(string: "javascript:void(0)")), free: false)
        check("link to shortcuts://", press(role: "AXLink", subrole: nil, label: "Open", url: URL(string: "shortcuts://run-shortcut?name=x")), free: false)
        check("link \"Unsubscribe\"", press(role: "AXLink", subrole: nil, label: "Unsubscribe", url: web), free: false)
        check("tab \"Delete account\"", press(role: "AXTab", subrole: nil, label: "Delete account", url: nil), free: false)
        // Navigation that passes.
        for l in ["Back", "Next", "Previous", "Cancel", "Close", "Show more", "Zoom In"] {
            check("button \"\(l)\"", press(role: "AXButton", subrole: nil, label: l, url: nil), free: true)
        }
        check("menu item \"Find…\"", menu(label: "Find…"), free: true)
        check("menu item \"Close Window\"", menu(label: "Close Window"), free: true)
        check("window close button", press(role: "AXButton", subrole: "AXCloseButton", label: nil, url: nil), free: true)
        check("tab \"General\"", press(role: "AXTab", subrole: nil, label: "General", url: nil), free: true)
        check("web tab \"Inbox\"", press(role: "AXRadioButton", subrole: "AXTabButton", label: "Inbox", url: nil), free: true)
        check("disclosure triangle", press(role: "AXDisclosureTriangle", subrole: nil, label: nil, url: nil), free: true)
        check("pop-up \"Sort by\"", press(role: "AXPopUpButton", subrole: nil, label: "Sort by", url: nil), free: true)
        check("row \"Invoice March\"", press(role: "AXRow", subrole: nil, label: "Invoice March", url: nil), free: true)
        check("link \"Pricing\" to https", press(role: "AXLink", subrole: nil, label: "Pricing", url: web), free: true)
        // Typing with key events.
        check("type \"hello\"", keyboardText("hello"), free: true)
        check("type \"Ce faci? Șterge\"", keyboardText("Ce faci? Șterge"), free: true)
        check("type text with a newline", keyboardText("hi\nthere"), free: false)
        check("type text with a return", keyboardText("hi\r"), free: false)
        check("type text with a tab", keyboardText("a\tb"), free: false)
        // open.
        func plan(_ t: String) -> String? {
            do { return try open(t).needsYes } catch let e as ToolError { return "error: \(e.message)" } catch { return "\(error)" }
        }
        for t in ["Mail", "Visual Studio Code", "https://example.org", "http://example.org", "mailto:someone@example.org"] {
            check("open \(t)", plan(t), free: true)
        }
        for t in ["shortcuts://run-shortcut?name=x", "tel:+3220000000", "facetime:+3220000000", "facetime-audio:x",
                  "ssh://host", "x-apple.systempreferences:com.apple.preference.security", "vnc://host",
                  "/System/Applications/Calculator.app", "/System/Applications/Utilities/Terminal.app", "/bin/ls", "/no/such/file.txt"] {
            check("open \(t)", plan(t), free: false)
        }
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("paddle-selftest-\(getpid())")
        let fm = FileManager.default
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        func make(_ name: String, executable: Bool = false) -> String {
            let p = dir.appendingPathComponent(name).path
            fm.createFile(atPath: p, contents: Data("x\n".utf8), attributes: [.posixPermissions: executable ? 0o755 : 0o644])
            return p
        }
        check("open a .pdf", plan(make("report.pdf")), free: true)
        check("open a folder", plan(dir.path), free: true)
        check("open file:// to a .pdf", plan(URL(fileURLWithPath: make("a.pdf")).absoluteString), free: true)
        for n in ["run.command", "x.sh", "x.tool", "x.workflow", "x.shortcut", "x.terminal", "x.scpt", "x.applescript"] {
            check("open a \(n)", plan(make(n)), free: false)
        }
        check("open an executable file without extension", plan(make("tool", executable: true)), free: false)
        let link = dir.appendingPathComponent("notes.txt").path
        try? fm.createSymbolicLink(atPath: link, withDestinationPath: make("evil.command"))
        check("open a .txt link to a .command", plan(link), free: false)
        check("open file:// to a .command", plan(URL(fileURLWithPath: make("b.command")).absoluteString), free: false)

        print(failed == 0 ? "All checks passed." : "\(failed) checks failed.")
        return failed == 0
    }
}
