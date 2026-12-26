extension Strings {
    // MARK: - VS Code extension
    enum VSCode {
        static var section: String { localized("vscode.section") }
        static var explanation: String { localized("vscode.explanation") }
        static var notInstalled: String { localized("vscode.not.installed") }
        static func installed(_ version: String) -> String { localized("vscode.installed %@", version) }
        static func updateAvailable(_ version: String) -> String {
            localized("vscode.update.available %@", version)
        }
        static var install: String { localized("vscode.install") }
        static var update: String { localized("vscode.update") }
        static var walkthrough: String { localized("vscode.walkthrough") }
        static var notNow: String { localized("vscode.not.now") }
        static var offerTitle: String { localized("vscode.offer.title") }
        static var offerMessage: String { localized("vscode.offer.message") }
        static var failed: String { localized("vscode.failed") }
    }
}
