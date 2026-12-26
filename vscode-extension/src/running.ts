/**
 * Which running session is a card's, and which app holds it. No editor imports.
 *
 * `ynh ps` does not report the session name yet (eyelock/ynh#1281), so it is
 * read from the `ynh run` wrapper's arguments. That is not a ynh interface:
 * everything here treats a failed read as "unknown".
 */
import { isHarnessRunning, isInteractive, type Session } from './presence';
import { isYnhRun } from './resume';
import type { Card } from './types';

export interface ProcessRow {
  pid: number;
  ppid: number;
  /** Path of the executable. */
  comm: string;
}

export interface LocatedSession {
  session: Session;
  name?: string;
  /** The app bundle the session runs under, when it runs under one. */
  app?: string;
  /** The wrapper and its parents, to match against a terminal's shell. */
  pids: number[];
}

/**
 * The `--session-name` of a command. Read by pattern, not by splitting words:
 * `ps` drops quoting, so an apostrophe in `--instructions` would swallow the
 * rest. Undefined when the command seems to name two, since either may be prose.
 */
export function sessionNameArgument(command: string): string | undefined {
  const found = [...command.matchAll(/(?:^|\s)--session-name(?:=|\s+)["']?([^\s"']+)/g)];
  const names = new Set(found.map((match) => match[1]));
  return names.size === 1 ? [...names][0] : undefined;
}

/** Rows of `ps -axo pid=,ppid=,comm=`. */
export function parseProcessTable(output: string): Map<number, ProcessRow> {
  const table = new Map<number, ProcessRow>();
  for (const line of output.split('\n')) {
    const match = /^\s*(\d+)\s+(\d+)\s+(.+)$/.exec(line);
    if (match) {
      table.set(Number(match[1]), { pid: Number(match[1]), ppid: Number(match[2]), comm: match[3].trim() });
    }
  }
  return table;
}

/** Rows of `ps -o pid=,args=`. */
export function parseArguments(output: string): Map<number, string> {
  const result = new Map<number, string>();
  for (const line of output.split('\n')) {
    const match = /^\s*(\d+)\s+(.+)$/.exec(line);
    if (match) {
      result.set(Number(match[1]), match[2]);
    }
  }
  return result;
}

export function locate(
  sessions: Session[],
  table: Map<number, ProcessRow>,
  args: Map<number, string>
): LocatedSession[] {
  return sessions.filter(isInteractive).map((session) => {
    const pids: number[] = [];
    let app: string | undefined;
    let pid = session.wrapper_pid;
    while (pid !== undefined && pid > 1 && !pids.includes(pid)) {
      pids.push(pid);
      const row = table.get(pid);
      // The outermost bundle: VS Code's helpers are bundles inside its own.
      app ??= row && /\/([^/]+)\.app\/Contents\//.exec(row.comm)?.[1];
      pid = row?.ppid;
    }
    const command = session.wrapper_pid === undefined ? undefined : args.get(session.wrapper_pid);
    const name = session.session_name || (command ? sessionNameArgument(command) : undefined);
    return { session, name, app, pids };
  });
}

export interface Running {
  /** Sessions that stand in the way of starting this card. */
  sessions: LocatedSession[];
  /** True when they are known to be this card's own, not just the same harness and folder. */
  own: boolean;
}

/**
 * `cards` is the board: duplicating a card in TermQ copies its session name, and
 * a shared name does not say whose session it is.
 */
export function runningFor(card: Card, located: LocatedSession[], cards: Card[]): Running | undefined {
  const command = card.initCommand ?? '';
  if (!isYnhRun(command)) {
    return undefined;
  }
  const name = sessionNameArgument(command);
  const named = name ? located.filter((entry) => entry.name === name) : [];
  const shared = cards.some(
    (other) => other.id !== card.id && sessionNameArgument(other.initCommand ?? '') === name
  );
  if (named.length > 0 && !shared) {
    return { sessions: named, own: true };
  }
  const same = located.filter(
    (entry) => named.includes(entry) || isHarnessRunning(card, [entry.session])
  );
  return same.length > 0 ? { sessions: same, own: false } : undefined;
}

/**
 * Selecting a card in TermQ starts it when TermQ holds no session for it, so
 * that is only safe when TermQ is known to hold this card's session.
 */
export function heldBy(running: Running, app: string): boolean {
  return running.own && running.sessions.some((entry) => entry.app === app);
}
