import ApplicationServices

/// A keyboard shortcut such as cmd+shift+s. Paddle sends no keys for it: it looks for the menu item that has
/// this shortcut and chooses that item. So the user reads "File > Save" and not only "cmd+s", the rules of
/// choose_menu apply, and no key can land in another app. Pure logic, so the tests can check it.
struct Shortcut: Equatable {
    enum Key: Equatable {
        case character(String)  // upper case
        case code(Int)          // a key without a printed character, by its virtual key code
    }

    let key: Key
    /// As the accessibility API counts them: 1 shift, 2 option, 4 control, 8 no command.
    let modifiers: Int

    static let shift = 1, option = 2, control = 4, noCommand = 8

    static let named: [String: Int] = [
        "return": 36, "enter": 36, "tab": 48, "space": 49, "delete": 51, "backspace": 51, "escape": 53, "esc": 53,
        "forwarddelete": 117, "home": 115, "end": 119, "pageup": 116, "pagedown": 121,
        "left": 123, "right": 124, "down": 125, "up": 126,
        "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100, "f9": 101,
        "f10": 109, "f11": 103, "f12": 111,
    ]

    /// "cmd+shift+s", "Command + S" or "⇧⌘S". Nil when it is not one key with modifiers.
    static func parse(_ text: String) -> Shortcut? {
        var rest = text.lowercased().filter { !$0.isWhitespace }
        var mods = Set<String>()
        let symbols: [Character: String] = ["⌘": "cmd", "⇧": "shift", "⌥": "option", "⌃": "control"]
        while let c = rest.first, let m = symbols[c] {
            guard mods.insert(m).inserted else { return nil }
            rest.removeFirst()
            if rest.count > 1, rest.first == "+" { rest.removeFirst() }
        }
        let words = ["command": "cmd", "cmd": "cmd", "shift": "shift", "option": "option", "opt": "option", "alt": "option",
                     "control": "control", "ctrl": "control"]
        while let plus = rest.dropFirst().firstIndex(of: "+"), let m = words[String(rest[..<plus])] {
            guard mods.insert(m).inserted else { return nil }
            rest = String(rest[rest.index(after: plus)...])
        }
        let key: Key
        if let code = named[rest] { key = .code(code) } else if rest.count == 1 { key = .character(rest.uppercased()) } else { return nil }
        // A bare letter is typing, not a shortcut. A function key alone can be one.
        if mods.isDisjoint(with: ["cmd", "control", "option"]), case .character = key { return nil }
        return Shortcut(key: key, modifiers: (mods.contains("shift") ? shift : 0) + (mods.contains("option") ? option : 0)
                        + (mods.contains("control") ? control : 0) + (mods.contains("cmd") ? 0 : noCommand))
    }

    /// Whether a menu item with these accessibility values has this shortcut.
    func matches(character: String?, code: Int?, modifiers: Int?) -> Bool {
        guard modifiers ?? 0 == self.modifiers else { return false }
        let printed = character.flatMap { c in c.unicodeScalars.contains { $0.properties.generalCategory == .control } || c.isEmpty ? nil : c.uppercased() }
        switch key {
        case .character(let c): return printed == c
        case .code(let k): return printed == nil && code == k
        }
    }
}

extension AX {
    struct ShortcutItem { let element: AXUIElement; let path: [String]; let enabled: Bool }

    /// Every item in a menu bar with this shortcut. Hidden look-alikes with the same path count once.
    static func items(with shortcut: Shortcut, in menuBar: AXUIElement) -> [ShortcutItem] {
        var hits: [ShortcutItem] = []
        var visited = 0
        func walk(_ menu: AXUIElement, _ path: [String]) {
            guard path.count < 6 else { return }
            for item in menuItems(menu) {
                visited += 1
                guard visited < 5000 else { return }
                guard let title = string(item, kAXTitleAttribute) else { continue }
                let here = path + [title]
                if !path.isEmpty, shortcut.matches(character: attr(item, kAXMenuItemCmdCharAttribute) as? String,
                                                   code: (attr(item, kAXMenuItemCmdVirtualKeyAttribute) as? NSNumber)?.intValue,
                                                   modifiers: (attr(item, kAXMenuItemCmdModifiersAttribute) as? NSNumber)?.intValue),
                   !hits.contains(where: { $0.path == here }) {
                    hits.append(ShortcutItem(element: item, path: here, enabled: bool(item, kAXEnabledAttribute) != false))
                }
                if !children(item).isEmpty { walk(item, here) }
            }
        }
        walk(menuBar, [])
        return hits
    }
}
