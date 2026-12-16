# Claude history — Omarchy plugin

> ⚠️ **Vibe-coded.** Written by an AI coding agent (Claude Code) from prompts.
> It works and has tests, but read the code before you enable it: Omarchy
> plugins run unsandboxed inside `omarchy-shell`.

A centered overlay menu for the [Omarchy shell](https://omarchy.org/) that lists
your **Claude Code chat history** and lets you **resume** any chat from the keyboard.

![Opening the menu over a terminal, browsing chats with their preview, filtering by typing and resuming one](docs/gifs/overview.gif)

<sub>Every chat, project and message in these GIFs is made up.</sub>

- Chats are grouped by day (Today, Yesterday, the weekday, then the month), newest
  first, one line each with Claude's AI-generated title; the selected one also shows
  its project folder and number of prompts.
- Every project that still has a resumable chat is a **tab**; the menu opens on the
  tab of the focused terminal's folder.
- A **preview** of the selected chat's last messages sits beside the list: your
  messages in an accent bubble, Claude's as plain text under its name, with its markdown cleaned
  into headings, lists, quotes, code boxes and tables, and LaTeX turned into readable
  Unicode (`\hat\beta_0` → `β̂₀`).
- Chats that are **running right now** carry an accent dot; resuming one **focuses
  its window** (or its tmux pane) instead of starting a second `claude` on the same
  transcript.
- Searching marks the matching letters with a highlighter, ignoring accents and case.
- `Ctrl+F` switches to a **search inside the messages**: it lists the chats whose
  conversation holds the words, each with the passage it was found in, and the preview
  opens on that message, outlined, with the words highlighted.
- **Rename** a chat (`Ctrl+E`), with the same `custom-title` entry Claude Code's
  `/rename` writes, and **pin** chats to the top (`Ctrl+S`).
- Messages keep their **bold**, *italics* and `inline code`, and tables are drawn as
  tables. Code is **syntax-highlighted in any language**, in the colors of your theme's
  own terminal palette (`colors.toml`): keywords red, functions and types yellow,
  strings green, numbers magenta, built-ins orange, attributes cyan, calls blue,
  comments faint italic. About 80 fence names map to a dozen language families, and
  an unknown one still gets strings, numbers, calls, types and comments.
- Jump to any project with `Ctrl+P`: type part of its name, `↵` to go. Tabs are ordered
  by number of chats (most first), and the menu opens on the project of the terminal you were in.
- Scroll the preview (`Ctrl+↑/↓`) or open the **whole conversation** in the reader
  (`Ctrl+O`): read like a document, with times in a gutter, a button back and one to
  resume, and a map of the chat on the right edge that shows where you are and where a
  search landed (click it to jump). It opens on the newest message, or on the one a
  message search found.
- Keyboard shortcuts stay out of the way: `F1` (or the `?` button) lists them all.
- Follows your Omarchy theme and language, like the rest of the shell.

## A closer look

### Search inside the messages

`Ctrl+F`, then a few words: each chat shows the passage it matched, the preview opens
on that message, and `Ctrl+O` reads the whole chat from there.

![Searching the messages for "close handshake", moving between the two matching chats and opening one at the match](docs/gifs/message-search.gif)

### Read a whole chat

`Ctrl+O` opens the selected chat across the card, with its formatting, who said what
and when. Arrows and `PgUp`/`PgDn` scroll, `Home`/`End` jump, `Esc` goes back.

![Reading a whole chat: code with its language, a table, scrolling and jumping to the end](docs/gifs/reader.gif)

### Move between projects

Hold `Alt` to number the tabs and press a number to jump; `Ctrl+P` picks a project by
name; `Tab` steps through them; `@word` filters by folder from any tab.

![Jumping to a project tab with Alt+3, picking one with Ctrl+P, stepping with Tab and filtering with @dot](docs/gifs/projects.gif)

### Pin and rename

`Ctrl+S` pins a chat to the top; `Ctrl+E` renames it, and Claude Code sees the new
name too.

![Pinning a chat under the gold PINNED header, then renaming an untitled chat](docs/gifs/organize.gif)

## Keys inside the menu

The menu keeps its shortcuts out of sight: press `F1` for a screen with all of them.

![Pressing F1 to show every shortcut, and F1 again to go back](docs/gifs/shortcuts.gif)

| Key | Action |
|---|---|
| type | Filter by title, last prompt and folder (`@word` matches the folder only) |
| `Ctrl+F` | Switch between searching titles and searching inside the messages (3+ letters) |
| `Tab` / `Shift+Tab` | Next / previous project tab |
| `Alt+1` … `Alt+9` | Jump to that tab (`Alt+1` is All); hold `Alt` to see the numbers |
| `Ctrl+P` | Pick a project by typing part of its name (most chats first) |
| `↑` / `↓`, `Ctrl+J` / `Ctrl+K`, `PgUp` / `PgDn` | Move the selection |
| `Enter` / click | Resume the chat in a terminal in its folder, or focus it if open |
| `Shift+Enter` / right click | Copy `cd <folder> && claude --resume <id>` |
| `Ctrl+E` | Rename the chat (`Enter` saves, `Esc` cancels) |
| `Ctrl+S` | Pin or unpin the chat |
| `Ctrl+↑` / `Ctrl+↓` | Scroll the preview |
| `Ctrl+O` | Read the whole conversation in the menu (`↑↓`, `PgUp`/`PgDn`, `Home`/`End`; `Esc` goes back) |
| `Ctrl+H` | Show or hide archived chats (transcript gone, can't be resumed) |
| `Ctrl+R` | Reload |
| `Esc` | Clear the search, leave the message search, or close |
| `F1` | Show or hide every shortcut with a short description |

## Install

```bash
omarchy plugin add https://github.com/Cache21/omarchy-claude-history --enable
omarchy bar put manuel-artia.claude-history --section right   # optional bar icon
```

Bind it to a key in `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + ALT + C", "Claude history", "omarchy-shell shell toggle manuel-artia.claude-history '{}'")
```

The payload can carry a search to open with: `'{"query":"omarchy"}'`.

## How it works

`bin/claude-history` does the reading; the QML only draws.

- **list** — sessions from `~/.claude/history.jsonl` (one line per prompt), titled
  from the `ai-title` / `custom-title` entries in each transcript under
  `~/.claude/projects/`. A session without a transcript is *archived*. Running
  sessions come from `~/.claude/sessions/<pid>.json`, checked against the process
  start time so a recycled pid doesn't count.
- **preview** — the last sixteen user/assistant messages (with a query, the ones
  around the first message that holds it) of a transcript, without tool
  calls, slash-command echoes, reminders or compaction summaries, as plain blocks.
- **resume** — focuses the running session's window (walking up to the terminal, or
  through tmux to the client attached to its pane), or opens
  `omarchy-launch-tui claude --resume <id>` in the chat's folder.
- **context** — the focused terminal's folder, which picks the opening tab.
- **search** — `rg` narrows the transcripts to lines holding the query's longest word
  (accent-tolerant), then only the text of your messages and Claude's replies is
  checked for every word; tool output never matches.
- **rename** — appends a `custom-title` entry to the transcript, as `/rename` does.
- **pin** — pinned ids live in `~/.local/state/omarchy-claude-history/pins`; the
  transcripts are never touched for this.
- **full** — the whole conversation as JSON blocks, for the reader.
- **transcript** / **read** — the same as plain text, or in `less` in a terminal,
  for use outside the menu.

Honors `CLAUDE_CONFIG_DIR`. Session ids are validated as UUIDs and passed as
arguments, never through a shell. Everything from transcripts is shown as plain
text, and the search highlight is drawn behind the text rather than as markup. Code
colors and formatting are built from fixed styles over fully escaped text, with colors
validated as `#rrggbb`.

## Tests

```bash
node tests/model.test.js     # filtering, tabs, day groups, highlight ranges, parsing, code highlighting
bash tests/preview.test.sh   # markdown and LaTeX cleanup of the preview
bash tests/helper.test.sh    # rename, pin, transcript search, plain-text transcript
```

## License

MIT
