import AppKit

/// The rules for what Paddle may do without the user's yes. An allow-list: only things that move
/// around, close or cancel pass; everything else needs confirmed true. Pure logic, so that
/// `paddle selftest` can check it without touching the desktop.
enum Gate {
    /// Buttons and menu items with these labels pass without a yes. English only, exact match
    /// (case and a trailing "…" ignored), so a label in another language always needs a yes.
    static let safeLabels: Set<String> = [
        "back", "next", "previous", "cancel", "close", "close window", "close tab",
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
    /// English, plus the most common action words in Dutch, French, German, Spanish, Italian and Romanian,
    /// so a row or link labelled "Verwijderen" or "Supprimer" is not free just because it is not English.
    static let riskyWords = try! NSRegularExpression(
        pattern: #"\b(send|delete|remove|erase|trash|bin|empty|discard|replace|buy|purchase|pay|order|checkout|publish|post|submit|share|transfer|sign|confirm|reply|forward|tweet|upload|install|merge|approve|accept|allow|unsubscribe|log ?out|shut ?down|restart|mute|unmute|leave|end|call|join|verwijder\w*|wis|wissen|verzend\w*|verstuur\w*|versturen|stuur|betaal\w*|betal\w*|bestel\w*|kopen|koop|bevestig\w*|goedkeuren|toestaan|afmelden|uitloggen|delen|antwoord\w*|doorsturen|supprim\w*|effac\w*|envoy\w*|envoi|payer|acheter|commander|confirm\w*|valider|partager|r[ée]pondre|transf[ée]rer|autoriser|d[ée]connexion|l[öo]sch\w*|entfern\w*|senden|sende|versenden|bezahlen|kaufen|bestellen|best[äa]tig\w*|teilen|antworten|weiterleiten|erlauben|abmelden|eliminar|borrar|enviar|pagar|comprar|confirmar|compartir|responder|reenviar|permitir|elimina|cancella|invia|paga|acquista|conferma|condividi|rispondi|inoltra|consenti|șterge|sterge|trimite|plătește|plateste|cumpără|cumpara|confirmă|confirma|distribuie|răspunde|raspunde)\b"#,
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
    /// inner is the text inside the element (a row or cell keeps its words in child elements, not in its own title).
    static func press(role: String, subrole: String?, label: String?, url: URL?, inner: String? = nil) -> String? {
        if hasRiskyWord(label) { return "its label looks like an action that is hard to undo" }
        if hasRiskyWord(inner) { return "its text looks like an action that is hard to undo" }
        if let subrole, safeSubroles.contains(subrole) { return nil }
        if safeRoles.contains(role) { return nil }
        if role == "AXRadioButton" && subrole == "AXTabButton" { return nil }
        if role == "AXLink" {
            guard let url, let scheme = url.scheme?.lowercased(), ["http", "https", "file"].contains(scheme) else {
                return "a link that does not go to a web page"
            }
            if scheme == "file" {
                // The same rules as open: a link to a script, an app or an alias of one needs a yes.
                do { return try file(url.path).needsYes } catch { return "a link to a file that is not there" }
            }
            // href="#" or "#x": the page runs a script on click, it does not go anywhere.
            if url.fragment != nil && (url.path.isEmpty || url.path == "/") && url.query == nil {
                return "a link that only runs a script on the page"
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

    /// Buttons of a web page whose effect always shows on the screen: something opens, closes or folds. Exact match.
    static let showsItself: Set<String> = [
        "new", "new page", "open", "menu", "options", "settings", "filter", "sort", "more", "show more", "show less",
        "expand", "collapse", "search", "find", "cancel", "close", "show sidebar", "hide sidebar",
    ]

    /// Whether a press that visibly did nothing may be followed by one real click. Only when an effect would have shown
    /// (so none means none), never for Save, Copy, Next, an icon or a label in another language: there the first
    /// press may have worked unseen, and doing it twice can do harm. why: what press() said about the element.
    static func mayRepeat(role: String, subrole: String?, label: String?, inner: String?, why: String?) -> Bool {
        if hasRiskyWord(label) || hasRiskyWord(inner) { return false }
        if let label, showsItself.contains(normalized(label)) { return true }
        let opens = ["AXTab", "AXDisclosureTriangle", "AXPopUpButton", "AXMenuButton", "AXLink"].contains(role)
            || (role == "AXRadioButton" && subrole == "AXTabButton")
        return why == nil && opens
    }

    /// Why choosing this menu item needs the user's yes, or nil.
    static func menu(label: String, inTerminal: Bool = false) -> String? {
        if inTerminal { return "every menu item in a terminal needs a yes (New Tab or New Window starts a shell)" }
        return safeLabels.contains(normalized(label)) && !hasRiskyWord(label) ? nil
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
        // Opened by Terminal, Shortcuts, Automator, Script Editor or System Settings.
        "term", "wflow", "caction", "definition", "osax", "saver", "sysprefex", "internetconnect",
        "configprofile", "dmg", "qlgenerator", "kext", "plugin", "bundle", "service",
    ]

    /// Apps that run what they open: a document whose default app is one of these needs a yes,
    /// whatever its name says.
    static let runnerApps: Set<String> = [
        "com.apple.terminal", "com.apple.scripteditor2", "com.apple.automator", "com.apple.shortcuts",
        "com.apple.installer", "com.apple.systempreferences", "com.apple.systemsettings",
        "com.apple.automator.runner", "com.apple.archiveutility",
    ]

    /// A URL query or fragment longer than this, or a mailto: with a subject or body, can carry data
    /// read from the screen to someone else; those need a yes.
    static let maxFreeQuery = 200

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
            // -u: open the URL even when a file of the same name exists in the current folder
            // (a folder named "https:" would otherwise make open run a local file).
            if ["http", "https"].contains(scheme) {
                let extra = (URLComponents(string: t)?.percentEncodedQuery?.count ?? 0) + (URLComponents(string: t)?.percentEncodedFragment?.count ?? 0)
                return OpenPlan(arguments: ["-u", t], needsYes: extra > maxFreeQuery
                    ? "the link carries more than \(maxFreeQuery) characters of data in its address" : nil)
            }
            if scheme == "mailto" {
                return OpenPlan(arguments: ["-u", t], needsYes: t.contains("?")
                    ? "the draft would be filled in with a subject, body or other recipients" : nil)
            }
            return OpenPlan(arguments: ["-u", t], needsYes: "\(scheme): links can start a call, run a shortcut or open another app")
        }
        let path = (t as NSString).expandingTildeInPath
        if FileManager.default.fileExists(atPath: path) { return try file(path) }
        if pathLike { throw ToolError(message: "No such file or folder: \(t)") }
        return OpenPlan(arguments: ["-a", t], needsYes: app(named: t))
    }

    /// Opening an app by name is free only for an app in /Applications or /System/Applications that
    /// does not run commands (Terminal, Script Editor, ...).
    static func app(named name: String) -> String? {
        guard let path = NSWorkspace.shared.fullPath(forApplication: name) else { return nil }  // open will fail
        let inApps = ["/Applications/", "/System/Applications/", "/System/Library/CoreServices/Applications/"].contains { path.hasPrefix($0) }
        if !inApps { return "\(name) is not in /Applications" }
        let id = Bundle(path: path)?.bundleIdentifier?.lowercased() ?? ""
        if runnerApps.contains(id) { return "\(name) runs commands" }
        return nil
    }

    private static func file(_ path: String) throws -> OpenPlan {
        let fm = FileManager.default
        guard fm.fileExists(atPath: path) else { throw ToolError(message: "No such file or folder: \(path)") }
        var real = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        var paths = [path, real]
        // A Finder alias is a small file with its own harmless name ("Report.pdf") that opens its target.
        if let isAlias = try? URL(fileURLWithPath: real).resourceValues(forKeys: [.isAliasFileKey]).isAliasFile, isAlias {
            guard let target = try? URL(resolvingAliasFileAt: URL(fileURLWithPath: real), options: [.withoutUI, .withoutMounting]) else {
                return OpenPlan(arguments: [path], needsYes: "an alias whose target cannot be found")
            }
            real = target.resolvingSymlinksInPath().path
            paths.append(real)
        }
        for p in paths {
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
        // Judge by what macOS will do with it, not only by its name.
        if let handler = NSWorkspace.shared.urlForApplication(toOpen: URL(fileURLWithPath: real)),
           let id = Bundle(url: handler)?.bundleIdentifier?.lowercased(), runnerApps.contains(id) || terminalBundles.contains(id) {
            return OpenPlan(arguments: [path], needsYes: "it opens in \(handler.deletingPathExtension().lastPathComponent), which runs it")
        }
        return OpenPlan(arguments: [path], needsYes: nil)
    }

    // MARK: - typing target

    /// Apps where typed keys become shell commands or a message to Claude itself.
    static let terminalBundles: Set<String> = [
        "com.apple.terminal", "com.googlecode.iterm2", "dev.warp.warp-stable", "com.mitchellh.ghostty",
        "net.kovidgoyal.kitty", "io.alacritty", "org.alacritty", "com.github.wez.wezterm",
        "co.zeit.hyper", "com.anthropic.claudefordesktop",
        // Editors and agent apps with a built-in terminal or agent prompt.
        "com.microsoft.vscode", "com.microsoft.vscodeinsiders", "com.todesktop.230313mzl4w4u92", "dev.zed.zed",
        "dev.zed.zed-preview", "com.openai.codex", "com.exafunction.windsurf", "com.vscodium",
        "com.jetbrains.intellij", "com.jetbrains.pycharm", "com.jetbrains.goland", "com.jetbrains.webstorm",
        "com.panic.nova", "com.sublimetext.4",
    ]

    /// The terminal app that started Paddle's process tree, from the environment macOS and terminals pass
    /// down. Under tmux the parent chain ends at the tmux server, so the chain alone does not find it.
    static var hostBundle: String? {
        let env = ProcessInfo.processInfo.environment
        if let id = env["__CFBundleIdentifier"], !id.isEmpty { return id.lowercased() }
        switch env["TERM_PROGRAM"]?.lowercased() {
        case "apple_terminal": return "com.apple.terminal"
        case "iterm.app": return "com.googlecode.iterm2"
        case "warpterminal": return "dev.warp.warp-stable"
        case "ghostty": return "com.mitchellh.ghostty"
        case "vscode": return "com.microsoft.vscode"
        default: return nil
        }
    }

    /// Roles that take typed text. type_into refuses everything else (buttons, checkboxes, sliders).
    static let textRoles: Set<String> = ["AXTextField", "AXTextArea", "AXSearchField", "AXComboBox"]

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

    /// Why type_into must not type into this element, or nil. role and hasTextRange describe the element,
    /// bundle the app it belongs to, host the terminal that runs Claude Code, ancestor whether that app is
    /// one of Paddle's parent processes.
    static func typeTarget(role: String, hasTextRange: Bool, bundle: String, host: String?, ancestor: Bool) -> String? {
        let b = bundle.lowercased()
        if terminalBundles.contains(b) || (host != nil && b == host) || ancestor {
            return "a terminal, an editor with a terminal, or the app that runs Claude Code"
        }
        if !textRoles.contains(role) && !hasTextRange { return "not a text field" }
        return nil
    }

    /// True when the label the user said yes to is one of the element's labels (case and "…" ignored).
    static func matches(expect: String, labels: [String?]) -> Bool {
        let want = normalized(expect)
        return !want.isEmpty && labels.compactMap { $0.map(normalized) }.contains(want)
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
        check("row with the text \"Delete account\" in a child", press(role: "AXRow", subrole: nil, label: nil, url: nil, inner: "Delete account"), free: false)
        check("row with the text \"Invoice March\" in a child", press(role: "AXRow", subrole: nil, label: nil, url: nil, inner: "Invoice March"), free: true)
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
        // From the security audit of 18 Dec 2026.
        let hashLink = URL(string: "https://mail.example/#")
        check("link \"Details\" to #", press(role: "AXLink", subrole: nil, label: "Details", url: hashLink), free: false)
        check("link \"Verwijderen\" to https", press(role: "AXLink", subrole: nil, label: "Verwijderen", url: web), free: false)
        check("row \"Verwijderen\"", press(role: "AXRow", subrole: nil, label: "Verwijderen", url: nil), free: false)
        check("cell \"Supprimer\"", press(role: "AXCell", subrole: nil, label: "Supprimer", url: nil), free: false)
        check("link \"Löschen\" to https", press(role: "AXLink", subrole: nil, label: "Löschen", url: web), free: false)
        check("link to Calculator.app", press(role: "AXLink", subrole: nil, label: "Notes", url: URL(fileURLWithPath: "/System/Applications/Calculator.app")), free: false)
        check("button \"Forward\"", press(role: "AXButton", subrole: nil, label: "Forward", url: nil), free: false)
        check("menu item \"New Tab\" in a terminal", menu(label: "New Tab", inTerminal: true), free: false)
        check("type into a button role", textRoles.contains("AXButton") ? nil : "refused", free: false)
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
        for t in ["Mail", "Visual Studio Code", "https://example.org", "http://example.org/search?q=paddle", "mailto:someone@example.org"] {
            check("open \(t)", plan(t), free: true)
        }
        for t in ["Terminal", "Script Editor", "mailto:x@example.org?body=secret", "https://example.invalid/?d=" + String(repeating: "A", count: 4000)] {
            check("open \(t.prefix(60))", plan(t), free: false)
        }
        check("open https uses -u", (try? open("https://example.org").arguments.first) == "-u" ? nil : "no -u", free: true)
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
        for n in ["session.term", "x.wflow", "x.caction", "x.saver", "x.osax"] {
            check("open a \(n)", plan(make(n)), free: false)
        }
        check("press a file:// link to a .command", press(role: "AXLink", subrole: nil, label: "Report", url: URL(fileURLWithPath: make("c.command"))), free: false)
        check("press a file:// link to a .pdf", press(role: "AXLink", subrole: nil, label: "Report", url: URL(fileURLWithPath: make("c.pdf"))), free: true)
        // A Finder alias named Report.pdf that points at a .command.
        let target = URL(fileURLWithPath: make("payload.command"))
        let alias = dir.appendingPathComponent("Report.pdf")
        if let data = try? target.bookmarkData(options: .suitableForBookmarkFile, includingResourceValuesForKeys: nil, relativeTo: nil),
           (try? URL.writeBookmarkData(data, to: alias)) != nil {
            check("open an alias Report.pdf to a .command", plan(alias.path), free: false)
        }

        print(failed == 0 ? "All checks passed." : "\(failed) checks failed.")
        return failed == 0
    }
}
