/** Runs ynh's documented commands. Both are optional: failure reads as "unknown". */
import { execFile } from 'child_process';
import * as fs from 'fs';
import * as os from 'os';
import * as path from 'path';
import { parseSessions, type Session } from './presence';
import { locate, parseArguments, parseProcessTable, type LocatedSession } from './running';
import { isPlainName, parseChoices, parseHarnesses, type Harness, type HarnessChoices } from './launch';

// Fixed locations, never a setting: a workspace must not choose what runs.
const DIRECTORIES = [path.join(os.homedir(), '.ynh', 'bin'), '/opt/homebrew/bin', '/usr/local/bin'];

function isExecutable(file: string): boolean {
  try {
    fs.accessSync(file, fs.constants.X_OK);
    return true;
  } catch {
    return false;
  }
}

function run(args: string[]): Promise<string | undefined> {
  const ynh = DIRECTORIES.map((dir) => path.join(dir, 'ynh')).find(isExecutable);
  if (!ynh) {
    return Promise.resolve(undefined);
  }
  // An editor started from the Dock has a short PATH.
  const env = { ...process.env, PATH: [...DIRECTORIES, process.env.PATH ?? ''].join(':') };
  return new Promise((resolve) => {
    execFile(ynh, args, { env, timeout: 5000, cwd: os.homedir() }, (error, stdout) =>
      resolve(error ? undefined : stdout)
    );
  });
}

export async function sessions(): Promise<Session[] | undefined> {
  const output = await run(['ps', '--format', 'json']);
  return output === undefined ? undefined : parseSessions(output);
}

function processList(args: string[]): Promise<string> {
  return new Promise((resolve) => {
    execFile('/bin/ps', args, { timeout: 5000, maxBuffer: 8 * 1024 * 1024 }, (error, stdout) =>
      resolve(error ? '' : stdout)
    );
  });
}

/**
 * The running interactive sessions, each with the session name and app read
 * from the process list where possible. Never log these: arguments hold prompts.
 */
export async function locatedSessions(): Promise<LocatedSession[] | undefined> {
  const found = await sessions();
  if (!found) {
    return undefined;
  }
  const wrappers = found.flatMap((session) => (session.wrapper_pid ? [session.wrapper_pid] : []));
  const [table, args] = await Promise.all([
    processList(['-axo', 'pid=,ppid=,comm=']),
    wrappers.length > 0 ? processList(['-ww', '-o', 'pid=,args=', '-p', wrappers.join(',')]) : '',
  ]);
  return locate(found, parseProcessTable(table), parseArguments(args));
}

/** A harness's focuses and profiles; empty when ynh cannot say. */
export async function harnessChoices(harness: string): Promise<HarnessChoices> {
  return parseChoices((await run(['info', harness, '--format', 'json'])) ?? '');
}

export async function harnesses(): Promise<Harness[]> {
  return parseHarnesses((await run(['ls', '--format', 'json'])) ?? '');
}

/** The vendors whose CLI is installed, and whether each can resume. */
export async function vendors(): Promise<Array<{ name: string; resume: boolean }>> {
  try {
    const rows = JSON.parse((await run(['vendors', '--format', 'json'])) ?? '[]') as Array<{
      name?: unknown;
      available?: boolean;
      supports_resume?: boolean;
    }>;
    return rows.flatMap((v) =>
      isPlainName(v.name) && v.available !== false
        ? [{ name: v.name, resume: v.supports_resume === true }]
        : []
    );
  } catch {
    return [];
  }
}

/** Where a harness lives, and whether that is the copy to edit. */
export async function harnessSource(harness: string): Promise<{ path: string; local: boolean } | undefined> {
  try {
    const found = JSON.parse((await run(['info', harness, '--format', 'json'])) ?? '').harness;
    return typeof found?.path === 'string'
      ? { path: found.path, local: found.installed_from?.source_type === 'local' }
      : undefined;
  } catch {
    return undefined;
  }
}

/** `supports_resume` for a vendor; absent means false, as in the app. */
export async function supportsResume(vendor: string): Promise<boolean> {
  const output = await run(['vendors', '--format', 'json']);
  try {
    const vendors = JSON.parse(output ?? '[]') as Array<{ name?: string; supports_resume?: boolean }>;
    return vendors.some((v) => v.name === vendor && v.supports_resume === true);
  } catch {
    return false;
  }
}
