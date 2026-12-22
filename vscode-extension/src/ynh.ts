/** Runs ynh's documented commands. Both are optional: failure reads as "unknown". */
import { execFile } from 'child_process';
import * as fs from 'fs';
import * as os from 'os';
import * as path from 'path';
import { parseSessions, type Session } from './presence';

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
