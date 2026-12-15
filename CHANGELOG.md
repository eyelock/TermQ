# Changelog

All notable changes to TermQ will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added — Pull requests

- **Attention rows have a real menu.** Right-click a PR in one of your repositories for the same menu as the Remote feed. For a PR anywhere else, **Run with Focus…** opens your harness on the PR's code, told which PR it is, using a review checkout from a hidden clone; **Checkout this PR…** clones the repository where you choose, adds it to TermQ and checks the PR out.
- **Open In, Copy Pathname and terminals for any PR on disk.** A checked-out PR or a review checkout gets the same items as a Local worktree.
- **Quick Launch Focus** also works on a PR that isn't checked out.
- **Remove Review Checkout**, and **Checkout this PR** (formerly Checkout as Worktree) carries a review checkout's changes into the new worktree.

### Fixed — Pull requests

- **Review checkouts are pruned reliably.** Prune used to fail silently on any review checkout a session had touched, left a local branch behind in your clone, and could remove one a terminal was using. Review checkouts are now detached (no branch), pruned with force, never removed while a terminal uses them, and cleared automatically once their PR closes if they have no changes. The Prune sheet says why each is kept or removed.

### Added — Wheelhouses

- **Quick Terminals.** A seat's menu gains **New Quick Terminal**: a plain shell in the seat's current folder that doesn't start the seat. They show as numbered badges beside the seat in the sidebar, stay out of the tab bar and the general tabs, and can sit on the stage beside the seat.
- **Your inbox.** Beads that are ready and assigned to the name a Wheelhouse uses for "a human" (`stakker` by default, configurable) or to your own name show as an **Inbox** chip on the Needs you rail. The inbox pane, pinned at the right of the stage, filters by kind, groups and folds by Wheelhouse, and lets you send a bead to a seat, comment on it or close it.
- **A working dot.** A seat with no terminal here but a fresh heartbeat on a bead, such as a worker woken by the dispatcher, shows a green dot.
- **Resizable stage columns.** Drag the divider between panes; double-click it to reset.
- **Add Wheelhouse takes a pasted path,** with the folder panel still a click away.

### Changed — Wheelhouses

- **Columns only for pinned seats.** With nothing pinned the stage shows one seat full width; bringing up another replaces it. Pinned seats keep their columns with one more for the seat you bring up.
- With seats from more than one Wheelhouse open, the tab bar and panes say which Wheelhouse each seat is from.

### Fixed — Wheelhouses

- Coming back to the Repositories tab from the Wheelhouses tab returns to the terminal you were in instead of the board.

### Added — Diagnostics

- **Help → Memory Report…** collects what we need to look into a "TermQ is using a lot of memory" report, ready to save or copy into an issue. It covers TermQ's current and peak memory, every terminal session it is holding (and whether that session's tab is open, closed, or its process has exited), and summaries from macOS's `footprint`, `heap` and `leaks` tools run against TermQ itself. TermQ may pause for a few seconds while those tools inspect it. The report contains only sizes, counts and object type names — no terminal output, card titles, paths or commands, with your home folder and user name redacted. For when TermQ is too unresponsive to use its own menu, `scripts/memory-report.sh` collects the same diagnostics from outside.

### Added — Harnesses

- **Harness cards can resume their previous LLM session on relaunch.** Edit Terminal → Prompts gains a **Resume Previous LLM Session** toggle: with it on, reopening the card continues the conversation the vendor CLI last recorded for that working directory instead of starting cold. Cards created by the harness launcher have it on by default; existing cards keep their current cold-launch behaviour until you turn it on. The session id comes from the vendor's own on-disk session store — TermQ never scrapes the terminal for it.
- The toggle stays greyed out unless the card's vendor reports that it can resume, so an older YNH that predates the feature leaves it unavailable rather than sending a flag that would strand the pane on the vendor's interactive session picker.

### Fixed — Harnesses

- **Include and pick links on the Harness Detail page open the right page.** Newer YNH versions report include sources with their scheme (`https://github.com/…`), and TermQ added a second one, opening `https://https//github.com/…`. Links now work whether the source has a scheme or not, including SSH (`git@host:org/repo`, `ssh://…`) and `.git` endings.

### Added — Stacked Branches & PRs

- **Merge Stack** *(GitHub backend)* — merges every PR in a stack as one all-or-nothing operation. The confirmation fetches each PR's review decision and CI state **when the sheet opens** rather than reusing the cached PR feed, because stale readiness is precisely what you don't want when deciding to merge. Review and check state are reported but don't block — branch protection varies per repository and TermQ can't read it, so GitHub makes the final call. A draft or closed PR partway up the stack **does** block, and the sheet says so before you confirm, offering **Open Stack on GitHub** for the partial merge. That one deliberately isn't a TermQ button: `gh stack merge <number>` resolves a bare number as a stack number first and only then as a PR number, so a PR number colliding with a stack number would merge a different stack entirely. `--admin` is never passed.
- **Link PRs into a Stack** *(GitHub backend)* — adopts existing branches into a stack on GitHub. Given its own menu item rather than folded into Track Branch, because unlike that local-only operation it **creates a pull request for any branch that lacks one**; the sheet marks each branch and counts the PRs it will open.
- **Check Out Whole Stack** *(GitHub backend)* — in the Remote PRs feed, a PR belonging to a GitHub stack can bring down the entire stack rather than one branch. Checking out a single PR of a stack leaves you with a branch whose parent isn't present, so the diff reads against the wrong base and the stack UI stays inert.
- **GitHub's native stacked pull requests are now a second stacking backend, alongside git-spice.** Install GitHub's `gh stack` extension (`gh extension install github/gh-stack`) and TermQ detects it, reads its stacks into the same sidebar, and drives the same operations — restack, submit, sync, conflict continue/abort, and enabling stacking on a repo. Both tools can be installed at once: **which one drives a repository is decided by the initialization evidence on disk**, never by a global setting, so a repo already stacked with one tool is never taken over by the other. Settings → Tools gains a **Stacked Pull Requests** section with a card per backend and a **Preferred backend** picker that only breaks ties for repos neither tool has claimed yet.
- **Untrack Stack** — drops a stack from local tracking and **leaves every branch in place**. Deliberately distinct from Destroy Stack, which deletes them: the two are never offered under the same label, and no backend can inherit the other's blast radius by implication.
- **Sync now confirms before it force-pushes.** `gh stack sync` force-pushes every branch in the stack and rewrites the stack on GitHub, where `gs repo sync` is local-only. On a GitHub-backed repo, Sync now names the exact branches it will push and asks first.

### Fixed — Build

- **`make check` now fails on formatting violations instead of only reporting them.** `swift-format lint` emits findings as warnings and exits 0, so the formatting step ran, printed violations, and still reported the tree clean — a violation survived two "clean" gate runs before it was spotted. The gate now runs it with `--strict`.

### Fixed — MCP & CLI

- **`move`, `set` and `delete` no longer report success when TermQ silently dropped the command.** While the app is running these are routed through the `termq://` URL scheme, which is fire-and-forget: `NSWorkspace.open` reports only that the URL was dispatched, and the app ignores anything it cannot apply. Moving a card to a column that doesn't exist was accepted, ignored, and reported as done — while the identical request run headless failed with `Column not found`, so the two paths disagreed about whether the same input was even an error. The MCP server already had the right check in place but discarded its result, leaving a timeout indistinguishable from a real move; the CLI never checked at all, and echoed back the column you asked for rather than the one the card was in. Column names are now resolved **before** the URL is sent, so an unknown column fails identically on both paths and names the columns that would have worked, and every GUI-routed mutation is confirmed against the board before it is reported as done. This was not only about bad column names: the board write behind these commands is synchronous, so a change still missing after the full retry budget genuinely did not happen.
- **`set` is confirmed field by field, not by the card merely still existing.** The old check could not tell an applied update from a dropped one, which also meant an update declined at TermQ's *confirm external LLM changes* prompt was reported as applied — the agent that asked for it had no way to learn it had been refused. `initCommand` is the one field that never reaches `board.json`, so a request carrying only that is still confirmed by presence alone.
- **A `set` naming an unknown column is rejected instead of half-applied.** It previously wrote every other field and quietly skipped the move, leaving the card partly updated and the caller told everything had worked.
- **A dropped URL command is now logged.** The URL scheme is one-way and cannot report failure back to the sender, so a silent `return` left nothing to diagnose from either end. Column names are user-authored board content and stay out of Unified Logging; the name is recorded only under `TERMQ_DEBUG`.

### Changed — Stacked Branches & PRs

- **Stack menu items follow what the active backend can actually do.** **Restack from Here**, **Submit This Branch…**, and **Destroy Stack** are git-spice-only; **Untrack Stack** is `gh stack`-only. `gh stack rebase` always pivots on the checked-out branch and `gh stack submit` always covers the whole stack, so scoped actions are hidden rather than silently operating on a wider range than the label promises.
- **The Settings → Tools "git-spice" card is now a "Stacked Pull Requests" section.** Shared rows (version, path, Check Again, New Stack mode, hide-stacked-worktrees) moved to the section; only the tool-specific naming and install text stays per card.

### Fixed — Stacked Branches & PRs

- **A branch shows its pull request straight after Link, without a manual refresh.** `gh stack link` states outright that it "does not rely on gh-stack local tracking state" — it registers the stack on GitHub and writes nothing locally, so the tracking file still said "no PR" for a branch that had just had one opened for it. Every gh-stack command that would reconcile this carries a side effect TermQ must not apply unasked: `sync` force-pushes every branch, `checkout` moves HEAD, and `init` refuses outright once a branch is tracked. TermQ already holds the repository's open pull requests, keyed by head branch, so a branch the provider reports no change request for now shows the one we already know about. It only ever fills in a missing value — a change request the provider reported always wins, since it carries the URL and the real status (merged, closed) that a list of open pull requests cannot.

- **The repo refresh button no longer force-pushes.** Refreshing a stacked repo runs the provider's sync rather than a plain fetch, because a fetch alone leaves the stack stale after a downstack merge. That is free for git-spice, whose `repo sync` is local-only — but `gh stack sync` force-pushes every branch and rewrites the stack on GitHub, which is precisely why Sync is a confirmed action. Reaching it through ↻ performed that operation unasked, and it was not theoretical: refreshing after a merge silently force-pushed and deleted the merged branches, which is how it was found. Repos whose sync reaches the remote now take the plain fetch on refresh; the stale-after-merge case is reached through Sync, where the branches that will be pushed are named first.

- **A stack whose branches have all been deleted no longer sits in the sidebar.** `gh stack merge` deletes every branch in the stack, locally and on the remote, but leaves the stack in its tracking file. Read back literally that file describes a live stack, so after a successful merge the sidebar kept showing one — offering actions against branches git no longer had. Nothing needed syncing; the cleanup had already happened. Tracked branches that do not exist in the repository are now dropped, so a merged stack disappears with its branches. If the branch list can't be read at all, the tracking file is trusted as-is rather than blanking every stack in the sidebar on a failed subprocess.

- **A merged stack no longer keeps rendering as live.** gh-stack's tracking file records a branch's pull request number and nothing about its state, and the stack graph is built from that file, so merging left every pull request in the stack showing as open — the merge confirmation would say "Already merged" against all of them while the sidebar behind it still showed them live. TermQ now reads which pull requests are merged and reports them as merged. Fetched rather than remembered: noting only what this session merged is wrong after a restart, and wrong for a stack merged on github.com or by a teammate. It is one bounded `gh pr list --state merged` per repository, TTL'd and coalesced, because it is paid on every stack refresh — unlike the per-pull-request readiness fetch, which is paid once when a merge sheet opens. A failed fetch keeps what is already known rather than flipping merged pull requests back to open.

- **The merge confirmation no longer shows a green tick against a pull request that cannot merge.** A PR sitting above the blocker is ready in itself, so it was ticked like any other, while the summary underneath explained that nothing above the blocker can merge. It now gets a neutral mark: ready, blocked, and mergeable are three states, not two.

- **Counts in the stack sheets now agree grammatically.** The Link sheet read "Creates 1 new pull requests on GitHub." — and a count of one is the *common* case there, since a stack usually has a single branch without a pull request yet. TermQ had no plural infrastructure at all: every count-bearing string hardcoded the plural form, visibly enough that some had been papered over as "worktree(s)". The six strings the stack sheets format now resolve through `.stringsdict` files carrying a form per plural category, in the 29 languages whose grammar needs one — the other eleven either have a single category (Japanese, Korean, Chinese, Thai, Vietnamese, Indonesian, Malay) or take the singular after any numeral (Hungarian, Turkish), and were already correct. Each form is derived from the existing translation, so the wording is the translator's and only the number agreement changed. Selecting a language explicitly in Settings previously bypassed this entirely: that path hand-parses `Localizable.strings`, which holds one form per key, so plural keys now go through a real bundle and let Foundation apply the language's rules.

- **The preferred-backend picker no longer offers backends that are not installed.** Choosing one was harmless — repository resolution only ever considers backends that are actually usable, so it fell back silently — but a control that accepts a choice and then ignores it misrepresents what it does. Unavailable backends are now disabled and say why, including one that is installed but unauthenticated.
- **Re-checking tool availability no longer blanks the stack menus.** Probing cleared the per-repo backend resolution wholesale, and since menu items are gated on the resolved backend's capabilities, an empty cache read as "this backend can do nothing" until a later refresh repopulated it. Probing now re-validates instead, keeping any resolution that still holds.

### Fixed — Terminal

- **Text selection now works in GitHub Copilot CLI panes.** Two separate defects made selection unusable there and nowhere else. Copilot enables mouse tracking, and SwiftTerm's `mouseDown` forwards the click to the app before it clears any live selection, so the next drag extended the previous one and the highlight ballooned across the screen — TermQ now performs that reset itself (shift-click still extends). Copilot also scrolls its transcript inside a partial `DECSTBM` region, where SwiftTerm shifted rows in place without translating the selection anchors, so a highlight made during streaming output stayed pinned to the screen while the text scrolled out from under it and Cmd+C returned whatever had scrolled in. That fix is in SwiftTerm itself and covers the equivalent `ESC M`, `CSI L`, `CSI M`, `CSI S` and `CSI T` paths.

## [0.12.0] - 2026-07-21

### Added — Stacked Branches & PRs

- **Stacked Branches & PRs — manage a chain of dependent branches, each with its own PR, without leaving the sidebar.** Backed by a new provider-neutral `StackProvider` abstraction (git-spice today; other backends later without UI changes). The worktree sidebar gains collapsible WORKTREES/STACKS sections: a stacked worktree's row expands into its chain (base → tip) with per-branch PR/restack/push-status badges, and a repo-wide STACKS inventory lists every tracked stack whether or not it's anchored to a worktree. Everyday operations — Add Branch to Stack, Restack Stack, Submit Stack, and a stack-aware repo Sync — run through a per-repo mutation queue with in-progress spinners and outcome toasts, and a conflict banner offers Continue/Abort when a restack hits a merge conflict. Break-out worktrees let you check out two branches of the same stack at once, with cross-worktree restack orchestration afterward. Settings → Tools gains a git-spice detection card, and MCP gains `stack_status`, `stack_create_branch`, `stack_submit`, and `stack_restack` tools. All new strings are localized across the 39 supported languages.
- **Destroy Stack** — a destructive action on the STACKS group context menu that wraps git-spice's `gs stack delete --force`, removing every branch in a stack (upstack and downstack) in one operation. Confirms first, listing the branches and warning about any still-open PRs; uses a scratch worktree if the stack has none anchored, and cleans up afterward.

### Fixed — Stacked Branches & PRs

- **The main repo worktree no longer disappears from WORKTREES when its checked-out branch happens to be tracked in a stack.** The hide-stacked-worktrees filter treated it like any other stack member instead of exempting the repo's anchor entry, leaving no way back to the repo root from that section.
- **Stacked worktrees no longer appear in both WORKTREES and STACKS at once.** A worktree checked out on a lone tracked branch (a legitimate one-entry stack) fell through the WORKTREES filter unfiltered while also correctly showing under STACKS.
- **MCP's `stack_create_branch` now requires an explicit `target`.** It previously fell back silently to whatever branch happened to be checked out in the given worktree — safe for a human who just checked that branch out via the UI, but a stray omission from an LLM caller could silently start an unrelated new stack instead of extending the intended one.

### Added — Terminal

- **Path-aware context menu on terminal selections.** When the selected text resolves to an existing filesystem path, the right-click menu appends Launch/Quick Terminal/Create Terminal/Reveal in Finder/Open in Terminal/Copy as Pathname/Open in Editor — the same actions the worktree sidebar offers, generalized to any resolved directory.

### Added — Workspaces

- **Workspaces — group repositories and scope the board to one context at a time.** A workspace is a named filter over your registered repositories: the sidebar repo list narrows to the active workspace, and "All Repositories" shows every repo. The kanban board is scoped to match — each card carries a `workspaceId`, "All" aggregates every card, and a workspace shows only its own (unassigned cards appear only in "All", the same rule the repo list uses for zero-membership repos). Switching workspaces is a pure display re-filter: there is a single `board.json`, no file is swapped, and **no terminal session is ever torn down** — every running terminal (Direct and tmux) keeps its session across switches. A card's workspace is fixed at creation (the then-active workspace, or unassigned in "All"). Agents launched inside a workspace are pinned to it via the `TERMQ_WORKSPACE_ID` environment variable, so the MCP server and `termqcli` stamp new cards into that workspace and filter their reads to it. Columns remain global across workspaces for now; per-workspace columns and card reassignment are deferred follow-ups.

### Changed — BREAKING (MCP / CLI)

- **MCP tool names lose the `termq_` prefix.** Every TermQ MCP tool is now reachable as `mcp__termq__<name>` rather than `mcp__termq__termq_<name>`. Affected tools: `pending`, `context`, `list`, `find`, `open`, `create`, `set`, `move`, `get`, `delete`. **No alias is provided.** Anyone with `mcp__termq__termq_*` hardcoded in a CLAUDE.md, hook script, or recorded prompt must update by deleting one prefix.
- **Tag filter semantics converge on literal exact-match.** Both `find(tag:)` (MCP) and `find --tag` (CLI) now interpret `key=value` as a literal exact match (case-insensitive). Previously CLI did partial-substring match on the value while MCP did exact — they now behave identically. To regex-match, prefix with `re:`: `find(tag: "staleness=re:(stale|ageing)")` matches the value as regex; `find(tag: "re:project=org/.+")` matches the whole `key=value` string as regex. Invalid regex patterns surface an error rather than silently falling back to literal. **CLI partial-match users:** rewrite as `--tag project=re:.*` or just `--tag project` (key-only still works).

### Fixed — MCP / CLI

- **MCP resource reads now surface load errors instead of returning empty arrays.** Previously `termq://terminals`, `termq://columns`, and `termq://pending` silently returned `[]` or `{}` if the board could not be loaded — conflating "the board has zero cards" with "the install is broken" and masking the original "empty results" bug. Failures now propagate as MCP errors with descriptive messages.
- **`AppProfile` runtime injection point in `BoardLoader` / `BoardWriter`.** Methods now take a `profile: AppProfile.Variant` parameter (default `.current`) instead of `debug: Bool`. `.current` resolves to `.debug` under `TERMQ_DEBUG_BUILD` and `.production` otherwise. Test code can pass `.debug` or `.production` explicitly without recompiling.
- **Atomic read-modify-write in `BoardWriter`.** `updateCard`, `moveCard`, and `createCard` previously split their read and write across two separate `NSFileCoordinator` claims, leaving a window where two concurrent writers could both finish their reads before either wrote — the second write silently clobbering the first. They now run inside a single `writingItemAt:` claim via the new `BoardWriter.atomicUpdate(...)` helper, closing the lost-update race and the `orderIndex` collision on concurrent appends.
- **`termqmcp --verbose` logs the resolved profile and data directory at startup**, so a debug-vs-production data-directory mismatch is visible to the operator.

### Fixed — Harnesses

- **The update-available banner no longer offers a stale-looking "update" when the installed and available harness commits are actually identical.** `Harness.hasVersionUpdate` trusted YNH's cached version string blindly, which can drift from the resolved commit; it now only trusts that string when SHAs are unknown or differ, treating a differing version string with matching SHAs as stale metadata rather than a real update.

### Fixed — Sidebar

- **Per-repo refresh now actually refreshes GitHub PRs, not just local worktrees.** Only the global refresh button previously fetched the PR list, so per-repo refresh looked like a no-op.
- **Both refresh paths now run a real `git fetch`** instead of only updating a local-only ref, via a new `GitService.fetchRemote` (app-launch worktree population stays fetch-free).
- **Prune All Worktrees now also catches disk usage from closed-PR and Run-with-Focus review worktrees**, not just administrative `git worktree prune` candidates — the detection is shared with the existing per-repo prune link.

### Added — MCP polish

- **Tool annotations** on every MCP tool — `readOnlyHint`, `destructiveHint`, `idempotentHint`, `openWorldHint`. Permissioned clients (e.g. Claude Desktop) use these to auto-allow read-only tools and prompt before destructive ones. Notable: `delete` is marked destructive (even soft-delete prompts confirmation in strict clients); `set` and `move` are marked idempotent.
- **Display titles** on every tool, resource, prompt, and prompt argument — human-readable labels surfaced in client UIs alongside the programmatic names.
- **Argument completion** (`completion/complete`) — TermQ now provides autocomplete suggestions for the `terminal_summary` prompt's `terminal` argument, matching live board terminal names by case-insensitive substring. Capped at 100 results; clients see `total` and `hasMore` so they can prompt the user to refine.
- **`notifications/message` log mirror** — `termqmcp` now emits MCP log notifications (gated by client-configured minimum level via `logging/setLevel`) for board-load failures and other operationally relevant events. Lets a remote operator observe failures without needing `--verbose` stderr access.
- **`logging/setLevel` honoured properly** — previously the request was accepted and ignored; now the configured threshold actually filters subsequent log emissions.

### Added — MCP structural (Tier 1b)

- **Resource templates** (`resources/templates/list`) — `termq://terminal/{id}`, `termq://terminal-by-name/{name}`, `termq://column/{name}`. Idiomatic per-card reads via standard `resources/read` — no per-card tool needed.
- **Structured tool output** (`outputSchema` + `structuredContent`) on all read tools (`pending`, `list`, `find`, `open`, `get`). Clients can codegen types or runtime-validate against the published schema rather than re-parsing `text` content. Legacy `text` mirror is retained for one release; payload roughly doubles in the meantime (~80 KB instead of ~40 KB on a 200-card board — acceptable for stdio).
- **Resource subscriptions** (`resources/subscribe` / `resources/unsubscribe` + `notifications/resources/updated`) — long-running clients can subscribe to `termq://terminals`, `termq://pending`, or any other resource URI and be notified when board.json changes (e.g. the user moves a card in the GUI). Backed by a `DispatchSourceFileSystemObject` watcher with a 150ms debounce window so atomic writes don't fan out to multiple notifications. The `subscribe: true` capability TermQ has declared since 0.x is now actually honoured.
- **`record_handshake` tool** — explicit, side-effect-only marker that an LLM session has consumed a terminal's context. Idiomatic pair with reading `termq://terminal/{id}` (pure). `get` retains the combined read+handshake behaviour for one release as a deprecated alias per the audit's semantic-break policy.

### Added — MCP domain symmetry (Tier 2)

- **`whoami` tool** — resolves the current card from the `TERMQ_TERMINAL_ID` environment variable. Returns null (not error) when running outside a TermQ terminal context, so top-level Claude sessions don't see a spurious failure.
- **`restore` tool + `BoardWriter.restoreCard`** — restore a soft-deleted (binned) card by clearing its `deletedAt` timestamp. Permanent deletes remain irrecoverable. Closes the asymmetry where MCP could delete but not undelete.
- **Column CRUD** — `create_column`, `rename_column`, `delete_column` tools with matching `BoardWriter.createColumn` / `renameColumn` / `deleteColumn` primitives. `delete_column` refuses by default if active cards remain; pass `force: true` to soft-delete them along with the column.
- **`list` extended:** `includeDeleted: true` to include binned cards; `cursor` + `limit` for pagination. Unpaginated calls keep returning the bare array — pagination is opt-in.
- **`find` extended:** same `cursor` + `limit` parameters as `list`. Pagination cursor is base64-encoded offset, opaque to clients.

### Added — MCP new domains (Tier 3)

- **`termq://repos` resource** — list of every registered git repository (id, name, path, worktree base, protected branches, addedAt).
- **`termq://worktrees` resource** — git worktrees enumerated across every registered repository. Per-repo failures are mirrored to `notifications/message` rather than killing the whole listing — a misconfigured repo doesn't take the rest down.
- **`termq://harnesses` resource** — installed YNH harnesses via `ynh ls --format json`. Empty array when `ynh` isn't on PATH; degradation is logged at info level for diagnostics.
- **`create_worktree` and `remove_worktree` tools** — backed by the existing `GitServiceShared` primitives. Create takes a repo UUID + branch name; remove takes a repo UUID + absolute path. `force` plumbed onto the wire surface but currently informational (GitServiceShared.removeWorktree doesn't take it yet).
- **`harness_launch` tool** — invokes `ynh run <harness>` in a working directory, optionally seeded with a prompt. Annotated `destructiveHint: true` so permissioned clients prompt; full `elicitation/create` integration is a follow-up. Output is truncated to a 4 KB suffix to keep the MCP frame bounded.

Deferred from this release: a formal `elicitation/create` flow wired into `harness_launch` (annotations carry the prompt-hint for now), `roots/list` boundary enforcement (no filesystem-touching tools currently exceed `~/Library/Application Support`), and the GitHub-PR resource (`termq://prs`) which would shell out to `gh` and needs more design.

### Added — Tooling and docs

- **`ToolParity.swift` registry** — single source of truth listing every MCP tool as `mandatoryCLI` (a matching `termqcli` subcommand must exist) or `omittedCLI` (with a stated reason). Five `ToolParityTests` enforce classification at build time: adding a tool without classifying it fails CI.
- **`Scripts/check-mcp-docs.sh`** — narrow CI gate that fails when MCP surface files (`SchemaDefinitions.swift`, `ToolParity.swift`) change without a matching `Docs/Help/reference/mcp.md` update. Override via `[no-doc]` in commit subject for genuine no-surface changes.
- **`Docs/Help/reference/mcp.md` rewritten** — reflects the full Tier 0–3 surface, includes a spec-feature support matrix at the top, documents the CLI-parity policy and its enforcement.
- **`Docs/Help/tutorials/mcp-subscriptions.md`** — new tutorial walking through the resource-subscription feature with worked code and sharp-edges section.

Known gap: the Tier 2 / Tier 3 tools introduced on the MCP surface (`restore`, `whoami`, `create_column`, `rename_column`, `delete_column`) do not yet have matching `termqcli` subcommands. The parity registry classifies them as `mandatoryCLI` so the test currently passes by name only — adding the CLI subcommands is a follow-up that will tighten the registry test to verify actual CLI command existence.

## [0.11.17] - 2026-07-21

### Fixed — Terminal

- **Ctrl+F now performs a real terminal buffer search instead of doing nothing.** The search bar reused the Help window's "Search help..." placeholder, and on submit merely filtered buffer lines into a hidden array — nothing was highlighted, scrolled to, or navigable. It now drives SwiftTerm's built-in search engine (ported from the xterm.js search addon): each keystroke selects and scrolls to the first match, a match counter shows current position and total (e.g. "2/14"), and Enter plus the chevron buttons cycle next/previous. New `terminal.search.*` strings are localized across all 40 languages.

## [0.11.16] - 2026-07-18

### Fixed — Kanban Board

- **Long or numerous tag/badge chips on a card no longer force the card wider than its column, bleeding into neighboring columns and squashing the board layout.** Badge/tag chips used `.fixedSize()`, forcing them to report unbounded ideal width during layout negotiation, fighting the custom FlowLayout's wrapping; FlowLayout's unbounded child measurement also left a single very long unbroken tag/badge value with nothing to truncate against even with `lineLimit` set. Chips no longer use `.fixedSize()`, the card body and FlowLayout containers are bounded to the column's actual width, individual chips are capped at a shared 150pt width with middle truncation, and every text element on a card (and the column header name) now has explicit `lineLimit`/`truncationMode`.

## [0.11.15] - 2026-07-09

### Fixed — Sidebar

- **The Prune Local Branches and Prune Worktrees sheets no longer push their header and footer buttons off-screen when the list is long.** Both sheets rendered their branch/entry list in a bare `VStack` with no height constraint, so with many local branches or stale worktree entries the list grew unbounded and the confirm/cancel buttons became unreachable. Both lists are now wrapped in a scrollable container capped at a fixed height, matching the pattern already used by the sibling Prune All Worktrees and Prune Closed PRs sheets.

## [0.11.14] - 2026-07-03

### Fixed — Harnesses

- **Installing a plugin immediately after creating a harness no longer fails with "not a valid harness id".** The harness creation wizard's success screen passed the raw harness name (e.g. `media-manager`) to the plugin-install flow instead of the canonical harness id (e.g. `local/media-manager`) that `ynh include add` requires, producing a broken command. The wizard now resolves the canonical id from the freshly-refreshed harness list before handing off, matching the pattern already used by the harness detail page's "Configure from Marketplaces" flow.

## [0.11.13] - 2026-06-24

### Added — Menus

- **A reorganized menu bar that surfaces features that were previously buried.** Repository, harness, and marketplace operations — and terminal navigation — were reachable only from sidebar toolbars and right-click menus. The menu bar is reorganized so they are discoverable and keyboard-accessible: **File** is slimmed to terminal lifecycle (new / open / export / close / delete); **View** gains the sidebar toggle, zoom, board navigation, and the Command Palette; **Edit** gains Find; and a single new **Workspace** menu collects **Repositories**, **Harnesses**, and **Marketplaces** as flyout submenus — each with its global actions (Add, Refresh All, and Settings deep-links) — alongside Logging & Diagnostics. This replaces the separate per-domain menus and the old Utilities menu.
- **A live "jump to terminal" list in the Window menu.** The five most-recently-active terminals appear with ⌘1–⌘5, most-recent first — so ⌘1 is the current terminal and ⌘2 the one you were just on, like a switcher. "All Terminals…" opens the Command Palette when there are more than five.
- **Prune All Worktrees.** A single command (Workspace ▸ Repositories) dry-runs a worktree prune across every repository and shows one confirmation listing the stale records per repository, instead of pruning each one individually.

All new menu labels are localized across all 39 supported languages.

## [0.11.12] - 2026-06-24

### Fixed — Worktrees

- **The New Worktree sheet now defaults "Base Branch" to the repository's real default branch, even when the remote's default changed after the repo was cloned.** TermQ read the default from the local `refs/remotes/origin/HEAD` symref, which git sets once at clone time and never refreshes on `fetch` or `pull` — so a repository whose remote default later moved (e.g. from `main` to `develop`) kept offering the stale branch as the base for new worktrees. TermQ now refreshes `origin/HEAD` from the remote (`git remote set-head origin --auto`) both when a repository is added and when the New Worktree sheet opens, so the suggested base follows the remote's current default. The refresh is best-effort: if it can't reach the remote it falls back to the last known value rather than failing.

## [0.11.11] - 2026-06-20

### Fixed — Terminal

- **Typed text no longer goes missing and the cursor no longer floats outside the box in full-screen terminal apps.** In a tmux control-mode card running a full-screen TUI (e.g. Claude Code), SwiftTerm's grid and tmux's pane size could settle 1–2 cells apart, so tmux's absolute-positioned output — notably a bottom-anchored input box — painted into a row/column SwiftTerm didn't have. The typed characters stayed invisible until a reflow (pressing Enter) or a window resize forced the two sizes back into agreement. For the single-pane case the resize handler now sends SwiftTerm's exact grid to tmux instead of snapping to a near-but-different value, keeping the two in lockstep. Multi-pane layouts keep the ±2 rounding tolerance they need to avoid resize oscillation.

### Added — Diagnostics

- **Geometry desync detector.** When a control-mode pane's SwiftTerm grid diverges from its tmux pane size, TermQ logs a `geo DESYNC` warning (the pane id and each side's cols×rows, with deltas); the resize decisions that drive sizing are logged at notice level. Both persist in release builds and carry only grid dimensions — never terminal content — so any recurrence can be diagnosed after the fact via `log show`.

## [0.11.10] - 2026-06-20

### Added — Terminal UI

- **Relaunch a non-live terminal card from its right-click menu — no delete-and-recreate.** When a card's terminal isn't running, its context menu now mirrors the Repositories sidebar's launch options: **Launch `<harness>`** (when the card's directory resolves to a configured harness), **Run with Focus…**, **Quick Launch Focus**, and **Quick Terminal** (a fresh plain shell at the card's directory). The harness/focus actions rewrite the card in place — preserving its identity tags (`backend`, `shell`, `session`, `window`, `repository`); **Quick Terminal** opens a brand-new throwaway card so it never re-attaches to a card's stale session. A card is matched back to its harness/worktree/repo via its `harness` tag first, then by matching its working directory against tracked worktrees and registered repositories.

## [0.11.9] - 2026-06-18

### Added — Terminal UI

- **"Copy without Indentation" context-menu item in the terminal.** Sibling to "Copy without Line Breaks" (0.11.6). A TUI (e.g. Claude Code) often renders a multi-line command — such as a quoted heredoc — with a uniform left indent; a normal copy carries that indentation, and the leading whitespace breaks the command when pasted into a shell. The new item runs the standard copy then rewrites the pasteboard with the common leading indentation removed while preserving line breaks, so the literal command pastes cleanly. Only the shared outer indent is stripped — relative indentation within the block (a nested heredoc body, an `if`/`fi` block) is kept intact.

## [0.11.8] - 2026-06-15

### Added — Terminal UI

- **Terminal font-size zoom.** Increase, decrease, and reset the focused terminal's font size live from the **View** menu or with ⌘+ / ⌘− / ⌘0 (⌘= also zooms in). The change applies to the running session immediately — no restart — and persists as a per-terminal override; ⌘0 clears the override back to the global default. Range is 6–72 pt, matching the per-terminal Font Size slider in the terminal editor.

## [0.11.7] - 2026-06-13

### Changed — Terminal

- **Drop redundant linefeed-suppression overrides.** `TermQTerminalView` and `ControlModeTerminalView` previously overrode `linefeed()` to guard `super.linefeed()` behind a `shouldSuppressLinefeed` flag, preventing streaming output from clearing a drag-selection. The upstream SwiftTerm `MacTerminalView.linefeed` now performs the same `allowMouseReporting` check itself before calling `selectNone()`, so the local overrides duplicated behaviour one level down. Both overrides and the `shouldSuppressLinefeed` property are removed. No behaviour change.

## [0.11.6] - 2026-06-12

### Added — Terminal

- **"Copy without Line Breaks" context-menu item in the terminal.** TUI apps (e.g. Claude Code) soft-wrap long commands across terminal rows; a normal copy picks up the wrap points as hard newlines and the command cannot be pasted into a shell in one piece. The new item runs the standard copy then rewrites the pasteboard as a single line — each row trimmed, blank rows dropped, joined with single spaces — so multi-line TUI output pastes cleanly.

## [0.11.5] - 2026-06-11

### Fixed — SwiftTerm stability

- **Bump SwiftTerm to 2026-06-10 HEAD (post-v1.13.0).** This picks up five upstream fixes that directly affected TermQ's terminal stability and memory behaviour:
  - **LocalProcess retain cycle** — every shell session leaked its process object; memory grew unboundedly over time ([SwiftTerm #551](https://github.com/migueldeicaza/SwiftTerm/pull/551)).
  - **Terminal retain cycle in `resetNormalBuffer`** — the terminal object leaked on every alternate-buffer exit (vim, less, tmux), compounding the per-session leak ([SwiftTerm #538](https://github.com/migueldeicaza/SwiftTerm/pull/538)).
  - **PTY read backpressure** — a missing flow-control path caused runaway memory consumption under heavy terminal output ([SwiftTerm #574](https://github.com/migueldeicaza/SwiftTerm/pull/574)).
  - **`Buffer.resize` performance** — resize cost was O(scrollback capacity) regardless of actual content; now O(content), preventing multi-second hitches on windows with large scrollback ([SwiftTerm #573](https://github.com/migueldeicaza/SwiftTerm/pull/573)).
  - **Metal renderer blank after window reparent** — the Metal view went blank after Run-with-Focus or any other operation that reparented the window ([SwiftTerm #548](https://github.com/migueldeicaza/SwiftTerm/pull/548)).
- **Remove redundant `setFrameSize` override in `TermQTerminalView`.** The override called `terminal.feed(text:)` to force a resize notification, but SwiftTerm already calls `processSizeChange` from its own `setFrameSize` — resulting in every resize firing the full resize path twice. The override is removed; resize handling is now single-path.
- **Fix pre-existing `TermQLogger.io` privacy violations in debug builds.** Two call sites were logging terminal I/O bytes with `.public` privacy level, exposing raw user data in the unified log under debug builds. Both are now `.private`.

## [0.11.4] - 2026-06-04

### Added — Run with Focus on local worktrees

- **"Run with Focus…" and the Quick Launch Focus submenu are now available on every local worktree, not just PR checkouts.** Previously these items appeared only when the worktree was linked to an open GitHub PR. Any local branch — including the main worktree — can now launch a focus run directly from its sidebar context menu. When the worktree is a PR checkout the sheet behaves as before (PR number carried through, card titles reference the PR); when it is a plain local branch the sheet falls back to the branch name in the header and omits the PR reference from card titles and instructions. `RunWithFocusContext.prNumber` is now optional.

## [0.11.3] - 2026-06-01

### Fixed — Secrets storage

- **Secrets storage no longer fails with "Keychain error: A required entitlement isn't present."** Commit `920cb46` migrated the encryption-key store from the legacy Login Keychain to the Data Protection Keychain via `kSecUseDataProtectionKeychain: true`, but the matching `keychain-access-groups` entitlement (a restricted entitlement, [TN3125 §"Entitlements on macOS"](https://developer.apple.com/documentation/technotes/tn3125-inside-code-signing-provisioning-profiles)) was never added — and cannot be added to ad-hoc-signed binaries on macOS 15 without also embedding an authorising provisioning profile, which causes "Launchd job spawn failed" at launch. `LiveEncryptionKeyStore` is now hybrid: it tries the Data Protection Keychain first and falls back to a 0o600 file in the app's data directory on `errSecMissingEntitlement`. Existing legacy Login Keychain entries are migrated into the active backend on first load. Debug builds remain file-only since they're always ad-hoc.
- **Release pipeline can opt into Data Protection Keychain via a Developer ID provisioning profile.** When the `DEVELOPER_ID_PROVISION_PROFILE_BASE64` secret is set, `release.yml` validates the profile, embeds it at `Contents/embedded.provisionprofile`, and signs the main app bundle with a new `TermQ-Release.entitlements` carrying `com.apple.application-identifier` and `keychain-access-groups`. When the secret is absent, the workflow signs with the existing basic entitlements exactly as before — no breaking change to the release flow. See CONTRIBUTING.md §"Data Protection Keychain Setup". CI logs the chosen backend (`backend: keychain` or `backend: file`) at the end of the sign step.

## [0.11.2] - 2026-05-22

### Added — Git workflow

- **"Initialize Git Submodules" toggle (Settings → General → Git).** When enabled, TermQ runs `git submodule update --init --recursive` after creating a worktree, adding a repository, or pulling — so submodule content is present before agents start working in the directory. Off by default. Failures surface stderr in the sidebar (`Submodule init failed: …`) rather than rolling back the operation, so credential issues on SSH submodules are diagnosable.

## [0.11.1]

### Fixed

- **Drag-to-select works in tmux control-mode panes.** `ControlModeTerminalView` is a bare `TerminalView` subclass and never had the `allowMouseReporting` toggle that lets users select text in panes whose inner app has mouse mode on (e.g. the Claude Code TUI). SwiftTerm's `mouseDragged` short-circuited on the inner app's mouse mode and `feedPrepare()` cleared any nascent selection on every output burst — visible as "can't select while Claude is thinking" in tmux-control panes. The drag-to-select logic (event monitors, `allowMouseReporting` toggle, auto-scroll timer, linefeed/selection/scrolled overrides) has been extracted into a new `TerminalSelectionDragController` that both `TermQTerminalView` and `ControlModeTerminalView` now own. Behaviour in Direct and tmux-attach panes is unchanged.

## [0.11.0]

### Added

- **Focus and profile editing** — editable harnesses gain full inline editing for focuses and profiles
  directly in the detail pane:
  - **Focuses** — add, edit, and remove focuses from the Focuses section. The edit sheet exposes
    the focus name, prompt, and optional profile binding. Changes round-trip through
    `ynh focus add`, `ynh focus update`, and `ynh focus remove`.
  - **Profiles** — add and remove profiles from the Profiles section. Each profile card carries
    an **⋯** menu with **Edit** (opens the profile sheet) and **Remove** (with confirmation).
  - **Profile hooks** — within the profile edit sheet, add and remove hooks per event via the
    same `plus.circle` / `minus.circle` affordances used at the harness level.
  - **Profile MCP servers** — add and remove MCP servers within a profile. The Add MCP sheet
    supports both command and SSE-URL server types with args, env vars, and HTTP headers.
  - **Profile includes** — the profile edit sheet's Includes section uses the unified Source Picker
    (Library / Git URL) to add includes, and a remove button to drop them.
- **Harness-level hook and MCP server editing** — the Hooks and MCP Servers sections of the
  composition view now support inline add and remove for editable harnesses:
  - Add hooks via `ynh hook add`, remove individual hook entries by index via `ynh hook remove`.
  - Add MCP servers via `ynh mcp add`, remove them by name via `ynh mcp remove`.
  - Remove buttons appear per-entry and are disabled while a mutation is in flight to prevent
    double-actions.

## [0.10.1]

### Added

- **Run with Focus on non-checked-out PRs** — the Run with Focus sheet and Quick Launch Focus submenu are now available from the Remote PR context menu even when the PR's branch is not locally checked out. TermQ resolves the correct worktree root automatically and launches the harness session against it.
- **Active terminal sidebar highlight** — the sidebar entry matching the currently active terminal is now displayed in bold, making it easier to track your position across many open sessions.

### Fixed

- YNH CLI invocations now use canonical harness IDs instead of bare names, preventing argument-parsing errors when harness names contain characters that the CLI interprets as flags.

## [0.10.0]

### Added

- **Remote PR feed** — the Repositories sidebar gains a **Local / Remote** toggle.
  Remote mode lists open pull requests for each registered GitHub repository,
  fetched via the `gh` CLI. The feed is priority-ordered: checked-out PRs pin to
  the top, then review-requested, then open non-draft with no reviewers, then
  everything else. Within each tier, PRs are sorted by `updatedAt` descending.
  - **Per-host identity** — login is resolved per-repository by calling `gh api user`
    with the repo's working directory, so orgs on github.com, GHEC, and on-prem GHE
    each resolve the correct account automatically.
  - **Configurable feed cap** — defaults to 20 PRs per repo; adjustable globally in
    **Settings → GitHub** or per-repo via `YNHPersistence`. Tier-1 (checked-out) PRs
    always appear regardless of the cap.
  - **Overflow indicator** — when the full list exceeds the cap, a `+ N more` footer
    shows the count of hidden PRs.
  - **Priority badges** — each PR row carries role badges: **you** (author),
    **review** (review requested), **assigned**, **draft**, and **checked out** (green).
- **Run with Focus sheet** — right-clicking any PR row with a checked-out worktree
  exposes **Run with Focus…**, a sheet for launching a `ynh run` harness session
  against that PR's worktree:
  - Harness picker pre-selects the last-used harness for the repo.
  - Focus picker pre-selects the repo's saved default focus (if set).
  - Vendor picker lets you override the harness default vendor; shows availability.
  - Profile picker is interactive in ad-hoc mode, locked to the focus's profile when
    a focus is selected.
  - Prompt textarea shows the focus prompt read-only; a **Customize** button unlocks
    it for editing.
  - **Stay interactive** toggle (gated on vendor capability) appends `--interactive`
    so the agent stays open after the initial focus response.
  - **Harness detail caching** — focuses and profiles are cached in-process after the
    first load; re-opening the sheet is instant. A **⟳** refresh button forces a
    re-read from disk when the harness YAML has changed.
  - Terminal cards created from the sheet are titled `focus: org/repo#N`, with the
    repo slug middle-truncated if the total would exceed 40 characters.
- **Remote PR context menu** — the PR row right-click menu now matches the local
  worktree menu structure (when the PR is checked out):
  - **Run with Focus…** and **Quick Launch Focus ▶** submenu (per-focus quick launch
    without opening the full sheet; populated automatically when harness detail is
    cached).
  - **Quick Terminal** / **Create Terminal…** — open a terminal at the worktree path.
  - **Reveal in Finder** / **Reveal in Terminal** / **Copy Branch Name**.
  - **Open PR on Remote** / **Copy PR URL** / **Update from Origin**.
  - **Show in Local** — jump to Local mode, focused on the worktree.
  - **Set Default Focus ▶** — change or clear the default focus for the repo (used as
    the pre-selection next time the Run with Focus sheet opens).
- **Prune Closed PRs** — a **⊘ Prune Closed PRs** action appears in Remote mode for
  repos with checked-out worktrees whose PRs have since been closed or merged. A
  confirmation sheet lists candidates with dirty/ahead flags; safe-to-prune rows are
  checked by default.
- **GitHub Settings tab** — new **Settings → GitHub** tab with a stepper for the
  global PR feed cap (5–100, step 5).
- **Convert to Worktree** — local branch rows gain a **Convert to Worktree** context
  menu action that creates a linked worktree for the branch without switching the main
  checkout.

- **Inline include and manifest editing** — the detail pane now exposes
  per-row edit and remove on every include of an editable harness, plus
  a manifest-level editor for free-form fields. Mutations stream through
  `IncludeMutator` / `HarnessManifestEditor` against YNH and refresh the
  detail in place.
- **Per-row delegate management** — delegates added by the host harness
  show as their own rows with edit + remove affordances, parallel to the
  include UX. Backed by `DelegateMutator` with the same source-aware
  apply path.
- **Unified Source Picker** — Install Harness, Add Include, and Add
  Delegate now flow through a single Library / Git / Path picker
  surface. Library tab pulls from `ynh marketplace` results; Git accepts
  any URL with optional ref/sha pin; Path lets you point at a local
  source directory. Replaces the previous bespoke install + add-include
  sheets.
- **Schema-1 → 2 migration coordinator** — on first launch against a YNH
  binary that has migrated `~/.ynh` to canonical-id schema 2, TermQ
  consumes the migration manifest and rewrites its persisted
  worktree↔harness associations from the old `<namespace>/<name>`
  shape to the new host-prefixed canonical id (`<host>/<org>/<repo>/<name>`).
  Idempotent — re-applying the same manifest is a no-op.
- **Quarantine sidebar group** — quarantined harnesses (entries YNH could
  not load due to a broken manifest) appear in a dedicated QUARANTINED
  group below LOCAL with per-row Restore and Drop actions. Drop is
  confirmation-gated and permanently removes the entry from
  `~/.ynh/.quarantine/broken/`.
- **Harness Management Phase 1** — first slice of the harness-as-first-class-citizen
  rework. Registry harnesses, local harnesses, and forks now have distinct
  identities, editability rules, and provenance display in TermQ.
- **Source badges** — sidebar rows and detail pane header show a provenance
  chip: registry name (registry installs), short Git URL (git installs),
  `Local` (path installs), or `Forked from <registry>` (forked-locals).
- **Read-only indicator** — registry harnesses display a Read-only pill;
  surfaces that direct edits will be overwritten by the next `ynh update`.
- **Update detection with three-state drift signal**
  - **Versioned** — manifest `version` bumped upstream → orange dot, info
    banner, single-click Update.
  - **Unversioned drift** — content changed upstream without a version bump
    → amber warning triangle, warning banner, confirmation step in the
    Update sheet listing each drifted include path with `installed → available`
    SHAs. Surfaces the supply-chain signal explicitly.
  - **None** — clean.
- **Fork to local** — actions menu offers Fork to local on registry harnesses;
  single-call flow against pointer-model YNH (`ynh fork --to <path>`); creates
  one editable working tree, no copy under `~/.ynh/harnesses/`. Detail pane
  shows ghost origin via `installed_from.forked_from`.
- **Duplicate** — local-only renamed copy via `ynh fork --to <path> --name
  <newname>` single call. Hidden for registry harnesses (Fork covers that
  intent). Appears in sidebar context menu and detail action menu.
- **Action menu parity** — sidebar context menu and detail action menu share
  the same canonical layout in five groups (Run, Location, Actions, Help,
  Destructive). Sidebar drops Help and advanced Actions; detail keeps
  everything. "Open in…" submenu (VS Code, Cursor, Zed, etc.), Reveal in
  Terminal, Open in browser (URL sources), Copy as Pathname all consistent.
- **Editable path resolution** — for forked-locals, Reveal/Open/Copy actions
  target the editable source tree (`installed_from.source`), not the YNH
  install slot. Single canonical "where this lives on disk" location.
- **Sidebar header spinner** — global probe in flight shows a spinner next
  to the "Harnesses" title; per-harness operations show the spinner next to
  the row.
- **Vendor override picker** — per-harness vendor override (claude / codex /
  cursor) persists across launches, surfaces as a picker badge in the detail
  header.
- **Update menu hidden for forks** — YNH explicitly refuses `ynh update` on
  forks; menu reflects that rather than offering an action that always errors.

### Changed

- **Canonical-id at the YNH CLI boundary** — every TermQ→YNH command now
  passes `harness.id` (the canonical id YNH stamps on each harness) rather
  than the bare name. Eliminates the duplicate-name bug class where a
  registry install and a local fork sharing a name could resolve to the
  wrong target. The `id || name` fallback in `HarnessRepository` is gone
  and `Harness.id` is sourced verbatim from the YNH envelope (with a
  `namespace + "/" + name` fallback for older binaries that don't emit
  the field).
- **Fork sheet aligned with `ynh fork --name`** — the fork sheet's free-form
  Identity field is replaced with an optional Name field. The new fork's
  canonical id is always `local/<name>`; submitting with no name keeps the
  source's name. Matches what the YNH binary actually exposes.
- **Detail pane refactored** — extracted `HarnessDetailViewModel` from the view;
  source classification, editability, and update signals live in pure types
  with their own test coverage. Old feature-flagged badge retired.
- **YNH command runner is injectable** — `YNHCommandRunner` protocol
  replaces direct `CommandRunner.run` calls in repository, vendor, search,
  update-availability, harness author runners, editor registry, and
  terminal session manager. Production paths use the live runner; tests
  inject stubs to exercise success and failure branches without spawning
  real YNH subprocesses.
- **YNH JSON envelope** — TermQ now reads `capabilities` and `ynh_version`
  from the structured-output envelope (YNH 0.3.0+) and gates Phase 1 features
  behind a version probe.
- **Tolerant decoder** — `Harness` decoder accepts `null` for `includes` and
  `delegates_to` (which YNH emits for broken installs whose source path is
  missing). A single bad row no longer collapses the whole sidebar.
- **Settings layering** — introduced `SettingsStore` as the single owner for
  user preferences, with explicit defaults → user → per-card override
  resolution. The four per-terminal fields the audit named — safe paste,
  font size, theme, and backend — now carry an Optional override on the card
  rather than being snapshotted from `UserDefaults` at create time. New
  cards inherit the global default and track future changes to it; the card
  editor exposes an "Override default" toggle for each field.

  **Upgrade behaviour for existing cards:** cards persisted before this
  release keep their concrete values as explicit overrides. They will
  *not* track future changes to the matching global default. To opt back
  into the global, open the card editor and turn the "Override default"
  toggle off. This is intentional — it preserves "what users had" through
  the upgrade.

## [0.9.7] — 2026-05-07

### Fixed

- **Harness loading broken against YNH 0.2.x** — v0.9.5/0.9.6 hard-coded
  the YNH 0.3 structured-output shape (`{harnesses: [...]}` envelope,
  `version_installed` field), but YNH 0.3 was never published to the
  Homebrew tap. Every user running `brew install ynh` is on YNH 0.2.3,
  which emits a bare `[Harness]` array with `version`. The mismatch
  left the Harnesses sidebar empty and produced a blank Launch card on
  worktree rows that already had a harness associated. Decoding is now
  tolerant: `YNHListEnvelope` / `YNHInfoEnvelope` accept either the 0.3
  envelope or the 0.2 bare shape, and `Harness` / `HarnessInfo` accept
  either `version_installed` or `version`. The compat layer can be
  removed once YNH 0.3 ships to the tap and a capability gate is in
  place.

## [0.9.6] — 2026-05-04

### Fixed

- **Focus stealing on MCP-driven URL deliveries** — Background `termq://`
  URL deliveries via `NSWorkspace.open(activates: false)` were triggering
  AppleEvent Reopen, and `applicationShouldHandleReopen` unconditionally
  called `makeKeyAndOrderFront`, stealing focus from whatever app the
  user was working in. The handler now only activates the window on
  genuine user-initiated reopen (unhide on Cmd+H, deminiaturize on
  Cmd+M, or bring forward when no windows are visible). Backport of
  #268.
- **Marketplace removals not persisted** — Removing a marketplace from
  Settings → External Sources didn't survive relaunch. Three concurrent
  issues fixed: the confirmation dialog read state after dismissal
  (racy), `save()` swallowed errors with `try?`, and a re-seed could
  re-add a default the user had removed. Tombstones now track removed
  defaults (`marketplaces.removedDefaultURLs.v1`); Restore Defaults
  bypasses tombstones explicitly. Backport of #264.
- **OSC 52 clipboard default mismatched Settings UI** — The runtime gate
  defaulted to `true` on unset while Settings → Data & Security
  displayed `false`, so a never-touched user saw "Off" but terminal
  programs could silently copy to the clipboard. The runtime now
  defaults to `false` to match the Settings UI. Behavior change:
  existing users who relied on the implicit-on default will need to
  enable OSC 52 explicitly. Aligned with #270.

## [0.9.5] — 2026-05-03

### Fixed

- **Harness list and detail never load (ynh 0.3+ JSON shape change)** —
  Three breaking changes in ynh 0.3.0's structured-output format
  combined to leave TermQ with an empty harness list and unreadable
  detail responses:
  1. `ynh ls --format json` switched from emitting a bare harness
     array to an envelope object `{capabilities, harnesses,
     ynh_version}`.
  2. `ynh info <name> --format json` likewise switched to an envelope
     `{capabilities, harness, ynh_version}`.
  3. The `version` field on each harness row was renamed to
     `version_installed` in both `ynh ls` and `ynh info` payloads.
  The combined effect on v0.9.4 was every dependent surface — the
  Harnesses sidebar tab, harness detail view, the launch sheet
  (rendered as a blank rounded pill or did nothing at all when invoked
  from a worktree row), install/uninstall/update flows — silently
  no-op'd. Decoders updated to the envelope shapes and the
  `version_installed` JSON key. The blank-sheet symptom reported
  against v0.9.4 was a downstream consequence; the v0.9.4 identifier
  fallback remains in place.

## [0.9.4] — 2026-05-02

### Fixed

- **Launch-from-worktree blank sheet** — Launch <harness> from a worktree
  row (or a repo's default-harness context menu) now resolves the harness
  correctly when the install is namespaced. `HarnessRepository` previously
  matched `selectedHarnessName` against `Harness.id` only — for namespaced
  installs `id` is `"namespace/name"` while `YNHPersistence` keys
  associations by bare `name`, so the lookup missed and the launch sheet
  rendered with no content (a blank rounded sheet that never populated and
  could only be dismissed with Esc). Lookup is now tolerant of either
  form, and the stale-selection eviction in `refresh()` matches the same
  rule.
- **Sheet first-paint pill** — Fork, Update, Duplicate, Install, Add
  Marketplace, and Session Recovery sheets now apply their frame at the
  `.sheet` content closure rather than inside the sheet body. Eliminates
  the rounded-rect placeholder that flashed before content resolved.
- **Phantom drift detection** — pre-pointer-model YNH builds (and migrated
  installs) no longer surface false-positive drift dots. Drift is only
  reported when both `installed` and `available` SHAs are present and differ.

## [0.9.3] — 2026-04-29

### Fixed

- Fix EXC_BREAKPOINT crash caused by @MainActor isolation inherited by system-dispatched closures in TerminalLinkResolver and TmuxControlModeSession

## [0.9.2] — 2026-04-28

### Fixed

- Re-register URL Apple Event handler after SwiftUI scene setup (#239)
- Replace -50 Finder dialog error with correct file/URL open handling (#240)

## [0.9.1] — 2026-04-28

### Fixed

- Fix appcast not updating on stable release (#233)
- Fix uninstall for local harnesses with no YNH install record (#234)

## [0.9.0]

### Added

- **YNH Harness sidebar** (opt-in via Settings → YNH Harness Toolchain) — full
  harness lifecycle inside TermQ, built across the 0.9 beta series:
  - Detects the `ynh` binary on launch and app-focus
  - Installed harnesses list sourced from `ynh ls`
  - Detail pane with info, composition (`ynd compose`), dependencies, and the
    raw `.harness.json` manifest
  - Three-tab install sheet — registry search (`ynh search`), direct Git URL,
    and local source management (`ynh sources add/remove`)
  - Worktree ↔ harness linking — right-click a worktree to set, clear, or
    launch its configured harness; linkage stored in TermQ's `ynh.json`
  - Launch sheet with vendor, focus, prompt, working directory, and backend
    pickers, backed by `ynh run`
  - Update and uninstall from the detail pane's ⋯ menu or the sidebar
    context menu — confirmation alert warns about linked worktrees and open
    terminals before uninstalling; transient operation terminals auto-close
    on success and stay open on failure so errors remain readable
  - YNH subprocess stderr surfaces directly in the detail error banner
  - Harness-launched cards persist and deduplicate on re-launch
  - Tree layout with grouping for harness and marketplace sidebars
  - Pin marketplace and harness registry to a git ref
- **YNH 0.2 support** — namespace model, marketplace rename, capabilities gate
- **Marketplace browser** — registry search, direct Git URL install, harness wizard
- **Git worktree sidebar** — integrated worktree management with branch operations
  and drag-and-drop ordering across sidebar tabs
- **Open in Editor** submenu for worktree and harness context menus
- **Right-click context menu** in terminal with Copy and Paste
- **Protected branches deny-list** for Prune Merged Branches
- **Auto-tags, terminal naming, and tag tooltip**
- **In-app diagnostics log viewer**
- **Release notes generation** from conventional commits

### Changed

- Worktree creation unified into a single sheet
- Harness and marketplace sidebars adopt tree layout with grouping
- Security settings inherited from global defaults when creating new terminals
- TUI rendering corrected in tmux control mode terminals

### Fixed

- Fix upward scroll during text selection against streaming output
- Restore Reveal in Terminal across sidebar tabs
- Prevent SwiftUI from closing main window on URL events
- Spontaneous window hide — guard `NSApp.unhide` against calling on visible app
- Worktree row shows spinner during deletion
- Text selection and scroll in terminals with mouse tracking
- Restore tab drag-and-drop
- GitHub install and `ynh include add` GitHub source shorthand expansion
- Relative plugin paths in `ynh include add`
- Scroll tab bar to reveal selected terminal on sidebar jump
- Preserve tmux pane focus across SwiftUI re-renders
- Use async `panel.begin()` for Browse button in path pickers

### Security

- Migrate SecureStorage to Data Protection Keychain
- Use file-based key storage in debug builds

## [0.5.2] - 2026-01-14

### Fixed

- **Critical crash fix**: Resolved Swift 6 concurrency crash when dragging cards
  - The crash was caused by dispatch source handlers inheriting @MainActor isolation
  - Created separate FileMonitor helper class to avoid actor isolation in dispatch callbacks
- Build reliability improvements to prevent incorrect binary from being bundled

## [0.5.1] - 2026-01-14

### Fixed

- Release workflow now correctly generates Info.plist for app bundles

## [0.5.0] - 2026-01-14

### Added

- **MCP Server Integration** (`termqmcp`): LLM agents can now interact with TermQ via Model Context Protocol
  - `termq_list`, `termq_get`, `termq_find`, `termq_open` tools for reading terminal state
  - `termq_create`, `termq_set`, `termq_move`, `termq_pending`, `termq_context` for automation
- **File monitoring**: Board changes from MCP server are automatically detected and refreshed
- **MCP status indicator**: Shows whether the MCP server is installed and if LLM has accessed current terminal
- **Generate Init Command**: New section in Settings > Agents to generate terminal init commands
- **Terminal environment variables**: `TERMQ_ID`, `TERMQ_NAME`, etc. available in terminal sessions
- **LLM-friendly CLI commands**: `termq list`, `termq get`, `termq set`, `termq pending` for automation
- Column descriptions: Add optional descriptions to columns

### Changed

- Settings reorganized into General/Tools tabs
- Terminal Editor reorganized into General/Advanced tabs
- Claude AI assistant configuration added

### Fixed

- Focus stealing prevented during terminal text selection
- Column drag-to-reorder functionality restored
- CLI deadlock when launching TermQ app resolved

## [0.4.0] - 2026-01-11

### Added

- 8 built-in terminal color themes (Dracula, Nord, Solarized, One Dark, etc.)
- Command palette for quick terminal switching (⌘K)
- Session export to save terminal buffer to text files
- Terminal buffer search (⌘F)
- Zoom mode to maximize terminal view (⌘⇧Z)
- Smart paste with dangerous content warnings
- Custom font support per terminal
- Drag-drop reordering for columns
- Init commands and LLM prompt fields on terminal cards
- Badge fields with comma parsing and open tab indicators
- Terminal bell notifications and OSC sequence support
- Native Terminal.app integration (launch at current directory)
- Session tabs with favourites and drag-drop reordering
- Bin feature for soft-delete terminal recovery
- Copy-on-select option in preferences
- Auto-scroll during text selection
- Per-terminal settings
- Alternate scroll mode for mouse wheel in fullscreen apps
- Colored column dropdown in toolbar
- Docsify server for help documentation preview
- Manual release target (`make publish-release`)

### Changed

- Reorganized documentation structure with new screenshots
- Improved card layout (badges after header, tags at bottom)
- Updated icons

### Fixed

- Column dropdown styling
- Drag-to-reorder cards upward within columns
- Delete new column when cancelling creation dialog
- UI polish and bell callback reliability
- Debug/release build isolation
- Window drag scroll bug

## [0.3.1] - 2025-12-15

### Added

- Searchable Help window

### Fixed

- Copy/paste functionality (SwiftTerm upgrade)

## [0.3.0] - 2025-12-01

### Added

- Pinned terminals with quick-switch tabs
- Keyboard shortcuts for terminal management
- Quick new terminal button in focused terminal toolbar
- Pin toggle in board view
- Responsive columns with consolidated toolbar
- `make run` target to build and launch app

### Fixed

- Terminal CWD switching
- Switch to new terminal after creation

## [0.1.0] - 2025-11-15

### Added

- Initial public release
- Kanban board layout for organizing terminal sessions
- Persistent terminal sessions across views
- CLI tool (`termq open`) for launching terminals
- Settings for CLI installation
- Visible delete button with confirmation dialog
- Basic terminal card management

[0.5.0]: https://github.com/eyelock/TermQ/releases/tag/v0.5.0
[0.4.0]: https://github.com/eyelock/TermQ/releases/tag/v0.4.0
[0.3.1]: https://github.com/eyelock/TermQ/releases/tag/v0.3.1
[0.3.0]: https://github.com/eyelock/TermQ/releases/tag/v0.3.0
[0.1.0]: https://github.com/eyelock/TermQ/releases/tag/v0.1.0
