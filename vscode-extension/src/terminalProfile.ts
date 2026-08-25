import * as vscode from 'vscode';
import type { BoardTreeProvider } from './boardTree';
import { pickCard, type RecentCards } from './cardPicker';
import { sendInitCommand, terminalLaunchFor, warnAboutSecrets } from './cardActions';

/**
 * Puts TermQ in the terminal panel's `+` dropdown.
 *
 * `contributes.terminalProfiles` declares a fixed set of profile ids, so there
 * cannot be one profile per card. A single profile that asks which card to use
 * gets the same result and stays correct as the board changes.
 */
export class CardTerminalProfileProvider implements vscode.TerminalProfileProvider, vscode.Disposable {
  /**
   * Init commands awaiting their terminal, keyed by terminal name.
   *
   * A profile provider returns options and lets the editor create the terminal,
   * so there is no handle to type into at that point. Catching the open event
   * is the only way to run the card's init command for a profile-launched
   * terminal.
   */
  private readonly awaitingInit = new Map<string, string>();
  private readonly subscription: vscode.Disposable;

  constructor(
    private readonly provider: BoardTreeProvider,
    private readonly recent: RecentCards,
    private readonly profileName: () => string
  ) {
    this.subscription = vscode.window.onDidOpenTerminal((terminal) => {
      const initCommand = this.awaitingInit.get(terminal.name);
      if (initCommand === undefined) {
        return;
      }
      this.awaitingInit.delete(terminal.name);
      sendInitCommand(terminal, initCommand);
    });
  }

  async provideTerminalProfile(
    token: vscode.CancellationToken
  ): Promise<vscode.TerminalProfile | undefined> {
    const card = await pickCard(this.provider, this.recent, {
      title: 'TermQ: Open Card Terminal',
      placeholder: 'Which card should this terminal use?',
    });
    if (!card || token.isCancellationRequested) {
      return undefined;
    }
    const launch = terminalLaunchFor(card, this.profileName());
    if (!launch) {
      return undefined;
    }
    if (launch.initCommand) {
      this.awaitingInit.set(card.title, launch.initCommand);
    }
    warnAboutSecrets(launch.missingSecrets);
    return new vscode.TerminalProfile(launch.options);
  }

  dispose(): void {
    this.subscription.dispose();
    this.awaitingInit.clear();
  }
}
