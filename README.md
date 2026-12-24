# TermQ

A terminal command centre for macOS. Organise your sessions on a Kanban board, integrate with AI assistants, and manage external tooling — all from one place.

![TermQ Board View](./Docs/Help/Images/board-view.png)

> Personal project, developed in spare time. Contributions and feedback welcome!

## The Board

Terminal sessions live as cards on a Kanban board with customisable columns. Each card carries real context — name, description, tags, working directory, and init command — so you always know what's running, what's waiting, and what's done.

- Drag cards between stages as work progresses
- Pin terminals for instant tab access
- Persistent sessions via tmux — reconnects automatically on launch
- Per-terminal and global environment variables, with secrets stored in the macOS Keychain
- 8 colour themes — Dracula, Nord, Solarized, One Dark, Monokai, Gruvbox, and more

## Git & Worktrees

The Repositories sidebar surfaces your git repos and worktrees alongside their active terminals. Create and switch worktrees without leaving the app, and open a terminal directly into any branch.

![Repositories & Worktrees](./Docs/Help/Images/worktree-sidebar-overview.png)

It also manages stacked branches with [git-spice](https://abhinav.github.io/git-spice/) or GitHub's `gh stack`.

## Pull Requests

The same sidebar follows your pull requests without leaving the terminal:

- **Remote** — the open pull requests of each repository, with draft, review and checked-out status
- **Attention** — every review requested from you across GitHub, in one list
- **Checkout** — turn any pull request into a worktree
- **Launch a harness** — start an assistant on a pull request, checked out or not, with a ready-made focus or your own prompt

See the [Remote PRs guide](./Docs/Help/tutorials/remote-prs.md).

## AI Integration

TermQ exposes two integration points for AI assistants:

- **MCP server** (`termqmcp`) — gives Claude Code and other LLM tools direct read/write access to the board, including persistent context and queued actions between sessions
- **CLI** (`termqcli`) — create, find, move, and update terminals from anywhere in the shell
- **Autorun** — queue a command on a card; it runs automatically the next time that terminal opens

![Focused terminal with Claude Code](./Docs/Help/Images/termq-terminal-focussed.png)

## Harnesses

A harness packages an AI assistant's setup. Browse marketplaces and registries, install one, and launch it against any worktree or pull request.

Each harness can provide:

- **Artifacts** — skills, agents, rules and commands
- **Hooks** — shell commands wired to lifecycle events
- **MCP Servers** — additional tools for the assistant
- **Profiles and focuses** — named configurations and ready-made prompts

![Harness detail](./Docs/Help/Images/harness-detail-overview.png)

[YNH](https://github.com/eyelock/ynh) is the reference harness runtime — a tool for building and distributing harnesses that TermQ can discover, install, and manage.

## Wheelhouses (Beta)

Run a team of AI agents as named seats: a few side by side, the ones that need you brought to the front, and an inbox for what they ask of you. The [`wheelhouse` plugin](https://github.com/eyelock/assistants/tree/develop/plugins/wheelhouse) builds one for you out of [YNH](https://github.com/eyelock/ynh) harnesses. See the [Wheelhouses guide](./Docs/Help/tutorials/wheelhouses.md).

![A Wheelhouse with three seats side by side](./Docs/Help/Images/wheelhouse-stage.png)

## Installation

### From Release (Recommended)

1. Download the latest `TermQ-{version}.dmg` from [Releases](../../releases)
2. Open it and move `TermQ.app` to your Applications folder

### From Source

```bash
git clone https://github.com/eyelock/termq.git
cd termq
make release-app
open TermQ.app
```

Building needs Xcode 26 or later. See [CONTRIBUTING.md](./CONTRIBUTING.md) for detailed build instructions.

## Requirements

- macOS 14.0 (Sonoma) or later

## Documentation

📖 **[View Online Documentation](https://eyelock.github.io/TermQ/)**

- [Keyboard Shortcuts](./Docs/Help/reference/keyboard-shortcuts.md)
- [CLI Reference](./Docs/Help/reference/cli.md)
- [MCP Reference](./Docs/Help/reference/mcp.md)

## Use it with your AI assistant

The `termq-guide` plugin is one skill that helps an assistant use TermQ for you.

```bash
# Claude Code
claude plugin marketplace add eyelock/TermQ
claude plugin install termq-guide@termq

# GitHub Copilot CLI
copilot plugin marketplace add eyelock/TermQ
copilot plugin install termq-guide@termq

# Codex
codex plugin marketplace add eyelock/TermQ
codex plugin add termq-guide@termq
```

Or add the skill to a [YNH](https://github.com/eyelock/ynh) harness:

```bash
ynh include add <harness> github.com/eyelock/TermQ --path .agents --pick skills/termq-guide
```

## Contributing

See [CONTRIBUTING.md](./CONTRIBUTING.md) for development setup, project structure, building, testing, and the release process.

## Credits

- Terminal emulation powered by [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) by Miguel de Icaza
- Session persistence powered by [tmux](https://github.com/tmux/tmux)
- Harness runtime by [YNH](https://github.com/eyelock/ynh)
- Built with assistance from [Claude Code](https://claude.com/claude-code)

## License

MIT License — See [LICENSE](LICENSE) for details.
