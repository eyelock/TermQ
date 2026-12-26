import * as fs from 'fs';
import * as vscode from 'vscode';
import { tagValue, termqEnvironment } from './cardRules';
import { heldBy, runningFor, type Running } from './running';
import { commandFor, hasResume, settingsFrom, withoutResume } from './launch';
import { pickLaunch } from './launchPicker';
import { isYnhRun, removePrompt, resumeCommand } from './resume';
import * as ynh from './ynh';
import type { Card } from './types';
import { BESIDE_VARIABLE, type TerminalRegistry } from './terminalRegistry';
import { focusExplorerOn, rememberReveal, revealWhenAdded } from './explorerReveal';
import {
  autorunEnabled,
  cardEnvironment,
  cardSecretKeys,
  globalEnvironment,
  resolveInitCommand,
} from './termqConfig';

/** Matches the delay TermQ leaves before typing the init command. */
const INIT_COMMAND_DELAY_MS = 500;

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

/**
 * Add the card's worktree to the current window rather than opening another one.
 *
 * `vscode.openFolder` would replace the window's folder or spawn a new window;
 * neither is wanted when the point is to collect several worktrees side by side.
 * `updateWorkspaceFolders` appends instead, promoting a single-folder window to
 * a multi-root workspace on the first add.
 */
export async function openWorktree(card: Card, state: vscode.Memento): Promise<void> {
  const directory = resolveDirectory(card);
  if (!directory) {
    return;
  }
  const uri = vscode.Uri.file(directory);
  const folders = vscode.workspace.workspaceFolders ?? [];

  const existing = folders.find((folder) => folder.uri.fsPath === uri.fsPath);
  if (existing) {
    await focusExplorerOn(uri);
    return;
  }

  // Recorded before the call: adding a folder can restart the extension host,
  // and nothing after this line is guaranteed to run.
  await rememberReveal(state, uri.fsPath);
  revealWhenAdded(state, uri);

  const added = vscode.workspace.updateWorkspaceFolders(folders.length, null, { uri });
  if (!added) {
    void vscode.window.showErrorMessage(`Could not add ${directory} to this workspace.`);
  }
}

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
 * apart. Mirrors `TerminalSessionManager.startDirectProcess`, `runInitCommand`
 * and `resolveInitCommand` (session resume).
 */
export async function terminalLaunchFor(
  card: Card,
  profile: string,
  options: { extraSession?: boolean; command?: string } = {}
): Promise<TerminalLaunch | undefined> {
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
      env: { ...termqEnvironment(card), ...globals.values, ...cardEnvironment(card) },
    },
    initCommand:
      options.command ??
      (await sessionCommand(
        card,
        resolveInitCommand(card, autorunEnabled(profile)),
        options.extraSession === true
      )),
    missingSecrets: [...globals.secretKeys, ...cardSecretKeys(card)],
  };
}

/**
 * A second session alongside a running one must not resume it (two processes on
 * one conversation) or replay the card's first prompt.
 */
async function sessionCommand(card: Card, command: string, extraSession: boolean): Promise<string> {
  if (extraSession) {
    return removePrompt(command);
  }
  const vendor = tagValue(card, 'vendor');
  if (!card.autoResumeSession || !vendor || !isYnhRun(command)) {
    return command;
  }
  return resumeCommand(command, await ynh.supportsResume(vendor));
}

let boardCards: () => Card[] = () => [];

/** Where to read the board's cards from, to tell shared session names apart. */
export function useBoard(cards: () => Card[]): void {
  boardCards = cards;
}

/** How long ynh may take to list a session that was just started. */
const STARTING_MS = 15_000;
const startedAt = new Map<string, number>();

function isStarting(card: Card): boolean {
  return launching.has(card.id) || Date.now() - (startedAt.get(card.id) ?? 0) < STARTING_MS;
}

/** The bundle name of the TermQ app each profile talks to. */
function termqApp(profile: string): string {
  return profile === 'debug' ? 'TermQDebug' : 'TermQ';
}

async function findRunning(card: Card): Promise<Running | undefined> {
  if (!isYnhRun(card.initCommand ?? '')) {
    return undefined;
  }
  const sessions = await ynh.locatedSessions();
  return sessions && runningFor(card, sessions, boardCards());
}

/** The terminal in this window whose shell is running one of these sessions. */
async function terminalHolding(running: Running): Promise<vscode.Terminal | undefined> {
  const pids = new Set(running.sessions.flatMap((entry) => entry.pids));
  for (const terminal of vscode.window.terminals) {
    const pid = await terminal.processId;
    if (pid !== undefined && pids.has(pid)) {
      return terminal;
    }
  }
  return undefined;
}

function describeRunning(card: Card, running: Running): { message: string; detail: string } {
  const app = running.sessions.find((entry) => entry.app)?.app;
  const where = app ? ` in ${app}` : '';
  return running.own
    ? { message: `"${card.title}" is already running${where}.`, detail: 'ynh reports its session as live.' }
    : {
        message: `"${card.title}" looks like it is already running${where}.`,
        detail: 'ynh reports an interactive session of this harness in the same folder.',
      };
}

/**
 * Before starting a harness, check it is not already running: a second agent on
 * one worktree is worse than a missed click. When ynh cannot say, go ahead.
 *
 * `clear` means nothing is running, `another` that the user wants a second
 * session, `stop` that the launch should not happen. A session in a terminal of
 * this window is shown instead, unless a new one was asked for.
 */
export async function checkRunning(
  card: Card,
  profile: string,
  registry: TerminalRegistry,
  options: { wantNew?: boolean } = {}
): Promise<'clear' | 'another' | 'stop'> {
  const running = await findRunning(card);
  if (!running) {
    return 'clear';
  }
  if (!options.wantNew) {
    const terminal = running.own ? await terminalHolding(running) : undefined;
    if (terminal) {
      registry.register(card.id, terminal);
      terminal.show();
      return 'stop';
    }
  }
  const focus = 'Show in TermQ';
  const another = 'Start Another Anyway';
  const { message, detail } = describeRunning(card, running);
  const actions = heldBy(running, termqApp(profile)) ? [focus, another] : [another];
  const choice = await vscode.window.showWarningMessage(message, { modal: true, detail }, ...actions);
  if (choice === focus) {
    focusInTermQ(card, profile);
  }
  return choice === another ? 'another' : 'stop';
}

/**
 * "Show in TermQ" as a command. Selecting a card in TermQ starts it when TermQ
 * has no session for it, so say so first if it is running somewhere else.
 */
export async function showInTermQ(card: Card, profile: string): Promise<void> {
  const starting = isStarting(card);
  const running = await findRunning(card);
  if (running ? !heldBy(running, termqApp(profile)) : starting && isYnhRun(card.initCommand ?? '')) {
    const anyway = 'Show in TermQ Anyway';
    const { message, detail } = running
      ? describeRunning(card, running)
      : { message: `"${card.title}" is being started here.`, detail: 'ynh does not list it yet.' };
    const choice = await vscode.window.showWarningMessage(
      message,
      { modal: true, detail: `${detail} Showing the card in TermQ may start another.` },
      anyway
    );
    if (choice !== anyway) {
      return;
    }
  }
  focusInTermQ(card, profile);
}

/**
 * Type the card's init command once the shell has settled.
 *
 * The app waits before typing so the shell has finished starting; the same
 * pause avoids racing a login shell's prompt here.
 */
export function sendInitCommand(card: Card, terminal: vscode.Terminal, initCommand: string): void {
  if (!initCommand) {
    return;
  }
  if (isYnhRun(initCommand)) {
    startedAt.set(card.id, Date.now());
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
/** Cards being launched, so a second click while ynh answers does nothing. */
export const launching = new Set<string>();

export async function openTerminal(
  card: Card,
  profile: string,
  registry: TerminalRegistry,
  options: { forceNew?: boolean } = {}
): Promise<void> {
  const existing = registry.find(card.id);
  if (existing && !options.forceNew) {
    existing.show();
    return;
  }
  await startTerminal(card, profile, registry, {
    wantNew: options.forceNew === true,
    extraSession: existing !== undefined,
  });
}

async function startTerminal(
  card: Card,
  profile: string,
  registry: TerminalRegistry,
  options: { wantNew: boolean; extraSession: boolean; command?: string }
): Promise<void> {
  if (launching.has(card.id)) {
    return;
  }
  // Read before this launch marks itself as starting.
  const justStarted = isStarting(card);
  launching.add(card.id);
  try {
    // A chosen command is what has to be checked, not the card's own.
    const starting = options.command === undefined ? card : { ...card, initCommand: options.command };
    const running = await checkRunning(starting, profile, registry, { wantNew: options.wantNew });
    if (running === 'stop') {
      return;
    }
    let command = options.command;
    if (command !== undefined && hasResume(command)) {
      // A second session must not resume one that is running, or may be: ynh
      // does not list a new one at once, and may not be able to say at all.
      const mayBeOpen =
        running === 'another' ||
        justStarted ||
        (registry.find(card.id) !== undefined && (await ynh.sessions()) === undefined);
      if (mayBeOpen) {
        command = withoutResume(command);
        void vscode.window.showInformationMessage(
          'Starting a new session without resume: the previous one may still be open.'
        );
      }
    }
    const launch = await terminalLaunchFor(card, profile, {
      extraSession: options.extraSession || running === 'another',
      command,
    });
    if (!launch) {
      return;
    }
    const terminal = vscode.window.createTerminal(launch.options);
    registry.register(card.id, terminal);
    terminal.show();
    sendInitCommand(card, terminal, launch.initCommand);
    warnAboutSecrets(launch.missingSecrets);
  } finally {
    launching.delete(card.id);
  }
}

/** Choose a harness and its settings, then start it. The card is not changed. */
export async function launchHarness(card: Card, profile: string, registry: TerminalRegistry): Promise<void> {
  // Template tokens are filled in as for Open, under the same autorun gate.
  const command = await pickLaunch(
    `Launch: ${card.title}`,
    resolveInitCommand(card, autorunEnabled(profile))
  );
  if (!command) {
    return;
  }
  await startTerminal(card, profile, registry, { wantNew: true, extraSession: true, command });
}

/** Start the card's harness with one focus or profile in place of its own. */
export async function launchWith(
  card: Card,
  profile: string,
  registry: TerminalRegistry,
  choice: { focus?: string; profile?: string }
): Promise<void> {
  // ynh takes a moment to list a session, so a second click would not see it.
  if (isStarting(card)) {
    void vscode.window.showInformationMessage(`"${card.title}" is still starting.`);
    return;
  }
  const settings = settingsFrom(resolveInitCommand(card, autorunEnabled(profile)));
  const command = commandFor({ ...settings, focus: undefined, profile: undefined, ...choice }, settings);
  await startTerminal(card, profile, registry, { wantNew: true, extraSession: true, command });
}

/** A bare shell in the card's folder. It is never treated as the card's terminal. */
export async function newTerminalHere(card: Card, profile: string): Promise<void> {
  const launch = await terminalLaunchFor(card, profile, { command: '' });
  if (!launch) {
    return;
  }
  vscode.window
    .createTerminal({
      ...launch.options,
      name: `${card.title} (shell)`,
      env: { ...launch.options.env, [BESIDE_VARIABLE]: '1' },
    })
    .show();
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

function focusInTermQ(card: Card, profile: string): void {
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
