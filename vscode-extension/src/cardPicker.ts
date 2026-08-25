import * as vscode from 'vscode';
import type { BoardTreeProvider } from './boardTree';
import type { Card } from './types';

const MRU_KEY = 'termq.recentCardIds';
const MRU_LIMIT = 20;

interface CardPick extends vscode.QuickPickItem {
  card: Card;
}

/**
 * Most-recently-used card ids, newest first.
 *
 * Mirrors the jump-list in TermQ's own menu: the card you touched last is the
 * one you most likely want next, which plain board order never reflects.
 */
export class RecentCards {
  constructor(private readonly state: vscode.Memento) {}

  ids(): string[] {
    return this.state.get<string[]>(MRU_KEY, []);
  }

  async record(cardId: string): Promise<void> {
    const next = [cardId, ...this.ids().filter((id) => id !== cardId)].slice(0, MRU_LIMIT);
    await this.state.update(MRU_KEY, next);
  }

  /** Recently-used cards first, everything else after in board order. */
  order(cards: Card[]): Card[] {
    const rank = new Map(this.ids().map((id, index) => [id, index]));
    const seen: Card[] = [];
    const rest: Card[] = [];
    for (const card of cards) {
      (rank.has(card.id) ? seen : rest).push(card);
    }
    seen.sort((a, b) => (rank.get(a.id) ?? 0) - (rank.get(b.id) ?? 0));
    return [...seen, ...rest];
  }
}

function toPick(card: Card, provider: BoardTreeProvider, recentIds: Set<string>): CardPick {
  const column = provider.columnFor(card);
  const marks: string[] = [];
  if (card.isFavourite) {
    marks.push('$(star-full)');
  }
  if (card.llmNextAction) {
    marks.push('$(bell-dot)');
  }
  if (recentIds.has(card.id)) {
    marks.push('$(history)');
  }
  return {
    card,
    label: card.title,
    description: [column?.name, ...marks].filter(Boolean).join('  '),
    detail: card.workingDirectory || undefined,
  };
}

/**
 * Ask which card to act on. Returns undefined when dismissed.
 */
export async function pickCard(
  provider: BoardTreeProvider,
  recent: RecentCards,
  options: { title: string; placeholder: string; cards?: Card[] }
): Promise<Card | undefined> {
  const cards = options.cards ?? provider.liveCards();
  if (cards.length === 0) {
    void vscode.window.showInformationMessage('No TermQ cards to choose from.');
    return undefined;
  }
  const recentIds = new Set(recent.ids());
  const picked = await vscode.window.showQuickPick(
    recent.order(cards).map((card) => toPick(card, provider, recentIds)),
    {
      title: options.title,
      placeHolder: options.placeholder,
      matchOnDescription: true,
      matchOnDetail: true,
    }
  );
  if (picked) {
    await recent.record(picked.card.id);
  }
  return picked?.card;
}
