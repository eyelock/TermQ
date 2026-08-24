# TermQ for VS Code

A read-only view of your TermQ board inside VS Code.

It renders your board and turns each card into a jump-off point for the worktree
it represents. It does not mutate the board — every action is read-only or opens
something elsewhere.

## How it works

TermQ's state is already out-of-process. The macOS app persists everything to
`board.json` in Application Support and watches that file for external changes;
the MCP server and `termq-cli` are separate processes that read and write the
same file. This extension is simply another reader.

That is why the board view needed **no changes to the Swift code at all**.

The one exception is Focus. `URLHandler` hard-coded the `termq` scheme, so the
debug build — which registers `termqd` — dropped every incoming URL. That was
already breaking `termq-cli` and the MCP server against a debug build, not just
this extension, and is fixed in `Sources/TermQ/URLHandler.swift`.

## What you can do with a card

| Action | Notes |
|---|---|
| Open Worktree in New Window | Opens the card's `workingDirectory` as a folder |
| Open Worktree in This Window | Same, replacing the current folder |
| New Terminal in Worktree | VS Code terminal, cwd set to the worktree |
| Focus Card in TermQ | Fires `<scheme>://focus?id=…` so the app selects that card |
| Reveal in Finder / Copy Path | The usual |

The first two and the terminal are on hover buttons; everything is on the
right-click menu and in the command palette under **TermQ:**. A single click
runs whichever action `termq.clickAction` names — Focus by default.

### "New Terminal" is not TermQ's terminal

It is a *fresh shell* in the same directory, not the card's session. TermQ's
default `direct` backend owns its PTY inside the app process, so there is
nothing for an outside process to attach to — and on a typical board every card
is `direct`. Only cards deliberately switched to the `tmuxAttach` or
`tmuxControl` backend produce a tmux session that something else could join.

## Settings

| Setting | Default | Purpose |
|---|---|---|
| `termq.profile` | `production` | `production` reads `~/Library/Application Support/TermQ`, `debug` reads `.../TermQ-Debug` |
| `termq.dataDirectory` | *(empty)* | Absolute path override; wins over `termq.profile` |
| `termq.clickAction` | `focus` | What a single click does: `focus`, `openWorktree`, `newTerminal`, `none` |

Profile matters more than it looks. A debug build of TermQ writes to an entirely
separate directory, and pointing at the wrong one shows a stale board with no
error — the two directories on this machine currently hold different boards.

## Development

```sh
npm install
npm run compile     # or: npm run watch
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

Mutations of any kind, worktree create/remove, stacks, harnesses, PRs. See
`.claude/plans/feat-vscode-plugin.md` for the sequence that follows and the
Swift-side extraction each step needs.
