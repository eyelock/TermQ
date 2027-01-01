import * as vscode from 'vscode';
import { byOrderIndex, isDeleted, type Card, type Column } from './types';
import { loadBoard, type LoadResult } from './boardLoader';
import type { BoardMutations } from './boardMutations';
import { generalCards } from './cardRules';
import { isHarnessRunning, type Session } from './presence';
import { CARD_SCHEME } from './decorations';
import { isOpenHere } from './folders';
import type { HarnessChoices } from './launch';
import { harnessArgument, isYnhRun } from './resume';
import * as ynh from './ynh';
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
  constructor(readonly card: Card, clickCommand: string | undefined, running: boolean, openHere: boolean) {
    super(
      card.title,
      harnessOf(card) ? vscode.TreeItemCollapsibleState.Collapsed : vscode.TreeItemCollapsibleState.None
    );
    this.id = `card:${card.id}`;
    this.resourceUri = vscode.Uri.from({
      scheme: CARD_SCHEME,
      path: `/${card.id}`,
      query: openHere ? 'open' : '',
    });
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

function harnessOf(card: Card): string | undefined {
  const command = card.initCommand ?? '';
  return isYnhRun(command) ? harnessArgument(command) : undefined;
}

/** A focus or profile of a card's harness: click to launch with it. */
export class OptionNode extends vscode.TreeItem {
  constructor(
    readonly card: Card,
    readonly choice: { focus?: string; profile?: string },
    detail: string | undefined
  ) {
    super(choice.focus ?? choice.profile ?? '', vscode.TreeItemCollapsibleState.None);
    const kind = choice.focus ? 'focus' : 'profile';
    this.id = `option:${card.id}:${kind}:${this.label}`;
    this.contextValue = 'termqOption';
    this.iconPath = new vscode.ThemeIcon(choice.focus ? 'target' : 'settings');
    this.description = kind;
    this.tooltip = detail;
    this.command = { command: 'termq.launchOption', title: 'Launch', arguments: [this] };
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

type Node = ColumnNode | CardNode | OptionNode;

export class BoardTreeProvider implements vscode.TreeDataProvider<Node> {
  private readonly onDidChangeTreeDataEmitter = new vscode.EventEmitter<void>();
  readonly onDidChangeTreeData = this.onDidChangeTreeDataEmitter.event;

  private result: LoadResult = { status: 'missing', path: '' };

  private hideWheelhouse = false;
  private readonly choices = new Map<string, Promise<HarnessChoices>>();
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
    this.choices.clear();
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

  /** True until TermQ has saved a board; the view's welcome text covers it. */
  get boardMissing(): boolean {
    return this.result.status === 'missing';
  }

  /**
   * Text for the view header. `undefined` when there is a board to show, so the
   * tree renders unobstructed.
   */
  get statusMessage(): string | undefined {
    switch (this.result.status) {
      case 'missing':
        return undefined;
      case 'error':
        return this.result.message;
      case 'ok':
        return this.visibleColumns().length === 0 ? 'This board has no columns yet.' : undefined;
    }
  }

  getTreeItem(element: Node): vscode.TreeItem {
    return element;
  }

  /** Needed to reveal a card in the tree. */
  getParent(element: Node): Node | undefined {
    if (element instanceof ColumnNode) {
      return undefined;
    }
    if (element instanceof OptionNode) {
      return this.cardNode(element.card);
    }
    const column = this.columnFor(element.card);
    return column && new ColumnNode(column, this.cardsIn(column));
  }

  cardNode(card: Card): CardNode {
    return new CardNode(card, this.clickCommand, this.isRunning(card), this.isOpenHere(card));
  }

  getChildren(element?: Node): Node[] | Promise<Node[]> {
    if (element instanceof CardNode) {
      return this.optionsFor(element.card);
    }
    if (element instanceof OptionNode) {
      return [];
    }
    if (element instanceof ColumnNode) {
      return element.cards.map((card) => this.cardNode(card));
    }
    return this.visibleColumns().map((column) => new ColumnNode(column, this.cardsIn(column)));
  }

  isRunning(card: Card): boolean {
    return isHarnessRunning(card, this.sessions);
  }

  isOpenHere(card: Card): boolean {
    const open = (vscode.workspace.workspaceFolders ?? []).map((folder) => folder.uri.fsPath);
    return isOpenHere(card.workingDirectory, open);
  }

  private async optionsFor(card: Card): Promise<OptionNode[]> {
    const harness = harnessOf(card);
    if (!harness) {
      return [];
    }
    let choices = this.choices.get(harness);
    if (!choices) {
      choices = ynh.harnessChoices(harness);
      this.choices.set(harness, choices);
    }
    const { focuses, profiles } = await choices;
    return [
      ...focuses.map((f) => new OptionNode(card, { focus: f.name }, f.detail)),
      ...profiles.map((p) => new OptionNode(card, { profile: p.name }, undefined)),
    ];
  }

  private visibleColumns(): Column[] {
    if (this.result.status !== 'ok') {
      return [];
    }
    return [...(this.result.board.columns ?? [])].sort(byOrderIndex);
  }

  cardsIn(column: Column): Card[] {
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
    return target instanceof CardNode || target instanceof OptionNode
      ? this.provider.columnFor(target.card)
      : undefined;
  }
}
