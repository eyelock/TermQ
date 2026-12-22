import * as vscode from 'vscode';
import type { Card } from './types';
import type { BoardTreeProvider } from './boardTree';
import { pickCard, type RecentCards } from './cardPicker';
import { checkRunning, launching, sendInitCommand, terminalLaunchFor, warnAboutSecrets } from './cardActions';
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
   * Init commands awaiting their terminal, keyed by card id.
   *
   * A profile provider returns options and lets the editor create the terminal,
   * so there is no handle to type into at that point. Catching the open event
   * is the only way to run the card's init command for a profile-launched
   * terminal.
   */
  private readonly awaitingInit = new Map<
    string,
    { card: Card; name: string; initCommand: string; expiry: NodeJS.Timeout }
  >();
  private readonly subscription: vscode.Disposable;

  constructor(
    private readonly provider: BoardTreeProvider,
    private readonly recent: RecentCards,
    private readonly profileName: () => string,
    private readonly registry: TerminalRegistry
  ) {
    this.subscription = vscode.window.onDidOpenTerminal((terminal) => {
      const id = (terminal.creationOptions as vscode.TerminalOptions).env?.TERMQ_TERMINAL_ID;
      const cardId =
        id && this.awaitingInit.has(id)
          ? id
          : [...this.awaitingInit].find(([, entry]) => entry.name === terminal.name)?.[0];
      const waiting = cardId ? this.awaitingInit.get(cardId) : undefined;
      if (!cardId || !waiting) {
        return;
      }
      clearTimeout(waiting.expiry);
      this.settle(cardId);
      // The editor creates profile terminals, so this is the first chance to
      // claim the terminal for its card and type the init command.
      this.registry.register(cardId, terminal);
      sendInitCommand(waiting.card, terminal, waiting.initCommand);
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

    // Held until the terminal is registered, so a click in the tree while ynh
    // is still answering cannot start a second harness.
    if (launching.has(card.id)) {
      return undefined;
    }
    launching.add(card.id);
    let handedOver = false;
    try {
      const running = await checkRunning(card, this.profileName(), this.registry);
      if (running === 'stop') {
        return undefined;
      }
      const launch = await terminalLaunchFor(card, this.profileName(), {
        extraSession: running === 'another',
      });
      if (!launch || token.isCancellationRequested) {
        return undefined;
      }
      // The editor opens the terminal right after this returns, so an entry still
      // here seconds later belongs to a terminal that never appeared.
      this.awaitingInit.set(card.id, {
        card,
        name: launch.options.name ?? card.title,
        initCommand: launch.initCommand,
        expiry: setTimeout(() => this.settle(card.id), PENDING_INIT_TTL_MS),
      });
      handedOver = true;
      warnAboutSecrets(launch.missingSecrets);
      return new vscode.TerminalProfile(launch.options);
    } finally {
      if (!handedOver) {
        launching.delete(card.id);
      }
    }
  }

  private settle(cardId: string): void {
    this.awaitingInit.delete(cardId);
    launching.delete(cardId);
  }

  dispose(): void {
    this.subscription.dispose();
    for (const [cardId, waiting] of this.awaitingInit) {
      clearTimeout(waiting.expiry);
      this.settle(cardId);
    }
  }
}
