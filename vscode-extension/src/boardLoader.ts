import * as fs from 'fs';
import * as os from 'os';
import * as path from 'path';
import type { Board } from './types';

export const BOARD_FILENAME = 'board.json';

/** Data directory names from `AppProfile` in Sources/TermQShared/AppProfile.swift. */
const PROFILE_DIRECTORY_NAMES: Record<string, string> = {
  production: 'TermQ',
  debug: 'TermQ-Debug',
};

export type LoadResult =
  | { status: 'ok'; board: Board; path: string }
  | { status: 'missing'; path: string }
  | { status: 'error'; path: string; message: string };

/**
 * Resolve the TermQ data directory.
 *
 * `override` wins when set, mirroring `BoardLoader.getDataDirectoryPath`'s
 * `customDirectory` parameter. Otherwise the profile picks the directory —
 * a debug build of TermQ writes somewhere else entirely, and pointing at the
 * wrong one silently shows a stale board.
 */
export function resolveDataDirectory(profile: string, override: string): string {
  const trimmed = override.trim();
  if (trimmed.length > 0) {
    return trimmed.startsWith('~') ? path.join(os.homedir(), trimmed.slice(1)) : trimmed;
  }
  const directoryName = PROFILE_DIRECTORY_NAMES[profile] ?? PROFILE_DIRECTORY_NAMES.production;
  return path.join(os.homedir(), 'Library', 'Application Support', directoryName);
}

export function boardPath(dataDirectory: string): string {
  return path.join(dataDirectory, BOARD_FILENAME);
}

/**
 * Read and parse the board.
 *
 * No locking, no retry, and none is needed: every TermQ write goes through
 * `Data.write(options: .atomic)`, so a reader either sees the whole previous
 * file or the whole new one. A parse failure here means real corruption, not a
 * race, so it is surfaced rather than swallowed.
 */
export function loadBoard(dataDirectory: string): LoadResult {
  const file = boardPath(dataDirectory);
  let raw: string;
  try {
    raw = fs.readFileSync(file, 'utf8');
  } catch (error) {
    const code = (error as NodeJS.ErrnoException).code;
    if (code === 'ENOENT') {
      return { status: 'missing', path: file };
    }
    return { status: 'error', path: file, message: (error as Error).message };
  }

  try {
    return { status: 'ok', board: JSON.parse(raw) as Board, path: file };
  } catch (error) {
    return { status: 'error', path: file, message: `Could not parse board.json — ${(error as Error).message}` };
  }
}
