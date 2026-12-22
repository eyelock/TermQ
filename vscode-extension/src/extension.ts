import * as fs from 'fs';
import * as vscode from 'vscode';
import { BOARD_FILENAME, resolveDataDirectory } from './boardLoader';
import { BoardDragAndDrop, BoardTreeProvider, CardNode, OptionNode } from './boardTree';
import { BoardView } from './boardView';
import { BoardMutations } from './boardMutations';
import { copyPath, launchHarness, launchWith, newTerminalHere, openTerminal, openWorktree, revealInFinder, showInTermQ, useBoard } from './cardActions';
import { pickCard, RecentCards } from './cardPicker';
import { newCard } from './newCard';
import { registerHeadContent, showChanges } from './changes';
import { registerCardDecorations } from './decorations';
import { openHarnessFiles } from './harnessFiles';
import { isPending, PendingStatusBar, pendingOrder } from './pendingStatus';
import { CardTerminalProfileProvider } from './terminalProfile';
import { TermQMcpProvider } from './mcpProvider';
import { TerminalRegistry } from './terminalRegistry';
import { consumePendingReveal } from './explorerReveal';
import { RepoCommands } from './repoCommands';
import * as ynh from './ynh';
import type { Card } from './types';

const REFRESH_DEBOUNCE_MS = 150;
/** How often the running markers are rechecked while the board is visible. */
const PRESENCE_INTERVAL_MS = 30_000;

/** Command bound to a plain single click, per the `termq.clickAction` setting. */
const CLICK_COMMANDS: Record<string, string | undefined> = {
  openTerminal: 'termq.openTerminal',
  focus: 'termq.focusInTermQ',
  openWorktree: 'termq.openWorktree',
  none: undefined,
};

function settings() {
  const config = vscode.workspace.getConfiguration('termq');
  const profile = config.get<string>('profile', 'production');
  return {
    profile,
    dataDirectory: resolveDataDirectory(profile, config.get<string>('dataDirectory', '')),
    clickCommand: CLICK_COMMANDS[config.get<string>('clickAction', 'openTerminal')],
    showStatusBar: config.get<boolean>('showStatusBar', true),
    appPath: config.get<string>('appPath', ''),
  };
}

/**
 * Watches the data *directory*, not board.json itself.
 *
 * TermQ writes atomically, which means write-temp-then-rename: the original
 * inode is replaced on every save. A watcher bound to the file receives no
 * events at all after the first replace, so the directory is the only reliable
 * subject.
 */
class BoardWatcher implements vscode.Disposable {
  private watcher: fs.FSWatcher | undefined;
  private timer: NodeJS.Timeout | undefined;

  constructor(private readonly onChange: () => void) {}

  watch(dataDirectory: string): void {
    this.stop();
    try {
      this.watcher = fs.watch(dataDirectory, (_event, filename) => {
        if (filename === null || filename === BOARD_FILENAME) {
          this.scheduleRefresh();
        }
      });
      // A watcher emits 'error' asynchronously — the directory removed or its
      // volume unmounted — and an unhandled 'error' event is an uncaught
      // exception in the extension host. Drop the watcher; the refresh
      // command re-arms it.
      this.watcher.on('error', () => this.stop());
    } catch {
      // Directory does not exist yet. The tree already explains this, and the
      // refresh command remains available once TermQ has been run.
      this.watcher = undefined;
    }
  }

  /**
   * Arm the watcher if it is not already, for when the data directory did not
   * exist at activation or the watcher was dropped after an error.
   */
  rearm(dataDirectory: string): void {
    if (this.watcher === undefined) {
      this.watch(dataDirectory);
    }
  }

  /** A single board mutation emits roughly two events; collapse them. */
  private scheduleRefresh(): void {
    if (this.timer) {
      clearTimeout(this.timer);
    }
    this.timer = setTimeout(() => {
      this.timer = undefined;
      this.onChange();
    }, REFRESH_DEBOUNCE_MS);
  }

  private stop(): void {
    this.watcher?.close();
    this.watcher = undefined;
    if (this.timer) {
      clearTimeout(this.timer);
      this.timer = undefined;
    }
  }

  dispose(): void {
    this.stop();
  }
}

export function activate(context: vscode.ExtensionContext): void {
  const initial = settings();
  const provider = new BoardTreeProvider(initial.dataDirectory, initial.clickCommand, initial.profile);
  useBoard(() => provider.liveCards());

  const recent = new RecentCards(context.globalState);
  const terminals = new TerminalRegistry();
  // Terminals survive a window reload; reclaim them so a restored session does
  // not look like a board with nothing open.
  terminals.adopt(provider.liveCards());
  const statusBar = new PendingStatusBar(provider);
  const output = vscode.window.createOutputChannel('TermQ');
  const currentProfile = () => settings().profile;
  const currentAppPath = () => settings().appPath;
  const repoCommands = new RepoCommands(currentProfile, currentAppPath, output, context.globalState);
  const mcpProvider = new TermQMcpProvider(currentProfile, currentAppPath);

  const mutations = new BoardMutations(() => settings().profile, () => settings().appPath);

  const treeView = vscode.window.createTreeView('termq.board', {
    treeDataProvider: provider,
    dragAndDropController: new BoardDragAndDrop(provider, mutations),
    // Lets a drag carry several cards at once.
    canSelectMany: true,
  });
  const applyStatus = () => {
    treeView.message = provider.statusMessage;
    void vscode.commands.executeCommand('setContext', 'termq.noBoard', provider.boardMissing);
    void vscode.commands.executeCommand('setContext', 'termq.hasBoard', !provider.boardMissing);
    const waiting = provider.liveCards().filter(isPending).length;
    treeView.badge =
      waiting > 0 ? { value: waiting, tooltip: `${waiting} card(s) waiting on you` } : undefined;
  };
  applyStatus();

  let boardView: BoardView | undefined;
  const watcher = new BoardWatcher(() => refresh());
  watcher.watch(initial.dataDirectory);
  const refreshPresence = async () => {
    if (treeView.visible || boardView?.visible) {
      // TermQ may have been installed since: its folder could not be watched.
      if (provider.boardMissing) {
        watcher.rearm(settings().dataDirectory);
        provider.refresh();
        applyStatus();
      }
      provider.recheckSettings();
      provider.setSessions((await ynh.sessions()) ?? []);
    }
  };
  const presenceTimer = setInterval(() => void refreshPresence(), PRESENCE_INTERVAL_MS);
  context.subscriptions.push(
    { dispose: () => clearInterval(presenceTimer) },
    treeView.onDidChangeVisibility(() => void refreshPresence())
  );
  void refreshPresence();

  const refresh = () => {
    void refreshPresence();
    provider.refresh();
    applyStatus();
    statusBar.refresh(settings().showStatusBar);
  };

  statusBar.refresh(initial.showStatusBar);


  /**
   * Tree items arrive as the command argument. Commands run from the palette
   * have no argument, so fall back to the current selection.
   */
  const cardFrom = (node?: CardNode): CardNode | undefined => {
    if (node instanceof CardNode) {
      return node;
    }
    const selected = treeView.selection.find((item): item is CardNode => item instanceof CardNode);
    if (!selected) {
      void vscode.window.showInformationMessage('Select a TermQ card first.');
    }
    return selected;
  };

  const onCard = (run: (node: CardNode) => void) => (node?: CardNode) => {
    const target = cardFrom(node);
    if (target) {
      run(target);
    }
  };

  const withCard = (id: string, run: (card: Card) => void) => {
    const card = provider.liveCards().find((candidate) => candidate.id === id);
    if (card) {
      run(card);
    }
  };
  boardView = new BoardView(provider, mutations, {
    open: (id) => withCard(id, (card) => void openTerminal(card, settings().profile, terminals)),
    launch: (id) => withCard(id, (card) => void launchHarness(card, settings().profile, terminals)),
    show: (id) => withCard(id, (card) => void showInTermQ(card, settings().profile)),
  });

  // "Open in VS Code" on a card in TermQ. Any web page can send such a link, so
  // it only selects the card and offers what to do next.
  const showCard = async (uri: vscode.Uri) => {
    if (uri.path === '/walkthrough') {
      await vscode.commands.executeCommand('termq.getStarted');
      return;
    }
    const id = new URLSearchParams(uri.query).get('id')?.toLowerCase();
    refresh();
    const card = provider.liveCards().find((candidate) => candidate.id.toLowerCase() === id);
    if (uri.path !== '/card' || !card) {
      void vscode.window.showWarningMessage(
        `TermQ: that card is not on the ${settings().profile} board. A debug build of TermQ needs termq.profile set to "debug".`
      );
      return;
    }
    await treeView.reveal(provider.cardNode(card), { select: true, focus: true });
    const open = 'Open';
    const add = 'Add Folder to Workspace';
    const actions = provider.isOpenHere(card) ? [open] : [open, add];
    const choice = await vscode.window.showInformationMessage(`TermQ: ${card.title}`, ...actions);
    if (choice === open) {
      await openTerminal(card, settings().profile, terminals);
    } else if (choice === add) {
      await openWorktree(card, context.globalState);
    }
  };

  context.subscriptions.push(
    treeView,
    watcher,
    vscode.window.registerUriHandler({ handleUri: (uri) => void showCard(uri) }),
    boardView,
    vscode.commands.registerCommand('termq.getStarted', () =>
      vscode.commands.executeCommand('workbench.action.openWalkthrough', `${context.extension.id}#termq.start`)
    ),
    vscode.commands.registerCommand('termq.openBoard', () => {
      boardView?.reveal();
      void refreshPresence();
    }),
    vscode.commands.registerCommand('termq.launchOption', (node?: OptionNode) => {
      if (node instanceof OptionNode) {
        void launchWith(node.card, settings().profile, terminals, node.choice);
      }
    }),
    registerCardDecorations(),
    registerHeadContent(),
    vscode.workspace.onDidChangeWorkspaceFolders(() => provider.refresh()),
    vscode.commands.registerCommand('termq.showChanges', onCard((n) => void showChanges(n.card))),
    vscode.commands.registerCommand(
      'termq.openHarnessFiles',
      onCard((n) => void openHarnessFiles(n.card, context.globalState))
    ),
    vscode.commands.registerCommand('termq.refresh', () => {
      watcher.rearm(settings().dataDirectory);
      refresh();
    }),
    vscode.commands.registerCommand(
      'termq.openWorktree',
      onCard((n) => void openWorktree(n.card, context.globalState))
    ),
    vscode.commands.registerCommand(
      'termq.openTerminal',
      onCard((n) => void openTerminal(n.card, settings().profile, terminals))
    ),
    vscode.commands.registerCommand(
      'termq.openAdditionalTerminal',
      onCard((n) => void openTerminal(n.card, settings().profile, terminals, { forceNew: true }))
    ),
    vscode.commands.registerCommand(
      'termq.launch',
      onCard((n) => void launchHarness(n.card, settings().profile, terminals))
    ),
    vscode.commands.registerCommand(
      'termq.newShell',
      onCard((n) => void newTerminalHere(n.card, settings().profile))
    ),
    vscode.commands.registerCommand('termq.newCard', () => newCard(settings().profile)),
    vscode.commands.registerCommand('termq.focusInTermQ', onCard((n) => showInTermQ(n.card, settings().profile))),
    vscode.commands.registerCommand('termq.revealInFinder', onCard((n) => revealInFinder(n.card))),
    vscode.commands.registerCommand('termq.copyPath', onCard((n) => void copyPath(n.card))),
    vscode.commands.registerCommand('termq.moveToColumn', async (node?: CardNode) => {
      // Dragging is awkward with a long board or no pointer; this is the same
      // operation from the keyboard, and moves the whole selection.
      const selected = treeView.selection.filter((item): item is CardNode => item instanceof CardNode);
      const nodes = node instanceof CardNode && !selected.includes(node) ? [node] : selected;
      if (nodes.length === 0) {
        void vscode.window.showInformationMessage('Select a TermQ card first.');
        return;
      }
      const columns = provider.columns();
      const picked = await vscode.window.showQuickPick(
        columns.map((column) => ({ label: column.name, description: column.description || undefined, column })),
        {
          title: nodes.length === 1 ? `Move "${nodes[0].card.title}"` : `Move ${nodes.length} cards`,
          placeHolder: 'Target column',
        }
      );
      if (!picked) {
        return;
      }
      const moved = await mutations.moveCards(
        nodes.map((n) => n.card),
        picked.column.name,
        picked.column.id
      );
      if (moved > 0) {
        provider.refresh();
      }
    }),
    statusBar,
    terminals,
    vscode.window.registerTerminalProfileProvider(
      'termq.cardTerminal',
      new CardTerminalProfileProvider(provider, recent, () => settings().profile, terminals)
    ),
    vscode.commands.registerCommand('termq.goToCard', async () => {
      const card = await pickCard(provider, recent, {
        title: 'TermQ: Go to Card',
        placeholder: 'Recently used first',
      });
      if (card) {
        await openTerminal(card, settings().profile, terminals);
      }
    }),
    output,
    mcpProvider,
    vscode.commands.registerCommand('termq.createWorktree', () => repoCommands.createWorktree()),
    vscode.commands.registerCommand('termq.removeWorktree', () => repoCommands.removeWorktree()),
    vscode.commands.registerCommand('termq.stackStatus', () => repoCommands.stackStatus()),
    vscode.commands.registerCommand('termq.stackSubmit', () => repoCommands.stackSubmit()),
    vscode.commands.registerCommand('termq.stackRestack', () => repoCommands.stackRestack()),
    vscode.commands.registerCommand('termq.stackCreateBranch', () => repoCommands.stackCreateBranch()),
    vscode.commands.registerCommand('termq.showPending', async () => {
      const cards = provider.liveCards();
      const waiting = cards.filter(isPending);
      const card = await pickCard(provider, recent, {
        title: waiting.length > 0 ? 'TermQ: Cards Waiting on You' : 'TermQ: Cards by Staleness',
        placeholder: waiting.length > 0 ? 'Queued next actions first' : 'Nothing queued — most stale first',
        cards: pendingOrder(waiting.length > 0 ? waiting : cards),
      });
      if (card) {
        await showInTermQ(card, settings().profile);
      }
    }),
    vscode.workspace.onDidChangeConfiguration((event) => {
      if (!event.affectsConfiguration('termq')) {
        return;
      }
      const next = settings();
      provider.configure(next.dataDirectory, next.clickCommand, next.profile);
      watcher.watch(next.dataDirectory);
      applyStatus();
      statusBar.refresh(next.showStatusBar);
      mcpProvider.refresh();
    })
  );

  registerMcpProvider(context, mcpProvider);

  // Finish a reveal that a host restart interrupted.
  void consumePendingReveal(context.globalState);
}

/**
 * Publish the MCP server if this editor supports provider-based registration.
 * Guarded rather than assumed so an older editor degrades to the rest of the
 * extension working normally.
 */
function registerMcpProvider(
  context: vscode.ExtensionContext,
  provider: TermQMcpProvider
): void {
  const register = vscode.lm?.registerMcpServerDefinitionProvider;
  if (typeof register !== 'function') {
    return;
  }
  context.subscriptions.push(register('termq.mcpServers', provider));
}

export function deactivate(): void {
  // Everything is registered in context.subscriptions.
}
