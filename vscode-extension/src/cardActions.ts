import * as fs from 'fs';
import * as vscode from 'vscode';
import type { Card } from './types';

/**
 * URL schemes from `AppProfile` in Sources/TermQShared/AppProfile.swift.
 * The production and debug apps register different schemes, so the profile
 * setting has to pick the right one or the URL reaches the wrong app.
 */
const PROFILE_URL_SCHEMES: Record<string, string> = {
  production: 'termq',
  debug: 'termqd',
};

export function urlSchemeForProfile(profile: string): string {
  return PROFILE_URL_SCHEMES[profile] ?? PROFILE_URL_SCHEMES.production;
}

/**
 * Resolve a card's working directory, reporting rather than silently doing
 * nothing when it is unset or has been deleted from disk — a card outliving
 * its worktree is normal after a prune.
 */
function resolveDirectory(card: Card): string | undefined {
  const directory = card.workingDirectory?.trim();
  if (!directory) {
    void vscode.window.showWarningMessage(`"${card.title}" has no working directory.`);
    return undefined;
  }
  if (!fs.existsSync(directory)) {
    void vscode.window.showWarningMessage(`Working directory no longer exists: ${directory}`);
    return undefined;
  }
  return directory;
}

export function openWorktree(card: Card, newWindow: boolean): void {
  const directory = resolveDirectory(card);
  if (!directory) {
    return;
  }
  void vscode.commands.executeCommand('vscode.openFolder', vscode.Uri.file(directory), {
    forceNewWindow: newWindow,
  });
}

export function newTerminal(card: Card): void {
  const directory = resolveDirectory(card);
  if (!directory) {
    return;
  }
  // A fresh shell in the card's directory. This is deliberately NOT the card's
  // own session: TermQ's default `direct` backend owns its PTY inside the app,
  // so there is nothing external to attach to. Only cards switched to a
  // tmuxAttach/tmuxControl backend could ever be joined from here.
  const terminal = vscode.window.createTerminal({ name: card.title, cwd: directory });
  terminal.show();
}

export function focusInTermQ(card: Card, profile: string): void {
  const scheme = urlSchemeForProfile(profile);
  void vscode.env.openExternal(vscode.Uri.parse(`${scheme}://focus?id=${card.id}`));
}

export function revealInFinder(card: Card): void {
  const directory = resolveDirectory(card);
  if (!directory) {
    return;
  }
  void vscode.commands.executeCommand('revealFileInOS', vscode.Uri.file(directory));
}

export async function copyPath(card: Card): Promise<void> {
  const directory = card.workingDirectory?.trim();
  if (!directory) {
    void vscode.window.showWarningMessage(`"${card.title}" has no working directory.`);
    return;
  }
  await vscode.env.clipboard.writeText(directory);
  void vscode.window.setStatusBarMessage(`Copied ${directory}`, 3000);
}
