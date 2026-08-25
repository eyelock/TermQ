import * as vscode from 'vscode';
import { mcpServerPath } from './appPaths';

/**
 * Offers TermQ's bundled MCP server to the editor's chat features, so Copilot
 * can read and drive the board without anyone hand-writing an mcp.json.
 *
 * The server is the same `termqmcp` binary the app ships, and it works whether
 * or not TermQ is running: with the app up it drives the GUI over `termq://`
 * URLs, and with it closed it writes `board.json` directly.
 */
export class TermQMcpProvider implements vscode.McpServerDefinitionProvider {
  private readonly changed = new vscode.EventEmitter<void>();
  readonly onDidChangeMcpServerDefinitions = this.changed.event;

  constructor(
    private readonly profile: () => string,
    private readonly appOverride: () => string
  ) {}

  /** Re-publish after a settings change, since the profile picks the binary. */
  refresh(): void {
    this.changed.fire();
  }

  provideMcpServerDefinitions(): vscode.McpServerDefinition[] {
    const serverPath = mcpServerPath(this.profile(), this.appOverride());
    if (!serverPath) {
      return [];
    }
    const label = this.profile() === 'debug' ? 'TermQ (Debug)' : 'TermQ';
    return [new vscode.McpStdioServerDefinition(label, serverPath, [], {})];
  }

  dispose(): void {
    this.changed.dispose();
  }
}
