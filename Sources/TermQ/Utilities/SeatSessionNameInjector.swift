import Foundation

/// Names a Wheelhouse seat's vendor session `<wheelhouse>-<seat>`, so it can be
/// told apart without a `/rename` in each one.
///
/// Added at send time, like `--resume` (see `ResumeFlagInjector`), so cards
/// made before this get the name too and the stored command is left alone.
/// `--session-name` is untouched: it binds resume, not the name shown.
struct SeatSessionNameInjector {
    static let flag = "--name"

    /// Returns `command` with `--name=<name>` before any prompt, or unchanged
    /// when it isn't a `ynh run` or already names the session.
    func inject(name: String, into command: String) -> String {
        let trimmed = command.trimmingCharacters(in: .whitespaces)
        let injector = ResumeFlagInjector()
        guard !name.isEmpty, injector.isYNHRunCommand(trimmed),
            !injector.containsFlag(Self.flag, in: trimmed), !injector.containsFlag("-n", in: trimmed)
        else { return command }
        return injector.insert("\(Self.flag)=\(name)", into: trimmed)
    }

    /// `<wheelhouse>-<seat>`, limited to characters that need no shell quoting.
    static func name(wheelhouse: String, seat: String) -> String {
        "\(wheelhouse)-\(seat)".replacingOccurrences(
            of: "[^A-Za-z0-9._-]+", with: "-", options: .regularExpression)
    }
}
