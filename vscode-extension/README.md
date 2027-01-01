# TermQ for VS Code

Your [TermQ](https://github.com/eyelock/TermQ) board inside VS Code. TermQ is a
macOS app that keeps terminal sessions as cards on a Kanban board.

New here? Run **TermQ: Get Started** for a short walkthrough.

TermQ ships with it: **Settings → Integrations → VS Code Extension → Install**.
TermQ offers an update when it carries a newer version.

## How it works

The app saves its board to `board.json` in Application Support. The extension
reads that file and never writes it: changes go through TermQ's MCP server and
URL scheme. Terminals opened here are VS Code terminals set up
from the card.

## What you can do with a card

| Action | Icon | Notes |
|---|---|---|
| Open | — | A VS Code terminal set up the way TermQ sets up that card |
| Show in TermQ | terminal | Brings the app forward and selects the card |
| Add Worktree Folder to Workspace | folder | Adds the worktree to *this* window, not a new one |
| Reveal in Finder / Copy Path | — | The usual |

A single click opens the terminal; change that with `termq.clickAction`. The two
icons appear on hover, and everything is on the right-click menu and in the
command palette under **TermQ:**.

### The terminal matches TermQ's configuration

Mirrors `TerminalSessionManager.startDirectProcess` and `runInitCommand`:

- the card's `shellPath` as a **login shell** (`-l`), as the app execs it
- the card's `workingDirectory` as cwd
- TermQ's global environment variables, with the card's own layered on top
- the card's `initCommand` typed in once the shell is up — for a harness card
  that is the `ynh run …` line, so the harness starts exactly as it would in TermQ

`{{PROMPT}}`, `{{LLM_PROMPT}}`, `{{NEXT_ACTION}}` and `{{LLM_NEXT_ACTION}}` are
substituted only when TermQ's global `enableTerminalAutorun` **and** the card's
own `allowAutorun` both allow it, matching the app. Otherwise they are cleared,
so a prompt you disabled cannot slip in through VS Code.

**Secret environment variables cannot be forwarded.** TermQ encrypts them with a
Keychain-held key and stores them outside UserDefaults, so only TermQ itself can
read them. The terminal starts without them and says which ones are missing — it
matters, because a harness needing `ANTHROPIC_API_KEY` will fail with no other
clue. Put such values in your shell profile if you need them here.

It also sets the variables the app gives a card's terminal: `TERMQ_TERMINAL_ID`,
`TERMQ_BACKEND` (always `direct` here), `TERMQ_WORKSPACE_ID` and
`TERMQ_TERMINAL_TAG_*`.

**Resume.** A card set to resume gets `--resume` and loses its first prompt, as
in the app, when `ynh vendors` says the vendor supports it.

**Other ways in.** **Launch…** offers what TermQ's Launch Harness sheet does:
harness, vendor, focus, profile, prompt, resume and staying interactive,
starting from the card's own settings. Nothing is saved to the card, and a run
with a different harness, vendor, focus or profile leaves the card's resumable
session alone. **New Terminal Here** opens a shell in the card's folder.

**On the board.** Cards for folders this window has open are coloured, and the
TermQ icon counts the cards waiting on you. **Show Changes** opens a card's
uncommitted changes as diffs. **Open Harness Files** adds a local harness's
folder to the window; installed copies are left alone.

Expand a harness card to see its focuses and profiles; clicking one launches
with it. **Open Board** (the icon above the list) shows the columns side by side
in an editor tab: click a card to open it, drag it to move it.

**From TermQ.** **Open in VS Code** on a card in the app selects it here and
offers to open it or add its folder. The extension has to be installed for the
link to reach it.

**New cards.** **+** on the board asks for a folder and a name, then creates the
card in TermQ and brings it forward, where you set up the rest.

**Already running.** Before starting a harness, the extension asks
`ynh ps --format json`. It matches a session to a card by the card's
`--session-name`, and otherwise (or when two cards share a name, as duplicated
cards do) by harness and folder. If the session is in a
terminal of this window, that terminal is shown. If TermQ holds it, you are
offered **Show in TermQ** or **Start Another Anyway**. Anywhere else, the warning
says where it is, if it can tell, and offers only **Start Another Anyway**. A
TermQ tmux session runs under the tmux server, so it is treated as elsewhere. **Show in TermQ** from
the menu warns first in the same cases, because selecting a card in TermQ starts
it when TermQ has no session for it. The tree colours a card's icon green when its
harness is running, matched by harness and folder only. A
second session you ask for starts fresh: it does not resume the running one or
replay the first prompt. It cannot see agents started without `ynh`. Without ynh
0.18.0 or later it launches without asking.

`ynh ps` does not report session names yet
([ynh#1281](https://github.com/eyelock/ynh/issues/1281)), so as a stopgap the
name and the app are read from the process list. Nothing from it is stored or
logged.

With Wheelhouses on in TermQ, seat cards and their Quick Terminals are left off
the board, as in the app.

`termq.appPath` and `termq.dataDirectory` are read from user settings only, so a
repository cannot point the extension at its own program or board.

### The Explorer follows the folder

Adding a worktree brings the Explorer forward and selects it — `revealInExplorer`
on its own selects the folder but leaves whatever view is in front where it is,
so the folder you just added stays out of sight.

Two things make this less trivial than it sounds. `updateWorkspaceFolders`
returns before the folder is really there, and a workspace-trust prompt can
delay it further, so the reveal waits for the folder-added event rather than
firing immediately. And adding the first folder — or promoting a single-folder
window to multi-root — restarts the extension host, which kills anything queued
in memory. The intent is therefore recorded in `globalState` first, and the next
activation finishes the job.

### Adding folders, not replacing them

The folder action calls `updateWorkspaceFolders`, appending the worktree to the
current window and promoting it to a multi-root workspace on the first add.
`vscode.openFolder` would have replaced the window or spawned a new one, which
defeats collecting several worktrees side by side. A folder already present is
revealed rather than added twice.

## Beyond the sidebar

| Where | What |
|---|---|
| Terminal `+` dropdown | A **TermQ Card…** profile — pick a card, get its terminal |
| `cmd+k cmd+t` | **Go to Card**, most-recently-used first |
| Status bar | Count of cards with a queued `llmNextAction`; click for the list |
| Command palette | Worktree and stack commands under **TermQ:** |
| Copilot Chat | TermQ's MCP server, registered automatically |

Profile ids in `contributes.terminalProfiles` are static, so there cannot be one
profile per card; the single profile asks which card to use and stays correct as
the board changes.

## Moving cards

Drag cards between columns, or use **Move to Column…** on the right-click menu
when dragging is awkward. Both move the whole selection — the tree allows
multi-select.

Moves go through TermQ's MCP `move` tool rather than editing `board.json`, so
the app stays the only writer: with TermQ running the move is driven through the
GUI, and with it closed the board is written headless.

The extension runs whichever MCP server is bundled in the installed TermQ, so
its behaviour depends on the app version. Since TermQ 0.13 the server resolves
the column name before dispatching and confirms every GUI-routed move against
`board.json`, so an unknown column fails with an error naming the valid ones,
and a move the app dropped is reported as a failure rather than a success.
Older builds report **success even when nothing moved** — the URL scheme is
fire-and-forget, an unrecognised column is silently ignored, and the card's
unchanged state comes back with no error. The returned column is truthful on
every version, so the extension still compares it against the one requested
and warns on a mismatch. With a current app that check should never fire; with
an older one it is the only signal you get.

## Worktrees and stacks

Create and remove worktrees, and drive stacked PRs — status, create stacked
branch, submit, restack — from the palette.

These go through TermQ's MCP server rather than `termqcli`, which has no
subcommands for them (`New, Open, Create, Launch, List, Find, Set, Move,
Pending, Context, Delete`). The transport is newline-delimited JSON-RPC over
stdio; `initialize` is sent once per process, since the server rejects a second
one with "Server is already initialized".

Two operations always confirm first: removing a worktree, because uncommitted
work in it would be lost, and submitting a stack, because it pushes branches and
opens or updates pull requests. A paused restack is reported as the normal
outcome it is, naming the conflicted files, not as a failure.

## MCP for Copilot

The extension publishes TermQ's bundled MCP server through
`registerMcpServerDefinitionProvider`, so Copilot Chat can read and drive the
board with no hand-written `mcp.json`. Registration is guarded at runtime, so an
older editor simply does without it.

The server works whether or not TermQ is running — with the app up it drives the
GUI over `termq://` URLs, and with it closed `HeadlessWriter` writes `board.json`
directly.

## Settings

| Setting | Default | Purpose |
|---|---|---|
| `termq.profile` | `production` | `production` reads `~/Library/Application Support/TermQ`, `debug` reads `.../TermQ-Debug` |
| `termq.dataDirectory` | *(empty)* | Absolute path override; wins over `termq.profile` |
| `termq.clickAction` | `openTerminal` | What a single click does: `openTerminal`, `focus`, `openWorktree`, `none` |
| `termq.showStatusBar` | `true` | Status bar count of cards with a queued next action |
| `termq.appPath` | *(empty)* | Path to TermQ.app when it cannot be found automatically |

Profile matters more than it looks. A debug build of TermQ writes to an entirely
separate directory, and pointing at the wrong one shows a stale board with no
error — the two directories on this machine currently hold different boards.

## Development

```bash
make install     # package to dist/termq-vscode.vsix and install into VS Code
make uninstall
make test        # `make help` lists the rest
```

**Raise `version` in `package.json` with any change that ships.** TermQ offers an
update only for a newer version, and CI fails a change that forgets.

From the repository root, use `make -C vscode-extension <target>`. To keep a test
install out of your everyday setup, add `CODE="code --profile testing"`.

```sh
npm install
npm run compile     # or: npm run watch
npm test            # compiles, then runs test/*.test.js
```

Then press F5 in VS Code to launch an Extension Development Host.

### The profile also picks the URL scheme

The two builds register different schemes — `termq` for production, `termqd` for
debug (`Config/Info-Debug.plist`). Focus sends the URL matching your profile
setting, so a mismatch means the URL reaches the other app, or no app at all.

## Two things that will bite you

**1. `deletedAt` is not a Unix timestamp.**

`BoardLoader` sets no `dateDecodingStrategy`, so Swift falls back to
`.deferredToDate` — seconds since the *Apple reference date*, 2001-01-01 UTC.
A real value of `808831388.685807` parses as 1995 if treated as Unix epoch and
2026 when you add `978307200`. Cards are soft-deleted rather than removed, and
roughly half the cards in a live board are in that state, so anything that
skips the `deletedAt` filter renders a board twice its true size.

**2. Watch the directory, never the file.**

Every TermQ write is `Data.write(options: .atomic)` — write-temp-then-rename,
which replaces the inode. A watcher bound to `board.json` receives **zero**
events after the first replace on macOS. Watching the containing directory and
filtering on filename is the only reliable approach. It also fires about twice
per write, hence the debounce.

The upside of those atomic writes: a reader always sees a complete file, so no
locking or retry is needed on this side. A parse failure means real corruption.

## Not included

Harness authoring and publishing, and the Remote PRs feed — the services behind
those live in the app with no external surface. See
`.claude/plans/feat-vscode-plugin.md` for the sequence that follows and the
Swift-side extraction each step needs.
