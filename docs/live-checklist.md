# Live checklist: wake-up, real click, difference, steps

The tests never touch a real app, so these need you at the Mac. Use a build of this branch and a new Claude Code session. `paddle log` shows what happened.

**Web page in Chrome**
- [ ] Quit and reopen Chrome, open a news page, ask Claude to read the window: the text of the page is there, within about 3 seconds the first time and faster the second time.
- [ ] `paddle log` has one line "asked Google Chrome to show its pages to accessibility", and none for other apps.
- [ ] End the Claude Code session: moving Chrome windows feels as before.
- [ ] With VoiceOver on before the read: it still reads pages after the session ends.
- [ ] Press a link: the answer is the new page, not a list of differences.

**Electron app (Slack, Obsidian or Notion)**
- [ ] Read its window right after starting it: more than the toolbar is there.

**Notion "New"** (in a test database)
- [ ] Press "New": one dialog, then exactly one new page. The log shows the press and then "real click on".
- [ ] The same with another window over the button: Paddle brings Notion forward first, or says why it did not click.
- [ ] The same on a second screen.
- [ ] Press "New" while you scroll the page: no click on something else.

**Must not click twice**
- [ ] A button that works but shows nothing (for example Save on a test page): the answer says Paddle cannot tell, and it happened once.
- [ ] The same dead button three times, then a fourth: refused, without a dialog.

**Difference after an action**
- [ ] Type in a search field: only the changed lines come back.
- [ ] Choose Edit > Copy in TextEdit: "Something was copied to the clipboard."
- [ ] The same with the shortcut cmd+c: the same answer.
- [ ] A large page (a long mail list): the answer comes within a few seconds.

**steps**
- [ ] Two steps that each need a yes: two dialogs. Yes, then No: the answer says step 1 done, step 2 not.
- [ ] `paddle stop` in another terminal while the second dialog is open, then Yes: nothing more happens. Then `paddle start`.
- [ ] Escape in Claude Code during the steps: no next step starts.
