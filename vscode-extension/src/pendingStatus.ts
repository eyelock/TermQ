import * as vscode from 'vscode';
import type { BoardTreeProvider } from './boardTree';
import type { Card } from './types';

/**
 * Staleness ranking, mirroring `Card.stalenessRank` in
 * Sources/TermQShared/Card.swift. Staleness is carried on a `staleness` tag
 * rather than derived from a timestamp.
 */
const STALENESS_RANK: Record<string, number> = {
  stale: 3,
  old: 3,
  ageing: 2,
  fresh: 1,
};

export function staleness(card: Card): string {
  const tag = (card.tags ?? []).find((t) => t.key.toLowerCase() === 'staleness');
  return tag ? tag.value.toLowerCase() : 'unknown';
}

export function stalenessRank(card: Card): number {
  return STALENESS_RANK[staleness(card)] ?? 0;
}

/** A card is waiting on you when an agent has queued a next action. */
export function isPending(card: Card): boolean {
  return (card.llmNextAction ?? '').length > 0;
}

/**
 * Cards needing attention, ordered as `termq://pending` orders them: queued
 * actions first, then most stale first.
 */
export function pendingOrder(cards: Card[]): Card[] {
  return [...cards].sort((a, b) => {
    if (isPending(a) !== isPending(b)) {
      return isPending(a) ? -1 : 1;
    }
    return stalenessRank(b) - stalenessRank(a);
  });
}

/**
 * Ambient count of agents waiting on you.
 *
 * This is the most TermQ-specific signal there is, and without the app in front
 * of you it is otherwise invisible.
 */
export class PendingStatusBar implements vscode.Disposable {
  private readonly item: vscode.StatusBarItem;

  constructor(private readonly provider: BoardTreeProvider) {
    this.item = vscode.window.createStatusBarItem('termq.pending', vscode.StatusBarAlignment.Left, 100);
    this.item.name = 'TermQ Pending Work';
    this.item.command = 'termq.showPending';
  }

  refresh(visible: boolean): void {
    if (!visible) {
      this.item.hide();
      return;
    }
    const cards = this.provider.liveCards();
    const waiting = cards.filter(isPending);
    const stale = cards.filter((card) => stalenessRank(card) >= 3);

    if (waiting.length > 0) {
      this.item.text = `$(bell-dot) TermQ ${waiting.length}`;
      this.item.tooltip = `${waiting.length} card(s) with a queued next action`;
      this.item.backgroundColor = new vscode.ThemeColor('statusBarItem.warningBackground');
    } else {
      this.item.text = `$(bell) TermQ`;
      this.item.tooltip =
        stale.length > 0
          ? `Nothing queued; ${stale.length} stale card(s)`
          : 'No TermQ cards waiting on you';
      this.item.backgroundColor = undefined;
    }
    this.item.show();
  }

  dispose(): void {
    this.item.dispose();
  }
}
