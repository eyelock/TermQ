# TermQ

## Agent Content

Everything this repository ships for agents is under `.agents/`:

| Path | What it is |
|---|---|
| `.agents/skills/termq-guide/` | the one skill for people **using** TermQ. The `termq-guide` plugin is this skill alone |
| `.agents/skills/` (the rest), `.agents/agents/`, `.agents/commands/` | for people **developing** TermQ. The `termq-dev` plugin is the whole `.agents/` folder |
| `.agents/harness/plugin.json` | the `termq-dev` harness: all of the above, plus sensors, profiles, focuses and included skills |

The root `.mcp.json` is for contributors: it starts `termqmcp --debug`. Claude Code and Copilot
CLI load it from any plugin whose source is the repository root, so this repository's Claude,
Copilot and Cursor indexes point `termq-guide` at the skill folder. The root manifests, with
`"mcpServers": {}` to keep the server out, are for installs from the root: `.claude-plugin/` for
Codex, which does not register a skill from that folder, and `.cursor-plugin/` for the shared
`eyelock/assistants` marketplace, because Cursor documents no subfolder form for a remote source.

Claude Code does not load these folders by itself. To get the skills and commands such as
`/verify`, install and start the harness from the repository root:

```bash
ynh install . --trust
termq-dev
```

Or install the `termq-dev` plugin from this repository's marketplace. The harness also adds
the included skills and the sensors. The plugin does not.

## Architecture

Three tiers. Each has a distinct role:

```
/command        User invokes → thin orchestration script
    ↓
Agent           Specialist worker, own context window, skills preloaded
    ↓
Skill           Domain knowledge library, portable, self-contained
```

**At session start:** Load the `termq-dev` skill. Run `git status`. Check `.claude/sessions/` for handover notes.

---

## ABSOLUTE RULE — NEVER COMMIT DIRECTLY TO MAIN OR DEVELOP

Direct commits to `main` or `develop` are forbidden without exception.

Every change goes through a branch and PR:

Feature work → `develop`:
```
git checkout -b fix-<description>   # always start here
... implement ...
/verify
/commit
/push                               # PR targets develop
```

Release promotion → `main`:
```
# PR: develop → main (you merge this)
# Then tag the merge commit on main for stable release
```

There is no urgency, no hotfix, no one-liner that justifies bypassing this. If there is a genuine technical reason to land directly on `main` or `develop`, the user must explicitly instruct it. Never decide this unilaterally.

---

## Core Development Workflow

For all features, fixes, and refactoring:

**Before coding:** Follow the implementation prep steps in the `termq-dev` skill (session-start reference). Do not use Edit or Write tools until context is gathered, files are read, and baseline passes.

### 0. Create a branch
```bash
git checkout -b <type>-<description>
```
This is not optional. Do it before any code changes.

### 1. Implement ↔ 2. Verify (loop until clean)

**Implement** — write code following the `code-style` skill

**Verify** → `/verify` — reviewer runs the quality gate + code analysis; localizer validates if UI files changed

Findings from /verify must be resolved before moving on.

### 3. Commit
→ `/commit` — local commit using `commit-conventions` skill for format

### 4. Push
→ `/push` — logging-auditor runs, then push branch, open PR, monitor CI, ask before merging

---

## Release Workflows

| Command | What it does |
|---|---|
| `/release` | Stable release from main (after develop → main PR) |
| `/release-beta` | Beta pre-release from develop |
| `/release-hotfix` | Critical patch from a tagged base |

All three invoke the `releaser` agent, which uses the `release` skill.

---

## Agents

| Agent | Auto-triggered when | Also invoked by |
|---|---|---|
| `termq-explorer` | Preparing for implementation | — |
| `reviewer` | Code changes are made | `/verify` |
| `logging-auditor` | Files touching logging change | `/push` |
| `localizer` | Localization work needed | `/localization` |
| `releaser` | Release requested | `/release*` |

---

## Skills

| Skill | Contains |
|---|---|
| `termq-dev` | Project structure, module map, toolchain rules, worktrees, settings architecture |
| `quality-gate` | The four checks that must pass before committing (build, lint, format, tests) |
| `code-style` | Swift 6 concurrency, error handling, memory management, UI components, testing |
| `logging-rules` | Logging privacy boundaries — app-wide, treat terminal output as user data |
| `localization-procedures` | Translation workflows, language codes, file paths, scripts |
| `commit-conventions` | Branch naming, commit format, PR template, merge rules |
| `release` | Stable, beta, and hotfix release procedures |
| `sparkle-updater` | Sparkle auto-update pipeline, signing, appcast, known pitfalls |
| `harness-vendor-integration` | Adding or changing an AI coding CLI in harness launch and Wheelhouse seats |
| `termq-guide` | Using TermQ, for people who are not changing it |

Skills are self-contained and portable. They do not reference project files, other skills, or commands. AGENTS.md and commands reference skills, not the other way around.

---

## Standards

Every CI run consumes energy. The `quality-gate` skill defines what must pass locally before any push. If local checks pass but CI fails, that is a bug — investigate and file an issue.

---

## Directory Structure

```
AGENTS.md                      ← this file, the navigation hub
.agents/
├── commands/                  ← user-invocable LLM scripts (thin orchestrators)
│   ├── verify.md
│   ├── commit.md
│   ├── push.md
│   ├── localization.md
│   ├── release.md
│   ├── release-beta.md
│   └── release-hotfix.md
├── agents/                    ← sub-agent definitions
│   ├── termq-explorer.md
│   ├── reviewer.md
│   ├── logging-auditor.md
│   ├── localizer.md
│   └── releaser.md
├── skills/                    ← domain knowledge (agentskills.io format)
│   ├── termq-guide/
│   ├── termq-dev/
│   ├── quality-gate/
│   ├── code-style/
│   ├── logging-rules/
│   ├── localization-procedures/
│   ├── commit-conventions/
│   ├── release/
│   ├── sparkle-updater/
│   └── harness-vendor-integration/
├── harness/plugin.json        ← the termq-dev harness
├── .claude-plugin/            ← the termq-dev plugin manifest (also .cursor-plugin/)
└── plugins/marketplace.json   ← marketplace index for Codex
.claude/
├── CLAUDE.md                  ← points Claude Code at this file
├── settings.json              ← project permissions (committed, follows worktrees)
├── settings.local.json        ← personal overrides (gitignored)
├── plans/                     ← implementation plans (gitignored)
└── sessions/                  ← session handovers (gitignored)
```

---

## Choose Your Adventure

**Starting a session?**
→ Load `termq-dev` skill, `git status`, check `.claude/sessions/`

**Working on a feature or fix?**
→ implement → `/verify` → `/commit` → `/push`

**Localization work?**
→ `/localization <action> [language]`

**Creating a release?**
→ `/release`, `/release-beta`, or `/release-hotfix`

**Investigating only (no planned changes)?**
→ Use `termq-explorer` directly — no need for the full workflow

**Doc-only changes?**
→ Skip `/verify`, just `/commit` → `/push`
