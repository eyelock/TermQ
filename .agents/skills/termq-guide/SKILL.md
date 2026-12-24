---
name: termq-guide
description: Helps people use TermQ, the macOS terminal board app. Covers the termqcli command line, the termqmcp MCP server, terminal cards and columns, llmPrompt and llmNextAction, queued actions, repositories, worktrees, pull requests, harnesses, marketplaces and Wheelhouses. Use when someone asks how to do something in TermQ, set up TermQ with Claude Code, Codex or Copilot, or why a termqcli or MCP call did not work in TermQ. Not for work on TermQ's source code, such as fixing, debugging, extending, testing or releasing the app.
---

# Using TermQ

TermQ is a macOS app that keeps terminal sessions as cards on a Kanban board. Each card
has a name, description, column, tags, working directory and two notes for assistants:
`llmPrompt` (kept) and `llmNextAction` (one queued task). `termqcli` and `termqmcp`
read and change the board.

This skill is for using TermQ, not for changing its source code.

## Run first

```bash
termqcli --version
termqcli --help                 # and: termqcli help <command>
termqcli context                # the cross-session workflow guide
termqcli pending                # cards that need attention
```

If `termqcli` is not on the PATH, it is inside the app at
`/Applications/TermQ.app/Contents/Resources/termqcli`, next to `termqmcp`.
Install both from TermQ's **Settings > Integrations**.

Trust `termqcli help <command>` over any written page, including this one.

## Where the documentation is

Base URL: `https://eyelock.github.io/TermQ/`. Keep the `.md` at the end of a page URL.

| Question about | Page |
|---|---|
| Getting started | `tutorials/first-board.md` |
| Command line | `reference/cli.md` (see the traps below) |
| MCP tools and resources | `reference/mcp.md`, `tutorials/mcp.md` |
| Context notes for assistants | `tutorials/ai-context.md` |
| Queued actions, init commands | `tutorials/queued-actions.md` |
| `TERMQ_*` variables | `tutorials/terminal-context.md` |
| tmux sessions that survive restarts | `tutorials/persistent-sessions.md` |
| Worktrees and repositories | `tutorials/worktree-sidebar.md` |
| Stacked branches | `tutorials/stacked-branches.md` |
| Pull requests | `tutorials/remote-prs.md` |
| Harnesses and marketplaces | `tutorials/harnesses.md`, `tutorials/marketplace-browser.md` |
| Wheelhouses (beta) | `tutorials/wheelhouses.md` |
| Settings, security | `reference/configuration.md`, `reference/security.md` |

## Common jobs

| Job | Command |
|---|---|
| Card for the current folder | `termqcli new` (`--name`, `--column`) |
| Card with details | `termqcli create --name N --description D --column C --tag k=v --path P` |
| See the board | `termqcli list` (`--column C`, `--columns`) |
| Search | `termqcli find --query "words"` |
| Read one card and focus it | `termqcli open <name, id or path>` |
| Change a card | `termqcli set <name or id> --set-description D --tag k=v` |
| Leave context | `termqcli set <card> --llm-prompt "..."` |
| Queue the next task | `termqcli set <card> --llm-next-action "..."` |
| Mark as favourite | `termqcli set <card> --favourite` or `--unfavourite` |
| Move | `termqcli move <card> "In Progress"` |
| Remove | `termqcli delete <card>` (goes to the bin) |

`delete --permanent` cannot be undone. Ask the person before you use it.

## Connect an assistant to the MCP server

```bash
claude mcp add --scope user termq -- termqmcp
codex mcp add termq -- termqmcp
copilot mcp add termq -- termqmcp
```

Some TermQ pages say to edit `~/.claude/mcp.json`. Claude Code does not read that
file. Use `claude mcp add`.

In an MCP session, start with `pending`. Use `whoami` to find the card of the terminal
you are in. `get` is deprecated: use `whoami`, or read `termq://terminal/{id}` and
then call `record_handshake`.

## Known traps

**Command line**

- `set` changes the description with `--set-description`, not `--description`.
  The tag flag is `--tag`, not `--tags`.
- `create` takes only name, description, column, tag and path. Set the notes and the
  init command afterwards with `set`.
- To list column names use `list --columns`.
- `--debug` means the data folder of the developer build (`TermQ-Debug`). It does not
  mean verbose output.
- `create` prints plain text with no card id when the app is running. Use
  `termqcli find --name N` to get the id.
- `set --init-command` needs the running app. Without it the value is ignored with a
  warning.
- `termqcli context` writes commands as `termq ...`. The program is `termqcli`.

**"TermQ accepted the request but the board never changed"**

By default TermQ asks the person to confirm changes to `llmPrompt` and
`llmNextAction` from outside. The command line stops waiting after a short time and
reports this while the question may still be open. Ask the person to look at TermQ,
then read the card again before you retry.

**Queued actions do not run**

They need two switches, both off by default: the global one in **Settings > Data &
Security** and **Allow Queued Actions** on the terminal.

**Cards seem to be missing**

Inside a TermQ terminal, `TERMQ_WORKSPACE_ID` can be set. Reads then show only that
workspace's cards, in both the command line and MCP.

**MCP**

- `open` over MCP only returns data. `termqcli open` also focuses the terminal.
- `harness_launch` needs the full harness id from `termq://harnesses`, not the short
  name. It starts an agent, so ask the person first.
- `termqmcp --http` is listed in its help but is not implemented. Use the default
  stdio mode.
