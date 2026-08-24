import * as fs from 'fs';
import * as vscode from 'vscode';
import { BOARD_FILENAME, resolveDataDirectory } from './boardLoader';
import { BoardTreeProvider, CardNode } from './boardTree';
import { copyPath, focusInTermQ, newTerminal, openWorktree, revealInFinder } from './cardActions';

const REFRESH_DEBOUNCE_MS = 150;

/** Command bound to a plain single click, per the `termq.clickAction` setting. */
const CLICK_COMMANDS: Record<string, string | undefined> = {
  focus: 'termq.focusInTermQ',
  openWorktree: 'termq.openWorktree',
  newTerminal: 'termq.newTerminal',
  none: undefined,
};

function settings() {
  const config = vscode.workspace.getConfiguration('termq');
  const profile = config.get<string>('profile', 'production');
  return {
    profile,
    dataDirectory: resolveDataDirectory(profile, config.get<string>('dataDirectory', '')),
    clickCommand: CLICK_COMMANDS[config.get<string>('clickAction', 'focus')],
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

  const treeView = vscode.window.createTreeView('termq.board', { treeDataProvider: provider });
  const applyStatus = () => {
    treeView.message = provider.statusMessage;
  };
  applyStatus();

  const refresh = () => {
    provider.refresh();
    applyStatus();
  };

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
    vscode.commands.registerCommand('termq.openWorktree', onCard((n) => openWorktree(n.card, true))),
    vscode.commands.registerCommand('termq.openWorktreeHere', onCard((n) => openWorktree(n.card, false))),
    vscode.commands.registerCommand('termq.newTerminal', onCard((n) => newTerminal(n.card))),
    vscode.commands.registerCommand('termq.focusInTermQ', onCard((n) => focusInTermQ(n.card, settings().profile))),
    vscode.commands.registerCommand('termq.revealInFinder', onCard((n) => revealInFinder(n.card))),
    vscode.commands.registerCommand('termq.copyPath', onCard((n) => void copyPath(n.card))),
    vscode.workspace.onDidChangeConfiguration((event) => {
      if (!event.affectsConfiguration('termq')) {
        return;
      }
      const next = settings();
      provider.configure(next.dataDirectory, next.clickCommand);
      watcher.watch(next.dataDirectory);
      applyStatus();
    })
  );
}

export function deactivate(): void {
  // Everything is registered in context.subscriptions.
}
