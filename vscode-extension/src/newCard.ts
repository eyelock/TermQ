/** Start a card in TermQ for a folder. TermQ finishes the job: it owns the board. */
import { execFile } from 'child_process';
import * as path from 'path';
import * as vscode from 'vscode';
import { urlSchemeForProfile } from './cardActions';

async function pickFolder(): Promise<string | undefined> {
  const other = 'Choose a folder…';
  const folders = vscode.workspace.workspaceFolders ?? [];
  const picked = await vscode.window.showQuickPick(
    [
      ...folders.map((f) => ({ label: f.name, description: f.uri.fsPath })),
      { label: other, description: '' },
    ],
    { title: 'New Card in TermQ', placeHolder: 'Which folder is it for?' }
  );
  if (!picked) {
    return undefined;
  }
  if (picked.label !== other) {
    return picked.description;
  }
  const chosen = await vscode.window.showOpenDialog({ canSelectFolders: true, canSelectFiles: false });
  return chosen?.[0]?.fsPath;
}

export async function newCard(profile: string): Promise<void> {
  const folder = await pickFolder();
  if (!folder) {
    return;
  }
  const name = await vscode.window.showInputBox({
    title: 'New Card in TermQ',
    prompt: 'Card name',
    value: path.basename(folder),
  });
  if (!name?.trim()) {
    return;
  }
  // `open` rather than `openExternal`, which can re-encode a `&` in a value.
  const query = `path=${encodeURIComponent(folder)}&name=${encodeURIComponent(name.trim())}`;
  execFile('/usr/bin/open', [`${urlSchemeForProfile(profile)}://open?${query}`], (error) => {
    if (error) {
      void vscode.window.showErrorMessage('Could not reach TermQ to create the card.');
    }
  });
}
