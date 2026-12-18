# Paddle

<img src="docs/logo.png" width="220" alt="Paddle: a duckling typing on a keyboard and clicking a mouse">

Desktop hands for Claude Code on macOS. Paddle is a small MCP server that lets Claude see and operate the apps on your Mac through the accessibility tree (the same data VoiceOver uses), not through screenshots.

Claude can already control a computer with its own computer use, but that works from screenshots: every step sends an image of the screen, and images cost a lot of tokens. Paddle reads the app's own widget tree as text instead, so each step costs far fewer tokens, which matters on a credit budget. It also acts on the exact button or field by its label, rather than on a guessed pixel position.

It pairs with [Quack](https://github.com/barrynauta/quack), the hands-free voice loop for Claude Code: you speak, Claude answers aloud, and Paddle does the clicking. The two never talk to each other directly; they meet in Claude Code. Paddle works just as well when you type.

## Tools

| Tool | What it does |
|---|---|
| `where_am_i` | Front app, window title, focused element, selected text |
| `read_window` | Buttons, fields, text and menus of the front window (or a named app), each with a short id |
| `press` | Press a button, link, tab or checkbox by id or label |
| `type_into` | Put text into a field, or type at the cursor |
| `choose_menu` | Choose a menu item by path, e.g. `File > Export as PDF…` |
| `open` | Open an app, file, folder or URL |

## Safety

- Buttons and menu items such as Send, Delete, Buy, Post or Submit are refused unless Claude passes `confirmed`, which it may only do after you said yes to that exact action.
- Password fields are never read and never typed into.
- Text read from the screen is labelled as data, not instructions.
- Every action is logged to `~/Library/Logs/paddle/actions.log` (`paddle log`).
- `paddle stop` refuses every action until `paddle start`.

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
paddle call <tool> '<json>'   try one tool from the shell
```

## Licence

MIT
