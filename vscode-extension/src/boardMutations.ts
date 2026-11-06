import * as vscode from 'vscode';
import { mcpServerPath } from './appPaths';
import { McpClient } from './mcpClient';
import type { Card } from './types';

/** TermQ matches column names case-insensitively; mirror that when verifying. */
function sameColumn(a: string, b: string): boolean {
  return a.toLowerCase() === b.toLowerCase();
}

/**
 * Board changes that go through TermQ rather than editing `board.json` directly.
 *
 * The MCP `move` tool decides for itself whether to drive the running app over
 * `termq://` or write the board headless, so this works either way — and the app
 * stays authoritative instead of two writers racing over the same file.
 */
export class BoardMutations {
  constructor(
    private readonly profile: () => string,
    private readonly appOverride: () => string
  ) {}

  /**
   * Move cards into a column, named as TermQ names it.
   *
   * Returns how many actually moved; cards already in the target are skipped
   * rather than sent as no-op writes.
   */
  async moveCards(cards: Card[], column: string, targetColumnId: string): Promise<number> {
    const moving = cards.filter((card) => card.columnId !== targetColumnId);
    if (moving.length === 0) {
      return 0;
    }

    const serverPath = mcpServerPath(this.profile(), this.appOverride());
    if (!serverPath) {
      void vscode.window.showErrorMessage(
        'Could not find the TermQ MCP server. Set termq.appPath if TermQ is installed somewhere unusual.'
      );
      return 0;
    }

    const client = new McpClient(serverPath);
    // Kept outside the progress closure so a failure partway through a
    // multi-card move still reports the cards that did move.
    let moved = 0;
    try {
      return await vscode.window.withProgress(
        {
          location: vscode.ProgressLocation.Window,
          title: moving.length === 1 ? `Moving to ${column}…` : `Moving ${moving.length} cards to ${column}…`,
        },
        async () => {
          const refused: string[] = [];
          for (const card of moving) {
            // Identify by UUID: titles are not unique on a real board.
            const result = (await client.callTool('move', { identifier: card.id, column })) as {
              column?: string;
            };
            // The server is whichever one the installed app bundles. Since
            // TermQ 0.13 it confirms GUI-routed moves against board.json and
            // throws on an unknown column, so this branch should not be reached.
            // Older servers report success even when the app silently dropped
            // the move, and only the returned column is truthful — so compare
            // rather than assume, for their sake.
            if (typeof result?.column === 'string' && !sameColumn(result.column, column)) {
              refused.push(card.title);
              continue;
            }
            moved += 1;
          }
          if (refused.length > 0) {
            void vscode.window.showWarningMessage(
              `TermQ did not move ${refused.join(', ')} to "${column}". The column may have been renamed — refresh and try again.`
            );
          }
          return moved;
        }
      );
    } catch (error) {
      void vscode.window.showErrorMessage(`TermQ: ${(error as Error).message}`);
      return moved;
    } finally {
      client.dispose();
    }
  }
}
