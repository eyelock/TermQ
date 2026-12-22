/** A card's uncommitted changes, in VS Code's multi-file diff editor. */
import { execFile } from 'child_process';
import * as fs from 'fs';
import * as path from 'path';
import * as vscode from 'vscode';
import { parseStatus } from './folders';
import type { Card } from './types';

const SCHEME = 'termq-head';
const MAX_FILES = 200;

// The folder need not be open or trusted here, so reading it must not run what
// its repository configures: fsmonitor, hooks, and (below) content filters.
const SAFE = ['--no-optional-locks', '-c', 'core.fsmonitor=false', '-c', 'core.hooksPath=/dev/null'];

function git(directory: string, args: string[], config: string[] = []): Promise<string | undefined> {
  return new Promise((resolve) => {
    execFile(
      'git',
      ['-C', directory, ...SAFE, ...config, ...args],
      { timeout: 10_000, maxBuffer: 16 * 1024 * 1024 },
      (error, stdout) => resolve(error ? undefined : stdout)
    );
  });
}

/** Turn off the filters the repository defines; the user's global ones (LFS) stay. */
async function withoutLocalFilters(root: string): Promise<string[]> {
  const listed = (await git(root, ['config', '--list', '--show-scope', '--name-only'])) ?? '';
  return listed.split('\n').flatMap((line) => {
    const match = /^(?:local|worktree)\t(filter\..+)\.(?:clean|process)$/.exec(line);
    return match
      ? ['-c', `${match[1]}.clean=`, '-c', `${match[1]}.process=`, '-c', `${match[1]}.required=false`]
      : [];
  });
}

/** The committed side of a diff; empty when the file is not in HEAD. */
export function registerHeadContent(): vscode.Disposable {
  return vscode.workspace.registerTextDocumentContentProvider(SCHEME, {
    async provideTextDocumentContent(uri) {
      const { root, file } = JSON.parse(uri.query) as { root: string; file?: string };
      return file ? ((await git(root, ['show', `HEAD:${file}`])) ?? '') : '';
    },
  });
}

function isDirectory(file: string): boolean {
  try {
    return fs.statSync(file).isDirectory();
  } catch {
    return false;
  }
}

export async function showChanges(card: Card): Promise<void> {
  const directory = card.workingDirectory?.trim();
  const root = directory && (await git(directory, ['rev-parse', '--show-toplevel']))?.trim();
  if (!root) {
    void vscode.window.showWarningMessage(`"${card.title}" is not in a git repository.`);
    return;
  }
  const output = await git(
    root,
    ['status', '--porcelain=v1', '-z', '--untracked-files=all', '--ignore-submodules=all'],
    await withoutLocalFilters(root)
  );
  if (output === undefined) {
    void vscode.window.showErrorMessage(`git status failed for "${card.title}".`);
    return;
  }
  // A nested repository is listed as a directory, which cannot be diffed.
  const changes = parseStatus(output).filter(
    (change) => !change.path.endsWith('/') && !isDirectory(path.join(root, change.path))
  );
  if (changes.length === 0) {
    void vscode.window.showInformationMessage(`"${card.title}" has no uncommitted changes.`);
    return;
  }
  const head = (file: string, from?: string) =>
    vscode.Uri.from({ scheme: SCHEME, path: path.join(root, file), query: JSON.stringify({ root, file: from }) });
  const resources = changes.slice(0, MAX_FILES).map((change) => {
    const current = vscode.Uri.file(path.join(root, change.path));
    return [
      current,
      head(change.path, change.from),
      // A conflict's status does not say which side is on disk, so look.
      fs.existsSync(current.fsPath) ? current : head(change.path),
    ];
  });
  if (changes.length > MAX_FILES) {
    void vscode.window.showInformationMessage(`Showing ${MAX_FILES} of ${changes.length} changed files.`);
  }
  await vscode.commands.executeCommand('vscode.changes', `${card.title}: changes`, resources);
}
