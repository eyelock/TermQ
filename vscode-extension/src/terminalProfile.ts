import * as vscode from 'vscode';
import type { BoardTreeProvider } from './boardTree';
import { pickCard, type RecentCards } from './cardPicker';
import { sendInitCommand, terminalLaunchFor, warnAboutSecrets } from './cardActions';
import type { TerminalRegistry } from './terminalRegistry';

/** How long a profile-launched terminal has to open before its init command is forgotten. */
const PENDING_INIT_TTL_MS = 10_000;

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
  private readonly awaitingInit = new Map<
    string,
    { cardId: string; initCommand: string; expiry: NodeJS.Timeout }
  >();
  private readonly subscription: vscode.Disposable;

  constructor(
    private readonly provider: BoardTreeProvider,
    private readonly recent: RecentCards,
    private readonly profileName: () => string,
    private readonly registry: TerminalRegistry
  ) {
    this.subscription = vscode.window.onDidOpenTerminal((terminal) => {
      const waiting = this.awaitingInit.get(terminal.name);
      if (waiting === undefined) {
        return;
      }
      clearTimeout(waiting.expiry);
      this.awaitingInit.delete(terminal.name);
      // The editor creates profile terminals, so this is the first chance to
      // claim the terminal for its card and type the init command.
      this.registry.register(waiting.cardId, terminal);
      sendInitCommand(terminal, waiting.initCommand);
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
    // Reveal the card's existing terminal rather than starting a rival one.
    // A profile provider cannot hand back an existing terminal, so it declines
    // and shows it directly — otherwise the + button would quietly duplicate a
    // running harness.
    const existing = this.registry.find(card.id);
    if (existing) {
      existing.show();
      void vscode.window.showInformationMessage(
        `"${card.title}" is already open. Use TermQ: Open Additional Terminal for a second one.`
      );
      return undefined;
    }

    const launch = terminalLaunchFor(card, this.profileName());
    if (!launch) {
      return undefined;
    }
    // The editor opens the terminal right after this returns, so an entry still
    // here seconds later belongs to a terminal that never appeared. Left in
    // place it would type this card's init command into the next terminal to
    // open under the same name — the key is the terminal name, and card titles
    // are not unique.
    const name = launch.options.name ?? card.title;
    const previous = this.awaitingInit.get(name);
    if (previous) {
      clearTimeout(previous.expiry);
    }
    this.awaitingInit.set(name, {
      cardId: card.id,
      initCommand: launch.initCommand,
      expiry: setTimeout(() => this.awaitingInit.delete(name), PENDING_INIT_TTL_MS),
    });
    warnAboutSecrets(launch.missingSecrets);
    return new vscode.TerminalProfile(launch.options);
  }

  dispose(): void {
    this.subscription.dispose();
    for (const waiting of this.awaitingInit.values()) {
      clearTimeout(waiting.expiry);
    }
    this.awaitingInit.clear();
  }
}
