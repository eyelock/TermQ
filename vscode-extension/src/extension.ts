import * as fs from 'fs';
import * as vscode from 'vscode';
import { BOARD_FILENAME, resolveDataDirectory } from './boardLoader';
import { BoardTreeProvider } from './boardTree';

const REFRESH_DEBOUNCE_MS = 150;

function currentDataDirectory(): string {
  const config = vscode.workspace.getConfiguration('termq');
  return resolveDataDirectory(
    config.get<string>('profile', 'production'),
    config.get<string>('dataDirectory', '')
  );
}

/**
 * Watches the data *directory*, not board.json itself.
 *
 * TermQ writes atomically, which means write-temp-then-rename: the original
 * inode is replaced on every save. A watcher bound to the file would go deaf
 * after the first write, so the directory is the only reliable subject.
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

  /** A single board mutation can emit several events; collapse them. */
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
  const provider = new BoardTreeProvider(currentDataDirectory());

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
  watcher.watch(currentDataDirectory());

  context.subscriptions.push(
    treeView,
    watcher,
    vscode.commands.registerCommand('termq.refresh', refresh),
    vscode.workspace.onDidChangeConfiguration((event) => {
      if (!event.affectsConfiguration('termq')) {
        return;
      }
      const directory = currentDataDirectory();
      provider.setDataDirectory(directory);
      watcher.watch(directory);
      applyStatus();
    })
  );
}

export function deactivate(): void {
  // Everything is registered in context.subscriptions.
}
