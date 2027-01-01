import AppKit
import Foundation

/// The VS Code extension that ships inside TermQ: what is bundled, what is
/// installed, and putting one in place of the other.
///
/// The extension has its own version, which changes only when the extension
/// does, so an app update that leaves it alone offers nothing.
@MainActor
final class VSCodeExtension: ObservableObject {
    static let shared = VSCodeExtension()
    static let identifier = "eyelock.termq-vscode"

    enum Status: Equatable {
        /// No VS Code, no bundled extension, or VS Code could not be asked.
        case unavailable
        case notInstalled
        /// Installed, and at least as new as the bundled one.
        case current(String)
        case updateAvailable(installed: String, bundled: String)
    }

    struct Bundled {
        let vsix: URL
        let version: String
    }

    @Published private(set) var status: Status = .unavailable
    @Published private(set) var isInstalling = false

    private static let declinedKey = "vscodeExtension.declinedVersion"

    private let bundled: Bundled?
    private let locateCLI: () -> String?
    private let commandRunner: any YNHCommandRunner
    private let defaults: UserDefaults

    private convenience init() {
        self.init(
            bundled: Self.bundledExtension(in: .main),
            locateCLI: Self.visualStudioCodeCLI,
            commandRunner: LiveYNHCommandRunner(),
            defaults: .standard)
    }

    init(
        bundled: Bundled?,
        locateCLI: @escaping () -> String?,
        commandRunner: any YNHCommandRunner,
        defaults: UserDefaults
    ) {
        self.bundled = bundled
        self.locateCLI = locateCLI
        self.commandRunner = commandRunner
        self.defaults = defaults
    }

    static func bundledExtension(in bundle: Bundle) -> Bundled? {
        guard
            let vsix = bundle.url(forResource: "termq-vscode", withExtension: "vsix"),
            let file = bundle.url(forResource: "termq-vscode", withExtension: "version"),
            let text = try? String(contentsOf: file, encoding: .utf8)
        else { return nil }
        return Bundled(vsix: vsix, version: text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// The `code` inside the app, so it need not be on the PATH.
    static func visualStudioCodeCLI() -> String? {
        guard
            let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.microsoft.VSCode")
        else { return nil }
        let cli = app.appendingPathComponent("Contents/Resources/app/bin/code").path
        return FileManager.default.isExecutableFile(atPath: cli) ? cli : nil
    }

    /// The installed version in `code --list-extensions --show-versions`.
    static func installedVersion(in listing: String) -> String? {
        let prefix = identifier + "@"
        return listing.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { $0.lowercased().hasPrefix(prefix) }
            .map { String($0.dropFirst(prefix.count)) }
    }

    static func status(installed: String?, bundled: String) -> Status {
        guard let installed else { return .notInstalled }
        return installed.compare(bundled, options: .numeric) == .orderedAscending
            ? .updateAvailable(installed: installed, bundled: bundled)
            : .current(installed)
    }

    func refresh() async {
        guard let bundled, let cli = locateCLI(),
            let listing = await run(cli, ["--list-extensions", "--show-versions"])
        else {
            status = .unavailable
            return
        }
        status = Self.status(installed: Self.installedVersion(in: listing), bundled: bundled.version)
    }

    /// Install or update. Only ever called because the user asked.
    func install() async -> Bool {
        guard let bundled, let cli = locateCLI() else { return false }
        isInstalling = true
        defer { isInstalling = false }
        let installed = await run(cli, ["--install-extension", bundled.vsix.path, "--force"]) != nil
        await refresh()
        return installed
    }

    /// The version to offer as an update, unless it has been turned down.
    var updateToOffer: String? {
        guard case .updateAvailable(_, let version) = status,
            defaults.string(forKey: Self.declinedKey) != version
        else { return nil }
        return version
    }

    func decline(_ version: String) {
        defaults.set(version, forKey: Self.declinedKey)
    }

    /// Asked once per new extension version, and only of people who have it.
    func offerUpdateIfNeeded() async {
        await refresh()
        guard let version = updateToOffer else { return }
        let alert = NSAlert()
        alert.messageText = Strings.VSCode.offerTitle
        alert.informativeText = Strings.VSCode.offerMessage
        // "Not Now" first makes it what Return does: the alert appears shortly
        // after launch, when someone may already be typing.
        alert.addButton(withTitle: Strings.VSCode.notNow)
        alert.addButton(withTitle: Strings.VSCode.update)
        guard alert.runModal() == .alertSecondButtonReturn else {
            decline(version)
            return
        }
        if await install() == false {
            let failure = NSAlert()
            failure.messageText = Strings.VSCode.failed
            failure.runModal()
        }
    }

    private func run(_ executable: String, _ arguments: [String]) async -> String? {
        guard
            let result = try? await commandRunner.run(
                executable: executable,
                arguments: arguments,
                environment: nil,
                currentDirectory: nil,
                onStdoutLine: nil,
                onStderrLine: nil),
            result.didSucceed
        else { return nil }
        return result.stdout
    }
}
