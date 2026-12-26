import * as path from 'path';

/** A detached worktree has no branch, so name it by commit and folder. */
export function worktreeLabel(worktree: { branch?: string | null; commitHash: string; path: string }): string {
  return worktree.branch || `detached @ ${worktree.commitHash.slice(0, 7)} (${path.basename(worktree.path)})`;
}
