# Configuration & Data

## Data file

TermQ stores all board state in a single JSON file:

```
~/Library/Application Support/TermQ/board.json
```

This file contains all columns, cards, tags, LLM context fields, and configuration. You can back it up manually, sync it via cloud storage (when the app is closed), or inspect it directly with any JSON editor.

> **Note:** Secrets (environment variables marked as secrets) are stored in your macOS Keychain, not in `board.json`. Backing up the file does not back up secrets.

## Settings

Open Settings with **⌘,** or via the TermQ menu. Sections are listed down the left; click one to see its settings on the right.

### General

| Setting | Description |
|---|---|
| **Updates** | Check for updates automatically, and opt in to beta releases |
| **Language** | The app's language |
| **Uninstall** | Remove TermQ and its tools |

### Terminal

| Setting | Description |
|---|---|
| **Theme** | Choose from 8 colour schemes |
| **Copy on Select** | Automatically copy selected text to clipboard |
| **Default Working Directory** | Working directory for new terminals (defaults to home) |
| **Default Backend** | Direct or tmux for new terminals |
| **Scrollback** | Lines of history kept per terminal |
| **Bin** | Days before binned terminals are auto-deleted (1–90, default 14), and **Empty Bin Now** |

### Environment

Global environment variables injected into every terminal session. Manage variables and secrets here. See [Terminal Context](../tutorials/terminal-context.md) for details.

### Git & Stacks

| Setting | Description |
|---|---|
| **Protected Branches** | Comma-separated list of branch names that are never offered for deletion when pruning merged branches. Defaults to `main, master, develop`. Can be overridden per-repository in **Edit Repository**. |
| **Initialize Git Submodules** | Fetch submodule content when creating a worktree or adding a repository |
| **PRs per repository** | Most pull requests shown per repository in [Remote PRs](../tutorials/remote-prs.md) |
| **GitHub CLI and stacked PRs** | The `gh` CLI's version and sign-in, whether each stacking tool is installed, and the backend used for [stacked branches](../tutorials/stacked-branches.md) |

### Integrations

| Setting | Description |
|---|---|
| **MCP Server** | Install / uninstall `termqmcp` |
| **CLI Tool** | Install / uninstall `termqcli` |
| **tmux** | Use tmux for session persistence, and silently reattach sessions on launch |

### Harnesses

The [YNH](https://github.com/eyelock/ynh) toolchain: whether it was found and its version, **Show Harnesses sidebar tab**, the paths it uses, and **YNH Marketplaces** — the registries ynh installs harnesses from.

### Factories

The [ynf](https://github.com/eyelock/ynf) factory tool: whether it was found, its version and its path.

**Show Factories sidebar tab** adds a tab listing the factories in your repositories. TermQ looks for one at the top of each repository you've added and in each folder under `factories/`, reading the files in your checkout as they are. It looks in the repository's other worktrees too, and shows the branch beside a factory that only a worktree has. Those from worktrees outside the repository's worktree folder (`.worktrees` unless you chose another), such as an agent's scratch copies, are listed last and dimmed.

Each factory shows what its harness is for, the vendors it runs, where its tickets come from and the repositories it works on. Its lanes are listed below it, each with its search and whether it is on; click the lane count to hide them. A warning triangle means something is worth a look: a file TermQ can't read, a lane that passes a key without naming a vendor, or two lanes that are on with the same search.

Click a factory or a lane for its details: what each lane picks up, what does the work, its limits and what happens next. With a ynf that can edit (`lanes-edit`), each lane has a switch to turn it on or off. ynf changes only that line of `lanes.yaml`, in the checkout or worktree the factory was found in; committing it is up to you.

A lane also lists the tickets your ynf has taken on for it, with each one's state, what went wrong, and links to the ticket and pull request. **Show log** gives everything ynf did, and **Retry** puts a ticket that needs you back to ready. **Edit** on a lane opens its settings, named as `lanes.yaml` names them; ynf saves only the lines you change and refuses a change that would make the file wrong. A setting left empty is inherited, with what applies shown in grey. A lane can be removed there too. Adding a lane and changing `factory.yaml` or the file's `defaults` are done in the file. A factory is listed once. When branches have different versions of it, **Branch** on its page picks which one you see and edit; it starts on the branch your ynf is set to run, else your own checkout. **Run** opens a terminal and makes one pass over the lane: ynf takes each ticket the lane's search finds and stops. It doesn't keep watching, so a pull request's checks are read on the next pass. It is there for a factory that names its repositories; **Copy run command** gives you the same command for your own shell. The run needs the variables the lane lists, such as your model key: save them as secrets in Settings → Environment, which TermQ gives to every terminal it opens. A run follows what your ynf is configured to read, which may be another branch than the files shown. TermQ itself never holds a run: ynf does the work.

With a ynf that can show these files (`lanes-show-file` and `factory-show-file` in `ynf version`), TermQ asks ynf what they say and reports what ynf finds wrong. Otherwise TermQ reads the files itself. A lane that may only override one in a configuration repository is marked as such, as TermQ doesn't read that repository. A lane that names no vendor, in itself or in the file's `defaults`, runs `claude`, whatever its harness says.

### Wheelhouses

| Setting | Description |
|---|---|
| **Show Wheelhouses sidebar tab** | Turn on the [Wheelhouses](../tutorials/wheelhouses.md) tab |
| **Inbox name for any human** / **Your own inbox name** | The names whose beads make up your Wheelhouse inbox, along with the name each Wheelhouse uses for you in its `inbox` beads |
| **Quick Terminal placement** | **Split** (the default) opens a seat's Quick Terminals in a panel beneath it; **Staged** gives each its own place on the stage |

### Marketplaces

Plugin marketplaces: [browse, add, refresh and remove them](../tutorials/marketplace-browser.md), whether to refresh them automatically, and the default folder for authored harnesses.

### Data & Security

| Setting | Description |
|---|---|
| **Enable Queued Actions** | Global permission for token injection in init commands |
| **Allow OSC 52 Clipboard Access** | Allow terminal programs to write to the clipboard via escape sequences |
| **Require Confirmation for CLI/MCP LLM Prompt Modifications** | Show a confirmation dialog when external tools attempt to modify `llmPrompt` or `llmNextAction` |

## Memory report

If TermQ is using a lot of memory, choose **Help → Memory Report…** and save or copy the report into an issue. It lists TermQ's current and peak memory, the terminal sessions it is holding, and summaries from macOS's `footprint`, `heap` and `leaks` tools. TermQ may pause for a few seconds while it collects them.

The report holds only sizes, counts and object type names: no terminal output, card titles, paths or commands, and your home folder and user name are redacted. If TermQ is too unresponsive to use its menu, run `scripts/memory-report.sh` from a checkout of the repository.

---

## Concurrent access

When the app, CLI (`termqcli`), and MCP server (`termqmcp`) are all running simultaneously, they share `board.json`. TermQ uses NSFileCoordinator for safe concurrent reads and writes, preventing data corruption from race conditions.
