/** How a card's folder relates to the folders this window has open. No editor imports. */
import * as fs from 'fs';
import * as path from 'path';

function realPath(value: string): string {
  try {
    return fs.realpathSync(value);
  } catch {
    return path.resolve(value);
  }
}

/** Whether `folder` is one of `open`, or inside one. */
export function isOpenHere(folder: string | undefined, open: string[]): boolean {
  if (!folder?.trim()) {
    return false;
  }
  const wanted = realPath(folder.trim());
  return open.some((root) => {
    const relative = path.relative(realPath(root), wanted);
    return relative === '' || (!relative.startsWith('..') && !path.isAbsolute(relative));
  });
}

export interface Change {
  path: string;
  /** Path at HEAD, which differs for a rename; absent for a new file. */
  from?: string;
}

/** `git status --porcelain=v1 -z`. */
export function parseStatus(output: string): Change[] {
  const fields = output.split('\0');
  const changes: Change[] = [];
  for (let i = 0; i < fields.length; i += 1) {
    if (fields[i].length < 4) {
      continue;
    }
    const code = fields[i].slice(0, 2);
    const file = fields[i].slice(3);
    // A rename or copy is followed by the path it came from.
    const source = /[RC]/.test(code) ? fields[(i += 1)] : undefined;
    const added = code === '??' || code.includes('A');
    changes.push({ path: file, from: added ? undefined : (source ?? file) });
  }
  return changes;
}
