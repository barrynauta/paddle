# Paddle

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
