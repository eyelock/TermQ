import * as fs from 'fs';
import * as vscode from 'vscode';
import type { Card } from './types';
import type { TerminalRegistry } from './terminalRegistry';
import {
  autorunEnabled,
  cardEnvironment,
  cardSecretKeys,
  globalEnvironment,
  resolveInitCommand,
} from './termqConfig';

/**
 * URL schemes from `AppProfile` in Sources/TermQShared/AppProfile.swift.
 * The production and debug apps register different schemes, so the profile
 * setting has to pick the right one or the URL reaches the wrong app.
 */
/** Matches the delay TermQ leaves before typing the init command. */
const INIT_COMMAND_DELAY_MS = 500;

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

/**
 * Add the card's worktree to the current window rather than opening another one.
 *
 * `vscode.openFolder` would replace the window's folder or spawn a new window;
 * neither is wanted when the point is to collect several worktrees side by side.
 * `updateWorkspaceFolders` appends instead, promoting a single-folder window to
 * a multi-root workspace on the first add.
 */
export function openWorktree(card: Card): void {
  const directory = resolveDirectory(card);
  if (!directory) {
    return;
  }
  const uri = vscode.Uri.file(directory);
  const folders = vscode.workspace.workspaceFolders ?? [];

  const existing = folders.find((folder) => folder.uri.fsPath === uri.fsPath);
  if (existing) {
    void vscode.commands.executeCommand('revealInExplorer', uri);
    return;
  }

  const added = vscode.workspace.updateWorkspaceFolders(folders.length, null, { uri });
  if (!added) {
    void vscode.window.showErrorMessage(`Could not add ${directory} to this workspace.`);
    return;
  }
  void vscode.commands.executeCommand('revealInExplorer', uri);
}

/**
 * Open a VS Code terminal configured the way TermQ would configure the card's
 * own terminal: the card's login shell in its working directory, TermQ's global
 * environment with the card's own variables layered on top, and the card's
 * `initCommand` (typically `ynh run …`) typed in once the shell is up.
 *
 * Mirrors `TerminalSessionManager.startDirectProcess` + `runInitCommand`.
 */
export interface TerminalLaunch {
  options: vscode.TerminalOptions;
  /** Command to type once the shell is up; empty when the card has none. */
  initCommand: string;
  /** Secret variables that could not be forwarded. */
  missingSecrets: string[];
}

/**
 * Build the launch configuration TermQ would use for this card.
 *
 * Shared by the click action and the terminal profile so the two cannot drift
 * apart. Mirrors `TerminalSessionManager.startDirectProcess` + `runInitCommand`.
 */
export function terminalLaunchFor(card: Card, profile: string): TerminalLaunch | undefined {
  const directory = resolveDirectory(card);
  if (!directory) {
    return undefined;
  }
  const globals = globalEnvironment(profile);
  const shell = card.shellPath?.trim();
  return {
    options: {
      name: card.title,
      cwd: directory,
      // TermQ execs the card's shell as a login shell; `-l` matches that so the
      // same profile scripts run and PATH resolves identically.
      shellPath: shell || undefined,
      shellArgs: shell ? ['-l'] : undefined,
      env: { ...globals.values, ...cardEnvironment(card) },
    },
    initCommand: resolveInitCommand(card, autorunEnabled(profile)),
    missingSecrets: [...globals.secretKeys, ...cardSecretKeys(card)],
  };
}

/**
 * Type the card's init command once the shell has settled.
 *
 * The app waits before typing so the shell has finished starting; the same
 * pause avoids racing a login shell's prompt here.
 */
export function sendInitCommand(terminal: vscode.Terminal, initCommand: string): void {
  if (!initCommand) {
    return;
  }
  setTimeout(() => terminal.sendText(initCommand, true), INIT_COMMAND_DELAY_MS);
}

/**
 * Open the card's terminal, reusing the one already open for it.
 *
 * Reuse is the default deliberately: creating a second terminal for a card also
 * re-runs its init command, so a harness card would get a second `ynh run`
 * against the same worktree. Pass `forceNew` — the explicit "Open Additional
 * Terminal" action — when that really is what is wanted.
 */
export function openTerminal(
  card: Card,
  profile: string,
  registry: TerminalRegistry,
  options: { forceNew?: boolean } = {}
): void {
  if (!options.forceNew) {
    const existing = registry.find(card.id);
    if (existing) {
      existing.show();
      return;
    }
  }

  const launch = terminalLaunchFor(card, profile);
  if (!launch) {
    return;
  }
  const terminal = vscode.window.createTerminal(launch.options);
  registry.register(card.id, terminal);
  terminal.show();
  sendInitCommand(terminal, launch.initCommand);
  warnAboutSecrets(launch.missingSecrets);
}

/**
 * TermQ keeps secret environment variables encrypted under a Keychain-held key,
 * so their values cannot be read from here and the terminal starts without
 * them. Say so plainly — a harness that needs an API key will otherwise fail
 * with no visible cause.
 */
export function warnAboutSecrets(missing: string[]): void {
  if (missing.length === 0) {
    return;
  }
  void vscode.window.showWarningMessage(
    `Started without TermQ's secret variables (${missing.join(', ')}) — they are encrypted and only readable by TermQ itself.`
  );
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
