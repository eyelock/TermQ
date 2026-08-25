import * as fs from 'fs';
import * as vscode from 'vscode';
import { BOARD_FILENAME, resolveDataDirectory } from './boardLoader';
import { BoardTreeProvider, CardNode } from './boardTree';
import { copyPath, focusInTermQ, openTerminal, openWorktree, revealInFinder } from './cardActions';
import { pickCard, RecentCards } from './cardPicker';
import { isPending, PendingStatusBar, pendingOrder } from './pendingStatus';
import { CardTerminalProfileProvider } from './terminalProfile';
import { TermQMcpProvider } from './mcpProvider';
import { TerminalRegistry } from './terminalRegistry';
import { consumePendingReveal } from './explorerReveal';
import { RepoCommands } from './repoCommands';

const REFRESH_DEBOUNCE_MS = 150;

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
    } catch {
      // Directory does not exist yet. The tree already explains this, and the
      // refresh command remains available once TermQ has been run.
      this.watcher = undefined;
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
  const provider = new BoardTreeProvider(initial.dataDirectory, initial.clickCommand);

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

  const treeView = vscode.window.createTreeView('termq.board', { treeDataProvider: provider });
  const applyStatus = () => {
    treeView.message = provider.statusMessage;
  };
  applyStatus();

  const refresh = () => {
    provider.refresh();
    applyStatus();
    statusBar.refresh(settings().showStatusBar);
  };

  statusBar.refresh(initial.showStatusBar);

  const watcher = new BoardWatcher(refresh);
  watcher.watch(initial.dataDirectory);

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

  context.subscriptions.push(
    treeView,
    watcher,
    vscode.commands.registerCommand('termq.refresh', refresh),
    vscode.commands.registerCommand(
      'termq.openWorktree',
      onCard((n) => void openWorktree(n.card, context.globalState))
    ),
    vscode.commands.registerCommand(
      'termq.openTerminal',
      onCard((n) => openTerminal(n.card, settings().profile, terminals))
    ),
    vscode.commands.registerCommand(
      'termq.openAdditionalTerminal',
      onCard((n) => openTerminal(n.card, settings().profile, terminals, { forceNew: true }))
    ),
    vscode.commands.registerCommand('termq.focusInTermQ', onCard((n) => focusInTermQ(n.card, settings().profile))),
    vscode.commands.registerCommand('termq.revealInFinder', onCard((n) => revealInFinder(n.card))),
    vscode.commands.registerCommand('termq.copyPath', onCard((n) => void copyPath(n.card))),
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
        openTerminal(card, settings().profile, terminals);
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
        focusInTermQ(card, settings().profile);
      }
    }),
    vscode.workspace.onDidChangeConfiguration((event) => {
      if (!event.affectsConfiguration('termq')) {
        return;
      }
      const next = settings();
      provider.configure(next.dataDirectory, next.clickCommand);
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
