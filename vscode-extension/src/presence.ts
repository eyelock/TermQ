/**
 * Whether a card's harness is already running, from `ynh ps --format json`.
 * Follows `YnhPresence` in Sources/TermQShared. No editor imports.
 */
import * as fs from 'fs';
import * as path from 'path';
import { harnessArgument, isYnhRun } from './resume';
import type { Card } from './types';

export interface Session {
  address: string;
  harness: string;
  mode: string;
  status: string;
  cwd: string;
  source?: string;
  wrapper_pid?: number;
  /** Not reported yet: eyelock/ynh#1281. */
  session_name?: string;
}

/** `local--x`, `local/x`, `github.com/org/repo/x` and `x` are all `x`. */
export function harnessName(harness: string): string {
  const last = harness.split('/').pop() ?? harness;
  return last.split('--').pop() || harness;
}

/** Undefined when the output is not a session list. Unknown fields are ignored. */
export function parseSessions(json: string): Session[] | undefined {
  let value: unknown;
  try {
    value = JSON.parse(json);
  } catch {
    return undefined;
  }
  const rows = Array.isArray(value) ? value : (value as { sessions?: unknown } | null)?.sessions;
  if (!Array.isArray(rows)) {
    return undefined;
  }
  return rows.filter(
    (row): row is Session => typeof row?.address === 'string' && typeof row?.cwd === 'string'
  );
}

function realPath(value: string): string {
  try {
    return fs.realpathSync(value);
  } catch {
    return path.resolve(value);
  }
}

/** A session a person could be typing into, as opposed to a delegate or endpoint. */
export function isInteractive(session: Session): boolean {
  return (
    session.mode === 'interactive' &&
    (session.status === 'live' || session.status === 'orphaned') &&
    session.source !== 'endpoint' &&
    !session.address.startsWith('a2a:')
  );
}

/**
 * Whether an interactive session of the card's harness is running in its folder.
 * ynh does not report which card started a session, so two cards on one folder
 * and harness cannot be told apart.
 */
export function isHarnessRunning(card: Card, sessions: Session[]): boolean {
  const command = card.initCommand ?? '';
  const folder = card.workingDirectory?.trim();
  if (!folder || !isYnhRun(command)) {
    return false;
  }
  // A command that names no harness runs the folder's own, so any session there counts.
  const named = harnessArgument(command);
  const wanted = realPath(folder);
  return sessions.some(
    (session) =>
      isInteractive(session) &&
      (named === undefined || harnessName(session.harness ?? '') === harnessName(named)) &&
      realPath(session.cwd) === wanted
  );
}
