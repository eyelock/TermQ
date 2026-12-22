import * as vscode from 'vscode';
import type { Card } from './types';

/** Set on terminals opened beside a card's own, which must not be adopted as it. */
export const BESIDE_VARIABLE = 'TERMQ_VSCODE_BESIDE';

/**
 * Tracks which terminal belongs to which card, so a card is opened once.
 *
 * Without this, every click spawns another terminal and re-runs the card's
 * init command — for a harness card that means a second `ynh run` against the
 * same worktree, which is worse than a duplicate tab.
 */
export class TerminalRegistry implements vscode.Disposable {
  private readonly byCard = new Map<string, vscode.Terminal>();
  private readonly subscription: vscode.Disposable;

  constructor() {
    this.subscription = vscode.window.onDidCloseTerminal((closed) => {
      for (const [cardId, terminal] of this.byCard) {
        if (terminal === closed) {
          this.byCard.delete(cardId);
        }
      }
    });
  }

  register(cardId: string, terminal: vscode.Terminal): void {
    this.byCard.set(cardId, terminal);
  }

  /**
   * The card's terminal, if it is still usable.
   *
   * A terminal whose shell has exited keeps existing until it is dismissed;
   * reusing one would reveal a dead pane, so it is dropped instead.
   */
  find(cardId: string): vscode.Terminal | undefined {
    const terminal = this.byCard.get(cardId);
    if (!terminal) {
      return undefined;
    }
    if (terminal.exitStatus !== undefined) {
      this.byCard.delete(cardId);
      return undefined;
    }
    return terminal;
  }

  /**
   * Claim terminals this extension did not create in this session.
   *
   * VS Code restores terminals across a window reload, at which point the map
   * is empty and every card would look unopened. Matching on name recovers the
   * association; cards sharing a title can only be matched to one terminal
   * each, which is the best that name matching allows.
   */
  adopt(cards: Card[]): void {
    const claimed = new Set(this.byCard.values());
    for (const card of cards) {
      if (this.find(card.id)) {
        continue;
      }
      // The card id in the terminal's environment is exact; titles can repeat.
      // Terminals from before the id was set are still matched by name.
      const free = vscode.window.terminals.filter(
        (terminal) =>
          !claimed.has(terminal) &&
          terminal.exitStatus === undefined &&
          !(terminal.creationOptions as vscode.TerminalOptions).env?.[BESIDE_VARIABLE]
      );
      const cardId = (terminal: vscode.Terminal) =>
        (terminal.creationOptions as vscode.TerminalOptions).env?.TERMQ_TERMINAL_ID;
      const match =
        free.find((terminal) => cardId(terminal) === card.id) ??
        free.find((terminal) => !cardId(terminal) && terminal.name === card.title);
      if (match) {
        claimed.add(match);
        this.register(card.id, match);
      }
    }
  }

  dispose(): void {
    this.subscription.dispose();
    this.byCard.clear();
  }
}
