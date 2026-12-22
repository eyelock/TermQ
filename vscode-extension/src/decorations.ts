/** Colours the cards whose folder this window has open. */
import * as vscode from 'vscode';

export const CARD_SCHEME = 'termq-card';

export function registerCardDecorations(): vscode.Disposable {
  return vscode.window.registerFileDecorationProvider({
    provideFileDecoration(uri) {
      return uri.scheme === CARD_SCHEME && uri.query === 'open'
        ? new vscode.FileDecoration(undefined, 'Open in this window', new vscode.ThemeColor('textLink.foreground'))
        : undefined;
    },
  });
}
