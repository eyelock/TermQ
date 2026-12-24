---
name: termq-dev
description: Development context for working on TermQ's own source code. Load at session start in the TermQ repository, and when fixing a bug or adding a feature there: finding which module code belongs in, building and testing (make build, make test, XCTest or Xcode toolchain errors), getting a change covered by tests, migrations, the settings architecture, worktrees for TermQ development, and debugging with TermQLogger, log streaming or TERMQ_DEBUG. Not for using the TermQ app.
---

# TermQ Development

TermQ is a macOS terminal emulator built in Swift 6. It wraps tmux sessions in a native SwiftUI interface and exposes them via an MCP server for AI-driven terminal control.

Development needs Xcode and Swift 6. TermQ targets macOS 14 or later.

## Module Structure

```
Sources/
├── TermQ/          — SwiftUI app: ViewModels, UI, @Observable types
├── TermQCore/      — Observable types for the app (TerminalCard, Board)
├── TermQShared/    — Sendable structs shared across all targets (MCPCard, MCPBoard, BoardLoader)
├── MCPServerLib/   — MCP server implementation (depends on TermQShared)
└── termq-cli/      — CLI tool (depends on TermQShared)
```

**Key boundary:** `TermQCore` types are `@Observable` for SwiftUI binding — not `Sendable`. `TermQShared` types are `Sendable` structs safe for cross-actor and cross-target use. Never mix these.

## Essential Rules

Always use `make` targets — never call Swift tools directly. See [toolchain.md](references/toolchain.md).

Use git worktrees for feature work. See [worktrees.md](references/worktrees.md).

Follow the three-tier settings architecture. See [settings.md](references/settings.md).

For TermQLogger usage, log streaming, and `TERMQ_DEBUG` mode, see [debugging.md](references/debugging.md).

For test structure, what is/isn't testable, and the rule that tests are not optional, see [testing.md](references/testing.md).

For migration code (one-shot upgrades that consume legacy state), see [migrations.md](references/migrations.md). Migrations belong in their own module — not embedded in main code paths.

## Session Start

See [session-start.md](references/session-start.md) for the session initialization checklist.
