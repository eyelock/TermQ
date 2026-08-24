# TermQ for VS Code

A read-only view of your TermQ board inside VS Code.

This is a **spike**. It renders the board and nothing else — no mutations, no
terminals, no worktrees, stacks or PRs. Its job is to prove the data path and
the packaging story before more is built on top.

## How it works

TermQ's state is already out-of-process. The macOS app persists everything to
`board.json` in Application Support and watches that file for external changes;
the MCP server and `termq-cli` are separate processes that read and write the
same file. This extension is simply another reader.

That is why the spike needs **no changes to the Swift code at all**.

## Settings

| Setting | Default | Purpose |
|---|---|---|
| `termq.profile` | `production` | `production` reads `~/Library/Application Support/TermQ`, `debug` reads `.../TermQ-Debug` |
| `termq.dataDirectory` | *(empty)* | Absolute path override; wins over `termq.profile` |

Profile matters more than it looks. A debug build of TermQ writes to an entirely
separate directory, and pointing at the wrong one shows a stale board with no
error — the two directories on this machine currently hold different boards.

## Development

```sh
npm install
npm run compile     # or: npm run watch
```

Then press F5 in VS Code to launch an Extension Development Host.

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

Terminals, mutations, worktrees, stacks, harnesses, PRs. See
`.claude/plans/feat-vscode-plugin.md` for the sequence that follows and the
Swift-side extraction each step needs.
