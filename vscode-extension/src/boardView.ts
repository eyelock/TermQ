/** The board as columns side by side, in an editor tab. */
import * as crypto from 'crypto';
import * as vscode from 'vscode';
import type { BoardMutations } from './boardMutations';
import type { BoardTreeProvider } from './boardTree';

interface Message {
  type: 'ready' | 'open' | 'launch' | 'show' | 'move';
  id?: string;
  column?: string;
}

export interface BoardActions {
  open(id: string): void;
  launch(id: string): void;
  show(id: string): void;
}

export class BoardView implements vscode.Disposable {
  private panel: vscode.WebviewPanel | undefined;
  private readonly subscription: vscode.Disposable;

  constructor(
    private readonly provider: BoardTreeProvider,
    private readonly mutations: BoardMutations,
    private readonly actions: BoardActions
  ) {
    this.subscription = provider.onDidChangeTreeData(() => this.send());
  }

  get visible(): boolean {
    return this.panel?.visible === true;
  }

  reveal(): void {
    if (this.panel) {
      this.panel.reveal();
      return;
    }
    this.panel = vscode.window.createWebviewPanel('termq.boardView', 'TermQ Board', vscode.ViewColumn.Active, {
      enableScripts: true,
      localResourceRoots: [],
    });
    this.panel.webview.html = page();
    this.panel.webview.onDidReceiveMessage((message: Message) => void this.receive(message));
    this.panel.onDidDispose(() => (this.panel = undefined));
  }

  private send(): void {
    void this.panel?.webview.postMessage({
      message: this.provider.boardMissing
        ? 'No TermQ board found. Install TermQ and open it once. A debug build needs termq.profile set to "debug".'
        : this.provider.statusMessage,
      columns: this.provider.columns().map((column) => ({
        id: column.id,
        name: column.name,
        cards: this.provider.cardsIn(column).map((card) => ({
          id: card.id,
          title: card.title,
          description: card.description,
          badge: card.badge,
          waiting: card.llmNextAction,
          running: this.provider.isRunning(card),
          openHere: this.provider.isOpenHere(card),
        })),
      })),
    });
  }

  private async receive(message: Message): Promise<void> {
    if (message.type === 'ready') {
      this.send();
      return;
    }
    const card = this.provider.liveCards().find((candidate) => candidate.id === message.id);
    if (!card) {
      return;
    }
    if (message.type === 'move') {
      const column = this.provider.columns().find((candidate) => candidate.id === message.column);
      if (column && column.id !== card.columnId && (await this.mutations.moveCards([card], column.name, column.id)) > 0) {
        this.provider.refresh();
      }
      return;
    }
    this.actions[message.type](card.id);
  }

  dispose(): void {
    this.subscription.dispose();
    this.panel?.dispose();
  }
}

/** Board text is only ever set as text content, never as markup. */
function page(): string {
  const nonce = crypto.randomBytes(16).toString('base64');
  return `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'nonce-${nonce}'; script-src 'nonce-${nonce}';">
<style nonce="${nonce}">
  body { margin: 0; padding: 12px; font-family: var(--vscode-font-family); color: var(--vscode-foreground); }
  #board { display: flex; gap: 12px; align-items: stretch; min-height: calc(100vh - 24px); overflow-x: auto; }
  section { flex: 1 0 200px; max-width: 320px; background: var(--vscode-sideBar-background); border-radius: 6px; padding: 8px; }
  section.over { outline: 1px dashed var(--vscode-focusBorder); }
  h2 { font-size: 12px; text-transform: uppercase; margin: 0 0 8px; color: var(--vscode-descriptionForeground); }
  article { border: 1px solid var(--vscode-widget-border, transparent); background: var(--vscode-editor-background); border-radius: 4px; padding: 8px; margin-bottom: 8px; cursor: pointer; }
  article.here { border-color: var(--vscode-textLink-foreground); }
  .title { font-weight: 600; }
  .dot { color: var(--vscode-charts-green); margin-right: 4px; }
  p { margin: 4px 0 0; font-size: 12px; color: var(--vscode-descriptionForeground); }
  button { margin: 6px 6px 0 0; border: 0; border-radius: 3px; padding: 2px 8px; cursor: pointer; color: var(--vscode-button-secondaryForeground); background: var(--vscode-button-secondaryBackground); }
</style>
</head>
<body>
<div id="board"></div>
<script nonce="${nonce}">
  const vscode = acquireVsCodeApi();
  const board = document.getElementById('board');
  const element = (tag, className, text) => {
    const node = document.createElement(tag);
    if (className) node.className = className;
    if (text) node.textContent = text;
    return node;
  };
  const cardNode = (card) => {
    const node = element('article', card.openHere ? 'here' : '');
    node.draggable = true;
    node.tabIndex = 0;
    const title = element('div', 'title');
    if (card.running) {
      const dot = element('span', 'dot', '●');
      dot.title = 'Harness running';
      title.append(dot);
    }
    title.append(card.badge ? card.title + '  [' + card.badge + ']' : card.title);
    node.append(title);
    if (card.description) node.append(element('p', '', card.description));
    if (card.waiting) node.append(element('p', '', 'Waiting on you: ' + card.waiting));
    for (const [type, label] of [['launch', 'Launch…'], ['show', 'Show in TermQ']]) {
      const button = element('button', '', label);
      button.addEventListener('click', (event) => {
        event.stopPropagation();
        vscode.postMessage({ type, id: card.id });
      });
      node.append(button);
    }
    node.addEventListener('click', () => vscode.postMessage({ type: 'open', id: card.id }));
    node.addEventListener('keydown', (event) => {
      if (event.key === 'Enter' && event.target === node) vscode.postMessage({ type: 'open', id: card.id });
    });
    node.addEventListener('dragstart', (event) => event.dataTransfer.setData('text/plain', card.id));
    return node;
  };
  window.addEventListener('message', ({ data }) => {
    board.replaceChildren();
    if (data.message) board.append(element('p', '', data.message));
    for (const column of data.columns) {
      const section = element('section');
      section.append(element('h2', '', column.name + ' ' + column.cards.length), ...column.cards.map(cardNode));
      section.addEventListener('dragover', (event) => { event.preventDefault(); section.classList.add('over'); });
      section.addEventListener('dragleave', () => section.classList.remove('over'));
      section.addEventListener('drop', (event) => {
        event.preventDefault();
        section.classList.remove('over');
        vscode.postMessage({ type: 'move', id: event.dataTransfer.getData('text/plain'), column: column.id });
      });
      board.append(section);
    }
  });
  vscode.postMessage({ type: 'ready' });
</script>
</body>
</html>`;
}
