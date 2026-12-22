# Tutorial 19: TermQ in VS Code

The TermQ extension shows your board inside VS Code, so you can open a card's
terminal or harness without leaving the editor.

**Requires:** TermQ installed and opened at least once, VS Code 1.101 or later.
Harness features also need [ynh](https://github.com/eyelock/ynh).

## 1 — Install the extension

The extension is not published yet. Build it from the repository:

```bash
cd vscode-extension
npm install
npx @vscode/vsce package
code --install-extension termq-vscode-*.vsix
```

A TermQ icon appears in the activity bar. **TermQ: Get Started** in the command
palette opens a short walkthrough.

## 2 — Read the board

The list shows your columns and cards. Drag a card to move it, or choose
**Open Board** above the list to see the columns side by side. A green icon means
the card's harness is running. A coloured name means its folder is open in this
window.

## 3 — Open a card

Click a card to open its terminal in VS Code. Right-click it for **Launch…**,
**New Terminal Here**, **Show Changes**, **Show in TermQ** and the folder actions.

Expand a harness card to start one of its focuses or profiles.

## 4 — Come from TermQ

In the app, right-click a card and choose **Open in VS Code**. VS Code selects the
card and offers to open it or add its folder.

## Settings

| Setting | Use |
|---|---|
| `termq.profile` | `debug` to read a debug build's board |
| `termq.clickAction` | What a single click on a card does |

## What is different from the app

- Secret environment variables are encrypted and are not passed to VS Code.
- Sessions started in VS Code do not use TermQ's tmux backend.
