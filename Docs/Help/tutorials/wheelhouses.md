# Wheelhouses (Beta)

> **Beta.** The Wheelhouses tab is new and still changing. It is off by default; turn it on in Settings when you want to try it.

A **Wheelhouse** is a team of AI agents run as named, long-lived **seats** — a desk you talk to, crew you design and review with, standing roles that run on their own, and workers that build one piece of work at a time. The idea comes from Steve Yegge's [Wheelhouse pattern](https://yegge.ai/essays/the-shape-of-things-to-come/); the [`wheelhouse` plugin](https://github.com/eyelock/assistants/tree/develop/plugins/wheelhouse) builds one out of [YNH](https://github.com/eyelock/ynh) harnesses, with its work in Beads and its memory in ynm.

The Wheelhouses tab lets you run one from TermQ: every seat at a glance, two or three of them side by side, and the ones that need you brought to the front.

**Requires:** [YNH](https://github.com/eyelock/ynh) installed, and a Wheelhouse repository made with the `wheelhouse` plugin.

---

## 1 — Turning it on

Open Settings (**⌘,**) › **Wheelhouses** and switch on **Show Wheelhouses sidebar tab**.

![Wheelhouses setting](../Images/wheelhouse-feature-flag-settings.png)

A steering-wheel icon joins the tabs at the top of the sidebar. **⌃⌘W** jumps to it from anywhere (⌃⌘R, ⌃⌘H and ⌃⌘M do the same for Repositories, Harnesses and Marketplaces).

---

## 2 — Adding a Wheelhouse

A Wheelhouse is a repository with a roster at `.agents/skills/roster/assets/roster.json`. Any repository already in your Repositories list that has one appears in the tab automatically.

To add one, click **＋** in the Wheelhouses header (or choose **Add Wheelhouse…** from the switcher), paste the folder's path — `~/…` and quoted paths work — and press **Add**. **Choose Folder…** picks it in a folder panel instead. TermQ checks for the roster and adds the folder as a repository. With more than one Wheelhouse, the switcher at the top of the tab picks one, or **All Wheelhouses**.

---

## 3 — The seats

![The Wheelhouse stage](../Images/wheelhouse-stage.png)

The sidebar lists every seat, grouped the way the plugin groups them — **Desk**, **Crew**, **Standing**, **Workers** — each with its role (Designer, Reviewer, Dispatcher, Builder · ynh, …). Hover a seat for its mandate.

- **The dot** — what the seat is doing:

  | Dot | Meaning |
  |---|---|
  | Orange | The seat needs you |
  | Filled blue | Its session is running in a TermQ terminal |
  | Green ring with a centre | A session is open in the background, with no terminal here: started from another terminal, or by another seat |
  | Solid green | Checked in on a bead in the last 20 minutes |
  | Hollow green | Connected and idle: ynh can reach it, with nothing running |
  | Hollow grey | Nothing running |

  Hover the dot for its meaning and, where ynh records it, who started the session. TermQ learns this from `ynh ps`, so background and connected seats need a ynh that has it.
- **Numbered badges** — the seat's Quick Terminals (see below). Click one to bring it up; right-click to close it.
- **The line underneath** — the bead the seat is working on, read from the Wheelhouse's work graph, *waiting on #…* when it waits on a pull request, or *idle*.
- **⚠ Action required** — something stops the seat from running (see [Seats that can't run](#11--seats-that-cant-run)).

Above the list, **Terminals**, **Activity** and **Memories** choose what the main panel shows, and what a click does. On **Terminals**, clicking a seat opens it. On the other two it shows that seat's page and launches nothing, and clicking the Wheelhouse's name shows every seat of it. The arrow beside the name collapses the Wheelhouse on all three. A seat's right-click menu is the same on all three.

Right-click the Wheelhouse's own row for **Reveal in Finder**, **Open in Terminal**, **Copy Pathname** and **Open In** your editor, for the Wheelhouse folder.

---

## 4 — The stage

While the Wheelhouses tab is open, the main panel is the **stage**: only Wheelhouse seats — your other terminals stay in their own tabs, and seats stay out of theirs.

- With nothing pinned, the stage is **one seat, full width**: bringing up another seat replaces it.
- **Pin** a seat (the pin on its pane, or **Keep on Stage** when you right-click it) and it stays, with one more column beside it for whichever seat you bring up next. Bringing up a pinned seat shows just the pinned ones. Up to three columns fit.
- **Drag the divider** between panes to resize them; double-click it to make them equal again.
- Drag a pane's header onto another to reorder them.
- The **✕** on a pane (or **⌘⌫**) closes it. A seat whose harness is still running only leaves the stage and keeps running, so you never close a session you still need; one whose harness has exited is closed properly, and opening it again starts the seat afresh. When the last pane goes, the next open seat comes up.
- **⌘1**–**⌘9** bring up the open seats in the tab bar, left to right.
- **Zoom** — **⌘⌥Z**, or the zoom button on a pane, makes the focused pane fill the whole window: no sidebar, no other panes. Press it again to come back. A seat that rings while you're zoomed shows as a **Needs you** badge in the pane's header; click it to come back to that seat. (**Esc** is left to the seat — harnesses use it to interrupt.)
- The **tab bar** across the top lists every open seat, grouped Desk │ Crew │ Standing │ Workers. With seats from more than one Wheelhouse open, it groups them under each Wheelhouse's name, and each pane says which Wheelhouse it's from.
- Click into a pane to type in it; the pane you're in is outlined.
- Going back to the Repositories tab puts you back in the terminal you left.

---

## 5 — Seats that need you

**Needs you**, above the stage, lists the seats waiting on you, longest-waiting first. **⌘J** brings the next one forward.

![A seat that needs you](../Images/wheelhouse-needs-you.png)

Here Visconti has finished and is waiting: it's on the rail with how long it has waited, its dot and pane outline are orange, and the Wheelhouse shows a count in the sidebar.

A seat appears there when its terminal **rings the bell** or **sends a desktop notification** (OSC 9 or OSC 777) — the way AI CLIs say they've finished or need a decision. Most don't do it by default, so turn it on for the CLI your seats run on:

| CLI | How to turn it on |
|---|---|
| Claude Code | In the seat, `/config` › **Notifications** › **Terminal Bell** — or for every seat at once, add `"preferredNotifChannel": "terminal_bell"` to `~/.claude/settings.json`. |
| Others (Codex, Copilot CLI, Cursor, …) | Look in the CLI's settings for a *terminal bell* or *terminal notification* option. Anything that rings the bell or sends an OSC 9 / OSC 777 notification works. |

A bell counts even from the pane you're in — on a busy stage you may not be looking at it. It clears when you click into that pane or type in it.

---

## 6 — Asking a seat to do something

**Clicking a seat** in the sidebar does what its terminal's state calls for: a seat that isn't running **starts fresh** (a new session, not the last one resumed); a seat whose shell is up but whose harness has exited **resumes** its last session in the same terminal; a running seat is **shown**.

A seat on Claude Code or GitHub Copilot CLI starts with its session named `<wheelhouse>-<seat>`, such as `ynw-desk` (the Wheelhouse's folder name, then the seat's command), so you don't need to `/rename` it. A resumed Copilot session keeps the name it already had. Codex, Cursor and OpenCode can't be named at launch. A `--name` or `-n` you put in the card's command wins.

Right-click a seat (in the sidebar or the tab bar) for its actions:

- **Quick Launch ‹seat›** — what a click does.
- **Launch ‹seat›…** — the launch sheet, for a stopped seat: tick **Resume previous session** to carry on its last conversation, or pick a focus or write a prompt. **Stay interactive** is on by default.
- **Launch with Focus ▸** — the prompts its harness defines, such as *wake*, *design* or *verify*, each with its own icon; the seat starts with that focus. On a running seat this is **Ask to Focus On ▸**, and the prompt is typed into its session.
- **Quick Terminal** (**⌘T**) — see §7.
- **Hand Off** — asks the seat to take a beat and hand off: it writes its own notes for its next session.
- **Stop Session…** — ends a session ynh has running for the seat, including one TermQ has no terminal for. TermQ asks first; ynh then has the seat finish its step, and ends it after 30 seconds if it hasn't. Anything unsaved in that session is lost. With more than one session, each is listed by the time it started.
- **Close Terminal** (**⌘⌫**) — as the pane's **✕**: a running seat leaves the stage, a stopped one is closed.
- **Harness Details…** (**⌘I**) — the seat's harness, to read or edit. Changes apply on the seat's next session. While it runs, the page walks you through it: **① Ask it to Hand Off**, and once it has written its notes, **② Restart** — it wakes fresh on the edited harness and picks up from its own notes.
- **Install** — for a seat ynh doesn't have yet: runs `ynh install` on the seat's folder in the Wheelhouse.
- **Birth** — for an installed seat that has never had a first session. Install and Birth say *(needs io first)* while a delegate the seat depends on isn't ready, and disappear once the seat is born.
- **Keep on Stage** (**⌘P**) and **Zoom Terminal** (**⌘⌥Z**) — on the stage.
- **Reveal in Finder**, **Open in Terminal**, **Copy Pathname** and **Open In** your editor — for the seat's harness folder, to read or edit its configs.

The shortcuts act on the focused seat, and show beside the items in its right-click menu.

---

## 7 — Quick Terminals

Sometimes you want a plain shell where a seat is working, without starting the seat. Right-click a seat and choose **Quick Terminal** (or press **⌘T** on the stage): a shell opens in the seat's current folder (or the Wheelhouse's, when the seat hasn't said where it is).

Where it opens is a setting, Settings › **Wheelhouses** › **Quick Terminal placement**:

- **Split** (the default) — beneath the seat's own pane, in a panel with a card for each of its Quick Terminals. Click a card to switch, drag the divider to resize, or collapse the panel to its strip. It goes away with the seat's last Quick Terminal.
- **Staged** — each Quick Terminal takes its own place on the stage, like a seat.

![A seat with its Quick Terminals split beneath it](../Images/wheelhouse-quick-terminal-split.png)

Quick Terminals belong to their seat. They show as numbered badges beside it in the sidebar and in its pane's header — click one to bring it up — not in the tab bar or your other tabs. Open as many as you like; close one by right-clicking its badge or card.

---

## 8 — Your inbox

Seats ask you for things through the work graph: beads assigned to the name a Wheelhouse uses for "a human" (`stakker` by default), or to your own name. TermQ also learns the name each Wheelhouse uses from its beads labelled `inbox`, so Wheelhouses that call you different things all show up. When any are ready, an **Inbox** chip sits at the right of the **Needs you** rail — calm blue rather than orange, since not all of them are for you personally.

Click it to open the inbox, pinned at the right of the stage. Each bead shows its priority, kind, title and who asked; **Show details** reveals the rest, and links open in your browser.

- **Filter** by kind (decision, merge, …) with the chips under the header, or by clicking a bead's kind.
- With more than one Wheelhouse, beads are grouped under each; click a heading to fold it away.
- Right-click a bead (or use **⋯**) to **Send to** a seat — the request is typed into its session, starting it if needed — or to **Comment…**, **Close…**, copy its id or open its link. Comments and closes are made as the name the bead is assigned to.
- The inbox refreshes every minute; the refresh button reads it now.

Set the names in Settings › **Wheelhouses**: **Inbox name for any human** and **Your own inbox name**. A Wheelhouse's own name is read once per launch: if you change it there, restart TermQ.

---

## 9 — Activity and memory

**Activity** shows what your seats have been doing. Switch the main panel between **Terminals**, **Activity** and **Memories** at the top of the sidebar (at the top of the stage while the sidebar is hidden); your terminals keep running behind it, and each tab comes back where you left it. The seat you are looking at follows you between **Activity** and **Memories**.

- The arrows at the top left go back and forward through the pages you have looked at, such as after following a session one seat started for another.
- A session that started others shows its own cost, then in brackets the total with all of those.
- **Sessions** lists every session, 25 to a page. Pick a day to see only that one.
- Drag across the timeline to zoom in on a stretch of it, and **Reset Zoom** to see it all again.
- Pick **Today**, **7 Days** or **30 Days**. The page reads again by itself while it's open.
- **Open now** counts the sessions ynh has running, including ones started before the time you picked.
- **Worth a look** lists seats whose sessions failed, didn't start, or never recorded an end.
- **Sessions by seat** draws every session as a bar. Point at one for its times; click it, or a seat's name, to open that seat.
- A seat's own page lists its sessions, where the time went (the model, tools, waiting for you), its tokens and cost, and what happened in order. It never shows prompts or replies.

A session shows as **Failed** when it ended with an error, **Stopped** when something outside it ended it, and **Killed** when it was forced to quit. Point at the state for the exit code. On a seat's page, **Ask … About It** opens the seat and tells it which session it was; it checks what that session had done and waits for your reply before changing anything. A seat that isn't running is started for this on its vendor's fast model (with high effort on Claude), which needs ynh 0.19 or later; a running seat keeps the model it has.

Where a session started another, the line shows how that one went, how long it took and what it cost, and takes you to it.

Click a **Tools** line in a session to list each call with how long it took. With a ynr that reports it, you also see tokens and cost. They belong to the model request that asked for the call: one request can ask for several, so they show on the first of them, and requests that called no tool count only in the session's totals.

**Memories** shows what a seat remembers: click the seat in the sidebar, or right-click it and choose **Memory**. Click the Wheelhouse's name instead for every seat at once: a count for each seat by type, with its latest change, above one list of all their memories that you can search. Memories are grouped by type, each with what that type is for. **Own memories** lists what the seat itself has saved. **At start** shows what is loaded when a session of the seat starts, grouped into the seat's own notes, shared ones and yours. TermQ reads the `ynm hook session-start` line in the seat's harness manifest and asks ynm for the same namespaces; it never runs the hook. Pick **Small**, **Medium** or **Large** (3,000, 6,000 or 10,000 characters) to see each block size, with how many characters it uses and how many notes were left out. The size the seat's sessions get is marked, and the page opens on it. Block sizes need ynm 0.6.7 or later.

A warning at the top of the page means the seat is not starting with what it should: its hook names no namespace (so ynm fills the block from every seat's notes), the harness has more than one ynm start hook, none of the seat's own notes load, or another seat's notes do. A seat can look up more as it gets going, such as its last handoff notes, and those aren't marked. You can read memories here but not change them.

Activity needs [ynr](https://github.com/eyelock/ynr), and Memories needs [ynm](https://github.com/eyelock/ynm). TermQ runs them only while a page is open and in view, and leaves nothing running. Costs, tokens and time spent appear only for sessions that ran with an ynr relay; without one you still see when each session ran and how it ended.

---

## 10 — Focus mode

**⌃⌘F** (or **Focus** at the top right) hides everything but the Wheelhouse: no toolbar, no other tabs. Press it again, or **Exit Focus**, to come back.

---

## 11 — Seats that can't run

A seat that can't start shows **⚠ Action required** instead of *idle*, in the sidebar and in its pane's header. Hover the warning for what's wrong; click the seat and, instead of a launch that would fail, a panel shows each problem with the step that fixes it:

| Problem | What it means | Fix |
|---|---|---|
| **Not installed** | ynh has no harness by the seat's name | **Install** |
| **Delegates not committed** | The seat hands work to harnesses in the Wheelhouse that are on disk but not committed. ynh reads them from git, so the seat fails with *assembling delegates: … not found* | **Copy Commit Command** (commits just those folders), or a **Quick Terminal** to do it yourself |
| **Delegates missing** | Delegate folders the seat names don't exist | **Reveal in Finder** |
| **Last launch failed** | The seat's terminal shows ynh's error, read just after it started | **Try Again** |

**Open Anyway** launches regardless. The warning clears as soon as the problem does.

![Fixing a seat that can't run](../Images/wheelhouse-action-required.png)

---

## Known limits (Beta)

- "Needs you" relies on each CLI ringing the bell or sending a notification; one that does neither won't show there.
- One session per seat. For more of the same work in parallel, seat another worker.
- The work-graph line, the working dot and the inbox refresh every minute.
