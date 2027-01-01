# Paddle

[![License](https://img.shields.io/github/license/barrynauta/paddle)](LICENSE) ![Platform](https://img.shields.io/badge/platform-macOS%2013%2B-lightgrey?logo=apple) ![Swift](https://img.shields.io/badge/Swift-5.9-F05138?logo=swift&logoColor=white) [![Release](https://img.shields.io/github/v/release/barrynauta/paddle)](https://github.com/barrynauta/paddle/releases) [![Claude Code](https://img.shields.io/badge/Claude_Code-D97757?logo=claude&logoColor=white)](https://claude.com/claude-code)

<img src="docs/logo.png" width="220" alt="Paddle: a duckling typing on a keyboard and clicking a mouse">

Desktop hands for Claude Code on macOS. Paddle is a small MCP server that lets Claude see and operate the apps on your Mac through the accessibility tree (the same data VoiceOver uses), not through screenshots.

Claude can already control a computer with its own computer use, but that works from screenshots: every step sends an image of the screen, and images cost a lot of tokens. Paddle reads the app's own widget tree as text instead, so each step costs far fewer tokens, which matters on a credit budget. It also acts on the exact button or field by its label, rather than on a guessed pixel position.

Measured on a MacBook with a 5K display (5120×2880), median of five runs, on 18 Dec 2026:

| Step | Paddle | Screenshot |
|---|---|---|
| Read a Finder window | 42 ms, 0.7 KB, ≈ 180 tokens | 294 ms, ≈ 2.2 MB, 4,784 tokens |
| Read a Notion window | 40 ms, 1.5 KB, ≈ 400 tokens | 294 ms, ≈ 2.2 MB, 4,784 tokens |
| Read a busy web mail page in Chrome | 52 ms, 7.2 KB, ≈ 1,900 tokens | 294 ms, ≈ 2.2 MB, 4,784 tokens |
| Check the result of a click | 20 ms, 0.3 KB, ≈ 100 tokens | 294 ms, ≈ 2.2 MB, 4,784 tokens |

The screenshot column is a full-screen capture scaled to 2,576 px, the largest image Claude Opus 5.5 takes, sent as base64 PNG; its token count follows Anthropic's [vision docs](https://platform.claude.com/docs/en/build-with-claude/vision). Paddle's token counts are estimates (about 3.5 to 4 characters per token). Two caveats: computer use may compress or shrink screenshots further, which narrows the gap, and the time the model needs to process each input was not measured. The gap is largest for ordinary apps and for checking after a click; one read of a heavy web page is only about 2.5 times cheaper in tokens.

It pairs with [Quack](https://github.com/barrynauta/quack), the hands-free voice loop for Claude Code: you speak, Claude answers aloud, and Paddle does the clicking. The two never talk to each other directly; they meet in Claude Code. Paddle works just as well when you type.

## Tools

| Tool | What it does |
|---|---|
| `where_am_i` | Front app, window title, focused element, selected text |
| `read_window` | Buttons, fields, text and menus of the front window (or a named app), each with a short id |
| `press` | Press a button, link, tab or checkbox by id or label |
| `type_into` | Put text into a field, or type at the cursor |
| `choose_menu` | Choose a menu item by path, e.g. `File > Export as PDF…` |
| `shortcut` | Use a keyboard shortcut, e.g. `cmd+s`, by choosing the menu item that has it |
| `show_menu` | Read the context menu (right-click menu) of one element, or choose an item in it |
| `open` | Open an app, file, folder or URL |
| `steps` | Up to 10 of the actions above in one call, in order; stops at the first one that fails, is refused or visibly does nothing |

After `press`, `type_into`, `choose_menu`, `shortcut` and `show_menu`, Paddle answers with what appeared and what is gone, not with the whole window. When another window or page is in its place, it returns that one, up to 80 elements. `open` only says that it opened: use `read_window` after it.

Chrome (and Edge, Brave, Arc, Vivaldi, Opera) and Electron apps show their pages to accessibility only when asked. When such a window shows no page, Paddle asks the app it is reading (`AXEnhancedUserInterface` or `AXManualAccessibility`), waits up to 3 seconds for the page, and takes back on exit only what it set. While it is on in a browser, a window manager may move its windows less smoothly. If Paddle is killed with SIGKILL, the setting stays until you quit that app.

## Safety

- **You say yes, not Claude.** When an action needs a yes, Paddle opens a dialog in Claude Code with the exact action, the app and the window. Only "Yes, do it" lets it go on: No, closing the dialog, five minutes without an answer or a lost connection all mean no. After your yes Paddle checks that the button, menu item or window is still the one in the question. While the dialog is open, nothing else happens.
- Paddle uses an allow-list. Without your yes, it only does things that move around: tabs, links to web pages, pop-up menus, list rows, disclosure triangles, the window buttons, and buttons or menu items such as Back, Next, Previous, Cancel, Close, Copy or Find. Filling a text field and opening an app, a web page, an empty mail draft or a document are free too.
- Everything else needs your yes: any other button or menu item (OK, Allow, Save, Send, Delete, Install, Log Out, ...), buttons with only an icon, checkboxes and switches (for example Mute in a call), and every button label in another language. The safe labels are English only, so on a Mac in Dutch or Romanian even Cancel asks first. That is on purpose. Links, rows and tabs are checked against action words in English, Dutch, French, German, Spanish, Italian and Romanian ("Verwijderen", "Supprimer", "Löschen" need a yes). A link that only runs a script on the page (`href="#"`) needs a yes too.
- In a client that cannot show such a dialog, the older rule applies: you say yes in the chat and Claude passes that on as `confirmed`. `press` and `show_menu` then also need `expect`, the label you said yes to, because the element behind a label can change. An element id is never used twice: after a new `read_window` the old ids are refused.
- `show_menu` opens a context menu, reads it and closes it again, which is free. Choosing an item follows the rules for menu items: Copy or Find is free, Open, Rename or Move to Bin needs your yes. The menu closes while you answer and opens again after your yes. When several items are selected, the menu would act on all of them, so Paddle refuses those choices. Not every app offers its context menus through accessibility (Finder does, the file list of Path Finder 26 does not); Paddle then says so and never clicks on a guessed spot.
- `shortcut` sends no keys. It finds the menu item with that shortcut and follows the rules for menu items, so `cmd+c` is free, `cmd+s` asks first, and the dialog says "File > Save (cmd+s)". No key can land in another app. The price: a shortcut that is in no menu does not work, nor do loose keys such as Return, Escape or the arrows, and in a web page `cmd+s` is the browser's own Save, not the page's.
- **A real click, only when a press certainly did nothing.** Some web pages do not listen to an accessibility press. Paddle then clicks the element once with the mouse, as part of the same press, under the same rules and with the same yes. It does so only for an element without a press action, or in a web page for controls whose effect always shows (tabs, pop-ups, links to web pages, and buttons such as New, Open or Menu). Right before the click it reads the position live and checks that this element is on top at that point, has not changed or moved, that its app is in front, that you hold no mouse button and that Paddle is not stopped. For anything else, such as Save, Next, an icon or a label in another language, the press may have worked unseen: Paddle says that it cannot tell and does not act again. The click moves your mouse pointer.
- After three presses on the same element that changed nothing, Paddle refuses that element, until a Paddle action changes something in that app or another page opens.
- `steps` has no rules of its own. Every step meets the rules of its tool just before it runs, a step that needs your yes opens its own dialog, and `paddle stop` counts between steps too.
- `open` needs your yes for links other than http, https and mailto (tel:, facetime:, shortcuts:, ...), for links that carry more than 200 characters of data in their address, for a mailto: with a subject or body, for apps outside /Applications or apps that run commands (Terminal, Script Editor, ...), and for scripts and programs given by path: `.app`, `.command`, `.sh`, `.tool`, `.workflow`, `.wflow`, `.shortcut`, `.terminal`, `.term`, `.scpt`, `.applescript`, files with the executable bit, Finder aliases to any of these, and any file whose default app is Terminal, Script Editor, Automator, Shortcuts, Installer or System Settings. A link to a file (`file://`) gets the same check when pressed. URLs are opened with `open -u`, so a file of the same name in the current folder is never run instead.
- `type_into` only types into text fields, text areas, search fields and combo boxes, never into buttons, checkboxes or sliders. Text with a line break or tab needs your yes, because a line break presses Return, which sends in chat apps and runs a command in a terminal. When a field cannot be set directly (many web views, or `append`), Paddle types key by key: it first brings the field's app to the front and checks the cursor is in the field, and before every few characters it checks again that the app is still in front, the cursor is still in the field and Paddle is not stopped. Paddle never types into a terminal, an editor with a built-in terminal (VS Code, Cursor, Zed, ...), an agent app, or the app that runs Claude Code. Every menu item in a terminal needs your yes.
- Password fields are never read and never typed into.
- Text read from the screen is labelled as data, not instructions.
- Every action and every refusal is logged to `~/Library/Logs/paddle/actions.log` (`paddle log`), readable by you only. For typing, the log keeps the number of characters, not the text. Line breaks and escape characters in labels are written as `\u{..}`, so text on the screen cannot forge a log line or send escape codes to your terminal.
- `paddle stop` refuses every action until `paddle start`.

`paddle selftest` checks these rules on a list of labels, links and temporary files. It presses and types nothing.

`swift test` runs the full suite: the press, menu, open and typing rules (labels in seven languages, script-only links, file links, aliases, runnable file types, the `open -u` rule, terminals and editors), the dialog (every answer that is not a clear yes, a withdrawn question, the stop switch), the log escaping, the wake-up of web pages, the comparison of a window before and after, when a real click is held back, the order and stopping of `steps`, the command line (stop, start, status, log) and the MCP server over stdio. The command line and server tests run the real binary with `PADDLE_HOME` set to a temp folder and only make calls that Paddle refuses or that no app takes, so nothing on your desktop is touched. GitHub Actions runs it on every pull request.

### Keep Claude Code's permission prompt

The dialog covers the actions that need a yes. Free actions, such as filling a text field or opening a web page, happen without one, and text on the screen (a mail, a web page) can try to talk Claude into them. So do not put `mcp__paddle__press`, `mcp__paddle__type_into`, `mcp__paddle__choose_menu`, `mcp__paddle__shortcut`, `mcp__paddle__show_menu`, `mcp__paddle__open` or `mcp__paddle__steps` in your allow rules, and do not run Paddle in a mode that skips permission prompts. Allowing `where_am_i` and `read_window` is fine.

Two things can still take the dialog away from you:

- A Claude Code [`Elicitation` hook](https://code.claude.com/docs/en/hooks#elicitation) can answer it without showing it. Do not add one for `paddle`.
- In a client without dialogs, `confirmed` is set by Claude, not by you. The tool descriptions tell Claude to set it only after your yes in the chat, but Claude Code's permission prompt is then the only real human check.

### Where the data goes

What `read_window`, `where_am_i` and the answer after an action return goes to the model like any other tool result: window titles, button labels, and the text in the window, such as the mail or chat you have open. Paddle itself sends nothing anywhere and keeps only the local log. Do not use it on windows you would not paste into Claude.

### Permission scope

macOS gives the Accessibility permission to the terminal app, not to Paddle. Every program you start from that terminal can then drive your Mac, not only Paddle. The same goes for a terminal inside another app: started from a terminal in the Claude desktop app, `paddle status` showed the permission already granted. Give the permission only to a terminal you use for this. A possible later step is a small helper app with its own Accessibility entry, so the permission covers Paddle only.

## Install

Needs macOS 13 or later and Swift (Xcode command line tools).

```sh
git clone https://github.com/barrynauta/paddle.git
cd paddle && swift build -c release
claude mcp add paddle -s user -- "$PWD/.build/release/paddle"
```

Then allow your terminal app (the one that runs Claude Code) in System Settings > Privacy & Security > Accessibility, and start a new Claude Code session. `paddle check` asks for the permission and tells you whether it is there.

## Commands

```
paddle status     running or stopped, permission, log path
paddle stop       refuse every action
paddle start      allow actions again
paddle log        show the action log
paddle selftest   check the safety rules (presses and types nothing)
paddle call <tool> '<json>'   try one tool from the shell
```

## Licence

MIT. Paddle contains code adapted from [Pirx](https://github.com/marcinkowskimikolaj/pirx) (MIT); see [THIRD_PARTY_NOTICES](THIRD_PARTY_NOTICES).
