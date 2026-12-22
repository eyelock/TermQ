import * as vscode from 'vscode';
import { McpClient } from './mcpClient';
import { mcpServerPath } from './appPaths';
import { rememberReveal, revealWhenAdded } from './explorerReveal';
import { worktreeLabel } from './worktreeLabel';

export interface Repo {
  id: string;
  name: string;
  path: string;
  worktreeBasePath?: string;
}

export interface Worktree {
  /** null for a detached HEAD. */
  branch: string | null;
  commitHash: string;
  isLocked: boolean;
  isMainWorktree: boolean;
  path: string;
  repoId: string;
  repoName: string;
}

interface StackBranch {
  name: string;
  parent?: string;
  children?: string[];
  isCurrent?: boolean;
  needsRestack?: boolean;
  changeRequest?: { id?: string; status?: string; url?: string };
  push?: { ahead?: number; behind?: number; needsPush?: boolean };
}

interface StackStatus {
  available?: boolean;
  initialized?: boolean;
  provider?: string;
  graph?: { branches?: StackBranch[] };
}

/**
 * Runs TermQ's MCP tools on demand.
 *
 * Worktree and stack operations have no `termqcli` subcommands, so MCP is the
 * only route. A client is created per command and disposed after, rather than
 * holding a server process open for the session.
 */
export class RepoCommands {
  constructor(
    private readonly profile: () => string,
    private readonly appOverride: () => string,
    private readonly output: vscode.OutputChannel,
    private readonly state: vscode.Memento
  ) {}

  private async withClient<T>(run: (client: McpClient) => Promise<T>): Promise<T | undefined> {
    const serverPath = mcpServerPath(this.profile(), this.appOverride());
    if (!serverPath) {
      void vscode.window.showErrorMessage(
        'Could not find the TermQ MCP server. Set termq.appPath if TermQ is installed somewhere unusual.'
      );
      return undefined;
    }
    const client = new McpClient(serverPath);
    try {
      return await run(client);
    } catch (error) {
      void vscode.window.showErrorMessage(`TermQ: ${(error as Error).message}`);
      return undefined;
    } finally {
      client.dispose();
    }
  }

  private async pickRepo(client: McpClient, title: string): Promise<Repo | undefined> {
    const repos = (await client.readResource('termq://repos')) as Repo[];
    if (!Array.isArray(repos) || repos.length === 0) {
      void vscode.window.showInformationMessage('No repositories are registered with TermQ.');
      return undefined;
    }
    const picked = await vscode.window.showQuickPick(
      repos.map((repo) => ({ label: repo.name, detail: repo.path, repo })),
      { title, placeHolder: 'Repository' }
    );
    return picked?.repo;
  }

  /**
   * Choose a worktree, defaulting to the open folder when it is one of them —
   * usually the worktree you mean is the one you are looking at.
   */
  private async pickWorktree(
    client: McpClient,
    repo: Repo,
    title: string,
    options: { includeMain: boolean; branchOnly?: boolean }
  ): Promise<Worktree | undefined> {
    const all = (await client.readResource('termq://worktrees')) as Worktree[];
    const worktrees = all.filter(
      (worktree) =>
        worktree.repoId === repo.id &&
        (options.includeMain || !worktree.isMainWorktree) &&
        (!options.branchOnly || Boolean(worktree.branch))
    );
    if (worktrees.length === 0) {
      void vscode.window.showInformationMessage(`No matching worktrees in ${repo.name}.`);
      return undefined;
    }

    const openPaths = new Set((vscode.workspace.workspaceFolders ?? []).map((f) => f.uri.fsPath));
    const ordered = [
      ...worktrees.filter((w) => openPaths.has(w.path)),
      ...worktrees.filter((w) => !openPaths.has(w.path)),
    ];

    const picked = await vscode.window.showQuickPick(
      ordered.map((worktree) => ({
        label: worktreeLabel(worktree),
        description: [
          worktree.isMainWorktree ? 'main worktree' : undefined,
          worktree.isLocked ? 'locked' : undefined,
          openPaths.has(worktree.path) ? '$(window) open here' : undefined,
        ]
          .filter(Boolean)
          .join('  '),
        detail: worktree.path,
        worktree,
      })),
      { title, placeHolder: 'Worktree', matchOnDetail: true }
    );
    return picked?.worktree;
  }

  async createWorktree(): Promise<void> {
    await this.withClient(async (client) => {
      const repo = await this.pickRepo(client, 'TermQ: Create Worktree');
      if (!repo) {
        return;
      }
      const branch = await vscode.window.showInputBox({
        title: `New worktree in ${repo.name}`,
        prompt: 'Branch to check out',
        placeHolder: 'feat-my-change',
        validateInput: (value) => (value.trim() ? undefined : 'Enter a branch name'),
      });
      if (!branch) {
        return;
      }
      const createBranch = await vscode.window.showQuickPick(
        [
          { label: 'Create the branch if it does not exist', value: true },
          { label: 'Only use an existing branch', value: false },
        ],
        { title: `Branch "${branch.trim()}"` }
      );
      if (!createBranch) {
        return;
      }

      const result = (await vscode.window.withProgress(
        { location: vscode.ProgressLocation.Notification, title: `Creating worktree ${branch.trim()}…` },
        () =>
          client.callSlowTool('create_worktree', {
            repoId: repo.id,
            branch: branch.trim(),
            createBranch: createBranch.value,
          })
      )) as { path?: string };

      const created = typeof result?.path === 'string' ? result.path : undefined;
      if (!created) {
        this.report('create_worktree', result);
        return;
      }
      const open = await vscode.window.showInformationMessage(
        `Created ${created}`,
        'Add to Workspace'
      );
      if (open === 'Add to Workspace') {
        const uri = vscode.Uri.file(created);
        const folders = vscode.workspace.workspaceFolders ?? [];
        // Same restart hazard as the sidebar's folder action: record the intent
        // before adding, so the Explorer still lands on the new worktree.
        await rememberReveal(this.state, uri.fsPath);
        revealWhenAdded(this.state, uri);
        vscode.workspace.updateWorkspaceFolders(folders.length, null, { uri });
      }
    });
  }

  async removeWorktree(): Promise<void> {
    await this.withClient(async (client) => {
      const repo = await this.pickRepo(client, 'TermQ: Remove Worktree');
      if (!repo) {
        return;
      }
      // The main worktree cannot be removed, so it is not offered.
      const worktree = await this.pickWorktree(client, repo, 'Remove which worktree?', {
        includeMain: false,
      });
      if (!worktree) {
        return;
      }

      // Deleting a worktree discards anything uncommitted in it — always ask.
      const confirmed = await vscode.window.showWarningMessage(
        `Remove the worktree at ${worktree.path}?`,
        { modal: true, detail: 'The branch itself is kept. Uncommitted changes would be lost.' },
        'Remove',
        'Remove (force)'
      );
      if (!confirmed) {
        return;
      }

      const result = await vscode.window.withProgress(
        { location: vscode.ProgressLocation.Notification, title: `Removing ${worktreeLabel(worktree)}…` },
        () =>
          client.callSlowTool('remove_worktree', {
            repoId: repo.id,
            path: worktree.path,
            force: confirmed === 'Remove (force)',
          })
      );
      this.report('remove_worktree', result);
    });
  }

  async stackStatus(): Promise<void> {
    await this.withClient(async (client) => {
      const repo = await this.pickRepo(client, 'TermQ: Stack Status');
      if (!repo) {
        return;
      }
      const status = (await client.callTool('stack_status', { repoId: repo.id })) as StackStatus;

      // Neither of these is an error — say so plainly rather than as a failure.
      if (status.available === false) {
        void vscode.window.showInformationMessage(
          `No stacked-PR provider is installed for ${repo.name}.`
        );
        return;
      }
      if (status.initialized === false) {
        void vscode.window.showInformationMessage(`${repo.name} has no stack yet.`);
        return;
      }

      this.output.clear();
      this.output.appendLine(`${repo.name} — stack via ${status.provider ?? 'unknown provider'}`);
      this.output.appendLine('');
      for (const branch of status.graph?.branches ?? []) {
        const marks = [
          branch.isCurrent ? 'current' : undefined,
          branch.needsRestack ? 'needs restack' : undefined,
          branch.push?.needsPush ? 'needs push' : undefined,
          branch.changeRequest?.id ? `PR #${branch.changeRequest.id} (${branch.changeRequest.status})` : undefined,
        ].filter(Boolean);
        this.output.appendLine(
          `${branch.parent ? `  ${branch.parent} → ` : '  '}${branch.name}${marks.length ? `   [${marks.join(', ')}]` : ''}`
        );
      }
      this.output.show(true);
    });
  }

  async stackSubmit(): Promise<void> {
    await this.withClient(async (client) => {
      const repo = await this.pickRepo(client, 'TermQ: Submit Stack');
      if (!repo) {
        return;
      }
      const worktree = await this.pickWorktree(client, repo, 'Submit which stack?', {
        includeMain: true,
        branchOnly: true,
      });
      if (!worktree) {
        return;
      }
      const mode = await vscode.window.showQuickPick(
        [
          { label: 'Create and update change requests', draft: false, updateOnly: false },
          { label: 'Create as drafts', draft: true, updateOnly: false },
          { label: 'Only update existing change requests', draft: false, updateOnly: true },
        ],
        { title: `Submit ${worktree.branch}` }
      );
      if (!mode) {
        return;
      }

      // Submitting pushes branches and opens or updates pull requests — visible
      // to everyone on the repo, so confirm before it leaves the machine.
      const confirmed = await vscode.window.showWarningMessage(
        `Submit the stack at ${worktree.branch}?`,
        { modal: true, detail: 'This pushes branches and creates or updates pull requests.' },
        'Submit'
      );
      if (confirmed !== 'Submit') {
        return;
      }

      const result = await vscode.window.withProgress(
        { location: vscode.ProgressLocation.Notification, title: `Submitting ${worktree.branch}…` },
        () =>
          client.callSlowTool('stack_submit', {
            repoId: repo.id,
            worktreePath: worktree.path,
            draft: mode.draft,
            updateOnly: mode.updateOnly,
          })
      );
      this.report('stack_submit', result);
    });
  }

  async stackRestack(): Promise<void> {
    await this.withClient(async (client) => {
      const repo = await this.pickRepo(client, 'TermQ: Restack');
      if (!repo) {
        return;
      }
      const worktree = await this.pickWorktree(client, repo, 'Restack which stack?', {
        includeMain: true,
        branchOnly: true,
      });
      if (!worktree) {
        return;
      }
      const result = (await vscode.window.withProgress(
        { location: vscode.ProgressLocation.Notification, title: `Restacking ${worktree.branch}…` },
        () => client.callSlowTool('stack_restack', { repoId: repo.id, worktreePath: worktree.path })
      )) as { paused?: boolean; conflictedFiles?: string[] };

      // A paused restack is a normal outcome, not a failure: conflicts need
      // resolving in the worktree before the backend can continue.
      if (result?.paused) {
        const files = result.conflictedFiles ?? [];
        void vscode.window.showWarningMessage(
          `Restack paused on ${files.length} conflicted file(s). Resolve them in ${worktree.path}, then continue in TermQ or with the backend CLI.`
        );
        this.report('stack_restack', result);
        return;
      }
      void vscode.window.showInformationMessage(`Restacked ${worktree.branch}.`);
    });
  }

  async stackCreateBranch(): Promise<void> {
    await this.withClient(async (client) => {
      const repo = await this.pickRepo(client, 'TermQ: Create Stacked Branch');
      if (!repo) {
        return;
      }
      const worktree = await this.pickWorktree(client, repo, 'Work in which worktree?', {
        includeMain: true,
        branchOnly: true,
      });
      if (!worktree) {
        return;
      }

      const status = (await client.callTool('stack_status', { repoId: repo.id })) as StackStatus;
      const branches = status.graph?.branches ?? [];
      if (branches.length === 0) {
        void vscode.window.showInformationMessage(`${repo.name} has no stack to extend.`);
        return;
      }
      const target = await vscode.window.showQuickPick(
        branches.map((branch) => ({
          label: branch.name,
          description: branch.isCurrent ? 'current' : undefined,
        })),
        { title: 'Stack the new branch on…', placeHolder: 'Parent branch' }
      );
      if (!target) {
        return;
      }
      const name = await vscode.window.showInputBox({
        title: `New branch stacked on ${target.label}`,
        prompt: 'Branch name',
        validateInput: (value) => (value.trim() ? undefined : 'Enter a branch name'),
      });
      if (!name) {
        return;
      }

      const result = await vscode.window.withProgress(
        { location: vscode.ProgressLocation.Notification, title: `Creating ${name.trim()}…` },
        () =>
          client.callSlowTool('stack_create_branch', {
            repoId: repo.id,
            worktreePath: worktree.path,
            name: name.trim(),
            target: target.label,
          })
      );
      this.report('stack_create_branch', result);
    });
  }

  /** Show a tool's raw result when there is nothing better to say about it. */
  private report(tool: string, result: unknown): void {
    this.output.appendLine(`${tool}: ${JSON.stringify(result, null, 2)}`);
    this.output.show(true);
  }
}
