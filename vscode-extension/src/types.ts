/**
 * Mirrors the on-disk shape of `board.json`, which is written by
 * `Sources/TermQShared/BoardLoader.swift`.
 *
 * These types are deliberately tolerant: the app's own `TerminalCard` carries
 * more fields than `TermQShared.Card` (shellPath, backend, environmentVariables,
 * ...), and older boards omit fields that newer ones write. Swift's decoder
 * defaults anything missing, so we do the same rather than failing the read.
 */

export interface Tag {
  id: string;
  key: string;
  value: string;
}

export interface Column {
  id: string;
  name: string;
  description?: string;
  orderIndex?: number;
  color?: string;
}

export interface EnvironmentVariable {
  id?: string;
  key?: string;
  value?: string;
  isSecret?: boolean;
}

export interface Card {
  id: string;
  title: string;
  description?: string;
  tags?: Tag[];
  columnId: string;
  orderIndex?: number;
  workingDirectory?: string;
  isFavourite?: boolean;
  badge?: string;
  llmPrompt?: string;
  llmNextAction?: string;

  /** Login shell the app execs for this card, e.g. "/bin/zsh". */
  shellPath?: string;
  /** Command the app types into the shell once it is up, e.g. `ynh run …`. */
  initCommand?: string;
  /** Per-card gate on token substitution in `initCommand`. */
  allowAutorun?: boolean;
  /** Whether reopening continues the harness's previous LLM session. */
  autoResumeSession?: boolean;
  environmentVariables?: EnvironmentVariable[];

  /**
   * Soft-delete marker. Non-null means the card is in the trash and must not
   * be rendered — around half the cards in a real board are in this state.
   *
   * NOTE: this is NOT a Unix timestamp and NOT ISO 8601. `BoardLoader` sets no
   * `dateDecodingStrategy`, so Swift falls back to `.deferredToDate`: seconds
   * since the Apple reference date, 2001-01-01 UTC. Add 978307200 before
   * handing it to `new Date()`. We only test it for null here, but anything
   * that renders the value must do that conversion.
   */
  deletedAt?: number | null;

  /** `undefined` = unassigned. A view filter, not a separate board file. */
  workspaceId?: string | null;
}

export interface Board {
  columns?: Column[];
  cards?: Card[];
  favouriteOrder?: string[];
}

export function isDeleted(card: Card): boolean {
  return card.deletedAt !== undefined && card.deletedAt !== null;
}

/** Ascending by `orderIndex`, missing values sorting as 0, matching Swift's decode default. */
export function byOrderIndex<T extends { orderIndex?: number }>(a: T, b: T): number {
  return (a.orderIndex ?? 0) - (b.orderIndex ?? 0);
}
