/** Rules about cards that copy the app's. No editor imports, so tests can load it. */
import type { Card } from './types';

export function tagValue(card: Card, key: string): string | undefined {
  return (card.tags ?? []).find((tag) => tag.key === key)?.value;
}

const hasTag = (card: Card, key: string) => (card.tags ?? []).some((tag) => tag.key === key);

/** `WheelhouseCardMatcher.isWheelhouseCard`: a seat's card or its Quick Terminal. */
export function isWheelhouseCard(card: Card): boolean {
  return hasTag(card, 'wheelhouse') && (hasTag(card, 'seat') || hasTag(card, 'seat-terminal'));
}

/** `WheelhouseCardMatcher.generalCards`. */
export function generalCards(cards: Card[], wheelhouseEnabled: boolean): Card[] {
  return wheelhouseEnabled ? cards.filter((card) => !isWheelhouseCard(card)) : cards;
}

/** `ShellEscaper.envVarName`. */
export function envVarName(name: string): string {
  return name
    .toUpperCase()
    .replace(/[^\p{L}\p{N}_]/gu, '_')
    .replace(/^[\p{N}_]+/u, '');
}

/**
 * The TermQ variables `TerminalSessionManager` sets on a card's terminal. The
 * backend is always `direct`: a VS Code terminal is not a tmux session.
 */
export function termqEnvironment(card: Card): Record<string, string> {
  const env: Record<string, string> = { TERMQ_TERMINAL_ID: card.id, TERMQ_BACKEND: 'direct' };
  if (card.workspaceId) {
    env.TERMQ_WORKSPACE_ID = card.workspaceId;
  }
  for (const tag of card.tags ?? []) {
    const key = envVarName(tag.key);
    if (key) {
      env[`TERMQ_TERMINAL_TAG_${key}`] = tag.value;
    }
  }
  return env;
}
