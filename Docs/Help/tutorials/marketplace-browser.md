# Marketplace Browser

In this tutorial you'll connect TermQ to a community marketplace, browse its plugins, and learn how to find content you can use in your harnesses.

By the end you'll know how marketplaces work, how to add a custom one, and how to navigate the catalogue. The next tutorial covers using these plugins inside a harness — installing harnesses, populating them from the marketplace, and creating new harnesses from scratch.

**Time:** about 10 minutes
**Requires:** TermQ 0.8 or later

---

## 1 — What are marketplaces?

A **marketplace** is a Git repository that publishes a curated index of plugins — skills, agents, commands, and rules — packaged for YNH harnesses. Adding a marketplace to TermQ gives you a searchable catalogue you can browse without leaving the app.

Marketplaces follow a vendor-specific layout:
- Claude marketplaces keep their index at `.claude-plugin/marketplace.json`
- Cursor marketplaces keep theirs at `.cursor-plugin/marketplace.json`

TermQ clones the marketplace repo on demand and reads the index directly — no intermediary registry, no account required.

---

## 2 — Default marketplaces

On first launch, TermQ automatically adds two default marketplaces:

- **Claude Plugins Official** (`github.com/anthropics/claude-plugins-official`) — Anthropic's curated catalogue
- **eyelock assistants** (`github.com/eyelock/assistants`) — community plugins for TermQ and YNH workflows

These are fetched in the background immediately after being added. If you remove them and want them back, open **Settings** (**⌘,**) → **Marketplaces** and click **Restore Defaults** — it re-adds any defaults that are missing without duplicating ones you still have.

Three ways to get there: **⌃⌘M** from anywhere, the shopfront button at the top of the **Harnesses** tab, or **Workspace → Marketplaces**. The **↺** button beside the section title re-fetches every marketplace at once.

---

## 3 — Adding a custom marketplace

Open **Settings** (**⌘,**) → **Marketplaces** and click **Add Marketplace**.

The **Add Marketplace** sheet has two tabs:

- **Known** — a list of well-known marketplaces TermQ recognises; click **Add** on any row
- **Custom** — paste any HTTPS Git URL and pick the vendor layout (Claude or Cursor)

Click **Add**. TermQ stores the marketplace in its own config (under `~/Library/Application Support/TermQ/marketplaces.json`) and immediately kicks off the first fetch in the background.

> **Known marketplaces:** If TermQ recognises the URL you pasted in Custom tab, it auto-fills the vendor and a friendly display name.

The row updates once the fetch completes, showing how many plugins it has and when it was fetched, with a pin if you chose a ref. If the fetch fails (bad URL, no network), the row shows the error inline.

---

## 4 — Browsing the marketplace

Marketplaces are listed in **Settings → Marketplaces**, grouped by where they come from. Click one to open its plugin catalogue.

The browser shows all plugins from the index. Use the search field to filter by name, category, or tag. Each row displays:
- Plugin name and version
- Description (if provided)
- Category and tag chips
- Source indicator (relative — bundled in the repo, or external — fetched on demand)

Click a plugin to open the detail pane, which shows the full description, tags, and the list of pickable artifacts (skills, agents, commands, rules) the plugin exposes.

**External plugins:** If a plugin lives in a separate repository (source type `github`, `url`, etc.), TermQ fetches and caches it when you first open the detail. This is a one-time shallow clone — subsequent visits use the cache.

---

## 5 — Context menu

Right-click a marketplace for more:

- **Refresh** — re-fetches the marketplace index immediately
- **Open in Browser** — opens the marketplace repository in your browser. A local marketplace has **Reveal in Finder** and **Open in Terminal** instead
- **Remove** — removes the marketplace from TermQ, after asking

---

## 6 — What's next

You've added marketplaces and learned to navigate the catalogue. The next tutorial brings these plugins together with harnesses — install a harness, add marketplace plugins to it, fork existing harnesses, and create new ones with the wizard.

→ [Harnesses](harnesses.md)
