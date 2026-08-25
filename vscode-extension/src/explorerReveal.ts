import * as vscode from 'vscode';

const PENDING_KEY = 'termq.pendingReveal';
const FOLDER_ADDED_TIMEOUT_MS = 5000;

/**
 * Bring the Explorer forward and select a folder in it.
 *
 * `revealInExplorer` alone selects the resource but leaves whatever view is
 * already showing in front, so the folder you just added stays out of sight.
 */
export async function focusExplorerOn(uri: vscode.Uri): Promise<void> {
  await vscode.commands.executeCommand('workbench.view.explorer');
  await vscode.commands.executeCommand('revealInExplorer', uri);
}

/**
 * Note a folder to reveal once it exists.
 *
 * Adding the first folder, or turning a single-folder window into a multi-root
 * workspace, restarts the extension host — anything queued in memory dies with
 * it. Recording the intent in `globalState` lets the next activation finish the
 * job. `globalState` rather than `workspaceState` because the workspace
 * identity itself changes in exactly that case.
 */
export async function rememberReveal(state: vscode.Memento, fsPath: string): Promise<void> {
  await state.update(PENDING_KEY, fsPath);
}

async function clearPending(state: vscode.Memento): Promise<void> {
  await state.update(PENDING_KEY, undefined);
}

/** Finish a reveal recorded before the host restarted. Safe to call always. */
export async function consumePendingReveal(state: vscode.Memento): Promise<void> {
  const pending = state.get<string>(PENDING_KEY);
  if (!pending) {
    return;
  }
  await clearPending(state);
  const folder = (vscode.workspace.workspaceFolders ?? []).find((f) => f.uri.fsPath === pending);
  if (folder) {
    await focusExplorerOn(folder.uri);
  }
}

/**
 * Reveal the folder once VS Code reports it added.
 *
 * `updateWorkspaceFolders` returns before the folder is actually present, and a
 * trust prompt can delay it further, so revealing immediately targets something
 * that is not there yet. When the host restarts instead, this never resolves and
 * the recorded intent takes over.
 */
export function revealWhenAdded(state: vscode.Memento, uri: vscode.Uri): void {
  const timer = setTimeout(() => subscription.dispose(), FOLDER_ADDED_TIMEOUT_MS);
  const subscription = vscode.workspace.onDidChangeWorkspaceFolders((event) => {
    if (!event.added.some((folder) => folder.uri.fsPath === uri.fsPath)) {
      return;
    }
    clearTimeout(timer);
    subscription.dispose();
    void clearPending(state);
    void focusExplorerOn(uri);
  });
}
