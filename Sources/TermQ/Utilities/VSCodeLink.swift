import AppKit

/// Opens a card in the TermQ extension for VS Code, through its URI handler.
enum VSCodeLink {
    static func url(forCard id: UUID) -> URL? {
        URL(string: "vscode://eyelock.termq-vscode/card?id=\(id.uuidString)")
    }

    static var walkthroughURL: URL? {
        URL(string: "vscode://eyelock.termq-vscode/walkthrough")
    }

    static func openWalkthrough() {
        guard let url = walkthroughURL else { return }
        NSWorkspace.shared.open(url)
    }

    /// Whether any installed app handles `vscode://`.
    static var isAvailable: Bool {
        guard let url = URL(string: "vscode://") else { return false }
        return NSWorkspace.shared.urlForApplication(toOpen: url) != nil
    }

    static func open(cardId: UUID) {
        guard let url = url(forCard: cardId) else { return }
        NSWorkspace.shared.open(url)
    }
}
