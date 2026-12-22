/** Open a card's harness in this window, to edit it. */
import * as fs from 'fs';
import * as path from 'path';
import * as vscode from 'vscode';
import { focusExplorerOn, rememberReveal, revealWhenAdded } from './explorerReveal';
import { harnessArgument, isYnhRun } from './resume';
import type { Card } from './types';
import * as ynh from './ynh';

const MANIFESTS = ['.agents/harness/plugin.json', '.ynh-plugin/plugin.json'];

export async function openHarnessFiles(card: Card, state: vscode.Memento): Promise<void> {
  const command = card.initCommand ?? '';
  const harness = isYnhRun(command) ? harnessArgument(command) : undefined;
  if (!harness) {
    void vscode.window.showInformationMessage(`"${card.title}" does not name a harness.`);
    return;
  }
  const source = await ynh.harnessSource(harness);
  if (!source) {
    void vscode.window.showWarningMessage(`ynh could not say where ${harness} is.`);
    return;
  }
  if (!source.local) {
    void vscode.window.showInformationMessage(
      `${harness} is an installed copy, so edits could be lost on update. Change it at its source.`
    );
    return;
  }
  const uri = vscode.Uri.file(source.path);
  const manifest = MANIFESTS.map((file) => path.join(source.path, file)).find((file) => fs.existsSync(file));
  if (manifest) {
    await vscode.window.showTextDocument(vscode.Uri.file(manifest), { preview: false });
  }
  const folders = vscode.workspace.workspaceFolders ?? [];
  if (folders.some((folder) => folder.uri.fsPath === uri.fsPath)) {
    await focusExplorerOn(uri);
    return;
  }
  // As for a worktree: adding a folder can restart the extension host.
  await rememberReveal(state, uri.fsPath);
  revealWhenAdded(state, uri);
  vscode.workspace.updateWorkspaceFolders(folders.length, null, { uri });
}
