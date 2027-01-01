# Tutorial 19: TermQ in VS Code

TermQ comes with an extension that puts your board inside VS Code.

## Should you install it?

**Yes, if you spend your day in VS Code.** Without leaving the editor you can:

- see your board, which cards are running, and which are waiting on you
- open a card's terminal or harness in the card's folder
- see what has changed there, as diffs
- add the folder to your window, or edit the harness

**Probably not, if you work mainly in TermQ.** The app does more than the
extension does.

**Requires:** VS Code 1.101 or later. Harness features also need
[ynh](https://github.com/eyelock/ynh).

## 1 — Install the extension

Open TermQ's **Settings → Integrations** and click **Install** under **VS Code
Extension**. TermQ installs the copy it ships with and opens a short walkthrough
in VS Code. The section only appears when VS Code (not the Insiders build) is installed.

To see the walkthrough again, click **Show Walkthrough** there, or run
**TermQ: Get Started** from VS Code's command palette.

**Updates.** The extension has its own version, which changes only when the
extension does. When an update to TermQ brings a newer one, TermQ asks once
whether to install it. Reload open VS Code windows afterwards.

To remove it, uninstall **TermQ** from VS Code's Extensions view.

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
