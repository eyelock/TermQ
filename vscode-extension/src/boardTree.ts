import * as vscode from 'vscode';
import { byOrderIndex, isDeleted, type Card, type Column } from './types';
import { loadBoard, type LoadResult } from './boardLoader';
import type { BoardMutations } from './boardMutations';
import { generalCards } from './cardRules';
import { isHarnessRunning, type Session } from './presence';
import { wheelhouseEnabled } from './termqConfig';

/**
 * Intra-tree drags carry this automatically; the view id must be lowercased.
 * A private mime is added alongside so the payload is explicit rather than
 * relying on the editor's internal encoding of tree items.
 */
const TREE_MIME = 'application/vnd.code.tree.termq.board';
const CARD_MIME = 'application/vnd.termq.cards';

export class ColumnNode extends vscode.TreeItem {
  constructor(readonly column: Column, readonly cards: Card[]) {
    super(column.name, vscode.TreeItemCollapsibleState.Expanded);
    this.id = `column:${column.id}`;
    this.contextValue = 'termqColumn';
    this.iconPath = new vscode.ThemeIcon('list-unordered');
    this.description = `${cards.length}`;
    if (column.description) {
      this.tooltip = column.description;
    }
  }
}

export class CardNode extends vscode.TreeItem {
  constructor(readonly card: Card, clickCommand: string | undefined, running: boolean) {
    super(card.title, vscode.TreeItemCollapsibleState.None);
    this.id = `card:${card.id}`;
    this.contextValue = 'termqCard';
    this.iconPath = new vscode.ThemeIcon(
      card.isFavourite ? 'star-full' : 'terminal',
      running ? new vscode.ThemeColor('charts.green') : undefined
    );
    this.description = card.badge || undefined;
    this.tooltip = buildTooltip(card, running);
    if (clickCommand) {
      this.command = { command: clickCommand, title: 'Open', arguments: [this] };
    }
  }
}

function buildTooltip(card: Card, running: boolean): vscode.MarkdownString {
  const md = new vscode.MarkdownString();
  md.appendMarkdown(`**${card.title}**\n\n`);
  if (running) {
    md.appendMarkdown('● Harness running\n\n');
  }
  if (card.description) {
    md.appendMarkdown(`${card.description}\n\n`);
  }
  if (card.workingDirectory) {
    md.appendMarkdown(`\`${card.workingDirectory}\`\n\n`);
  }
  const tags = card.tags ?? [];
  if (tags.length > 0) {
    const rendered = [...tags]
      .sort((a, b) => a.key.localeCompare(b.key))
      .map((tag) => `${tag.key}=${tag.value}`)
      .join(' · ');
    md.appendMarkdown(rendered);
  }
  return md;
}

type Node = ColumnNode | CardNode;

export class BoardTreeProvider implements vscode.TreeDataProvider<Node> {
  private readonly onDidChangeTreeDataEmitter = new vscode.EventEmitter<void>();
  readonly onDidChangeTreeData = this.onDidChangeTreeDataEmitter.event;

  private result: LoadResult = { status: 'missing', path: '' };

  private hideWheelhouse = false;
  private sessions: Session[] = [];

  constructor(
    private dataDirectory: string,
    private clickCommand: string | undefined,
    private profile: string
  ) {
    this.reload();
  }

  configure(dataDirectory: string, clickCommand: string | undefined, profile: string): void {
    this.profile = profile;
    this.dataDirectory = dataDirectory;
    this.clickCommand = clickCommand;
    this.refresh();
  }

  refresh(): void {
    this.reload();
    this.onDidChangeTreeDataEmitter.fire();
  }

  private reload(): void {
    this.result = loadBoard(this.dataDirectory);
    this.hideWheelhouse = wheelhouseEnabled(this.profile);
  }

  /** TermQ's own settings change without touching board.json, so recheck them. */
  recheckSettings(): void {
    if (wheelhouseEnabled(this.profile) !== this.hideWheelhouse) {
      this.refresh();
    }
  }

  /** Redraws only when which cards are running has changed. */
  setSessions(sessions: Session[]): void {
    const running = () =>
      this.liveCards()
        .filter((card) => isHarnessRunning(card, this.sessions))
        .map((card) => card.id)
        .join();
    const before = running();
    this.sessions = sessions;
    if (running() !== before) {
      this.onDidChangeTreeDataEmitter.fire();
    }
  }

  /** Columns in board order, for pickers outside the tree. */
  columns(): Column[] {
    return this.visibleColumns();
  }

  /** Live cards across every column, ordered as the tree orders them. */
  liveCards(): Card[] {
    return this.visibleColumns().flatMap((column) => this.cardsIn(column));
  }

  /** The column a card sits in, for labelling it outside the tree. */
  columnFor(card: Card): Column | undefined {
    return this.visibleColumns().find((column) => column.id === card.columnId);
  }

  /**
   * Text for the view header. `undefined` when there is a board to show, so the
   * tree renders unobstructed.
   */
  get statusMessage(): string | undefined {
    switch (this.result.status) {
      case 'missing':
        return `No board found at ${this.result.path}. Has TermQ been run yet? If you use a debug build, set termq.profile to "debug".`;
      case 'error':
        return this.result.message;
      case 'ok':
        return this.visibleColumns().length === 0 ? 'This board has no columns yet.' : undefined;
    }
  }

  getTreeItem(element: Node): vscode.TreeItem {
    return element;
  }

  getChildren(element?: Node): Node[] {
    if (element instanceof CardNode) {
      return [];
    }
    if (element instanceof ColumnNode) {
      return element.cards.map(
        (card) => new CardNode(card, this.clickCommand, isHarnessRunning(card, this.sessions))
      );
    }
    return this.visibleColumns().map((column) => new ColumnNode(column, this.cardsIn(column)));
  }

  private visibleColumns(): Column[] {
    if (this.result.status !== 'ok') {
      return [];
    }
    return [...(this.result.board.columns ?? [])].sort(byOrderIndex);
  }

  private cardsIn(column: Column): Card[] {
    if (this.result.status !== 'ok') {
      return [];
    }
    return generalCards(this.result.board.cards ?? [], this.hideWheelhouse)
      .filter((card) => card.columnId === column.id && !isDeleted(card))
      .sort(byOrderIndex);
  }
}

/**
 * Moving cards between columns by dragging them.
 *
 * The drop target may be a column or a card; dropping onto a card means its
 * column, which is what people expect when aiming at a list.
 */
export class BoardDragAndDrop implements vscode.TreeDragAndDropController<Node> {
  readonly dropMimeTypes = [CARD_MIME, TREE_MIME];
  readonly dragMimeTypes = [CARD_MIME];

  constructor(
    private readonly provider: BoardTreeProvider,
    private readonly mutations: BoardMutations
  ) {}

  handleDrag(source: readonly Node[], data: vscode.DataTransfer): void {
    const cards = source.filter((node): node is CardNode => node instanceof CardNode);
    if (cards.length === 0) {
      return;
    }
    data.set(CARD_MIME, new vscode.DataTransferItem(cards.map((node) => node.card.id)));
  }

  async handleDrop(target: Node | undefined, data: vscode.DataTransfer): Promise<void> {
    const column = target instanceof ColumnNode ? target.column : this.columnOfCardNode(target);
    if (!column) {
      return; // Dropped on empty space — no column to infer.
    }

    const ids = data.get(CARD_MIME)?.value as string[] | undefined;
    if (!ids || ids.length === 0) {
      return;
    }
    const byId = new Map(this.provider.liveCards().map((card) => [card.id, card]));
    const cards = ids.map((id) => byId.get(id)).filter((card): card is Card => card !== undefined);
    if (cards.length === 0) {
      return;
    }

    const moved = await this.mutations.moveCards(cards, column.name, column.id);
    if (moved > 0) {
      // The board file watcher will catch this too; refreshing now avoids the
      // card appearing to snap back while the write lands.
      this.provider.refresh();
    }
  }

  private columnOfCardNode(target: Node | undefined): Column | undefined {
    return target instanceof CardNode ? this.provider.columnFor(target.card) : undefined;
  }
}
