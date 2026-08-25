import * as vscode from 'vscode';
import { byOrderIndex, isDeleted, type Card, type Column } from './types';
import { loadBoard, type LoadResult } from './boardLoader';

class ColumnNode extends vscode.TreeItem {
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
  constructor(readonly card: Card, clickCommand: string | undefined) {
    super(card.title, vscode.TreeItemCollapsibleState.None);
    this.id = `card:${card.id}`;
    this.contextValue = 'termqCard';
    this.iconPath = new vscode.ThemeIcon(card.isFavourite ? 'star-full' : 'terminal');
    this.description = card.badge || undefined;
    this.tooltip = buildTooltip(card);
    if (clickCommand) {
      this.command = { command: clickCommand, title: 'Open', arguments: [this] };
    }
  }
}

function buildTooltip(card: Card): vscode.MarkdownString {
  const md = new vscode.MarkdownString();
  md.appendMarkdown(`**${card.title}**\n\n`);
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

  constructor(private dataDirectory: string, private clickCommand: string | undefined) {
    this.reload();
  }

  configure(dataDirectory: string, clickCommand: string | undefined): void {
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
      return element.cards.map((card) => new CardNode(card, this.clickCommand));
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
    return (this.result.board.cards ?? [])
      .filter((card) => card.columnId === column.id && !isDeleted(card))
      .sort(byOrderIndex);
  }
}
