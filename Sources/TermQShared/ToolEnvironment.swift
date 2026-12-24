import Foundation

/// The environment TermQ gives the command-line tools it runs for the
/// Wheelhouse (`bd`, `ynh`, `ynm`).
///
/// A GUI app doesn't inherit the login shell's PATH, so a tool that itself
/// runs other tools fails in ways that look like the tool is missing. `bd`
/// is the example: it needs `dolt`, and under the app's PATH it fails with
/// "dolt not found on PATH" even though `bd` was found.
public enum ToolEnvironment {
    /// Where these tools and the tools they run usually live.
    public static var commonDirectories: [String] {
        let home = NSHomeDirectory()
        return [
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "\(home)/.ynh/bin",
            "\(home)/.local/bin",
            "\(home)/go/bin",
            "/usr/bin",
            "/bin",
        ]
    }

    /// `current` PATH entries first, in their order, then the folder of
    /// `executable`, then the login shell's, then any of `extra` not already
    /// there.
    public static func path(
        current: String?, executable: String? = nil, loginShell: String? = nil,
        extra: [String] = commonDirectories
    ) -> String {
        var entries: [String] = []
        func add(_ directory: String) {
            guard !directory.isEmpty, !entries.contains(directory) else { return }
            entries.append(directory)
        }
        for directory in (current ?? "").split(separator: ":") { add(String(directory)) }
        if let executable, executable.hasPrefix("/") {
            add(URL(fileURLWithPath: executable).deletingLastPathComponent().path)
        }
        for directory in (loginShell ?? "").split(separator: ":") { add(String(directory)) }
        for directory in extra { add(directory) }
        return entries.joined(separator: ":")
    }

    /// The variables to set for a run of `executable`: no colour, and a PATH
    /// the tool can find its own helpers on.
    public static func environment(for executable: String?) async -> [String: String] {
        environment(for: executable, loginShellPath: await LoginShellPath.shared.value())
    }

    static func environment(
        for executable: String?, loginShellPath: String?,
        inherited: [String: String] = ProcessInfo.processInfo.environment
    ) -> [String: String] {
        [
            "NO_COLOR": "1",
            "PATH": path(current: inherited["PATH"], executable: executable, loginShell: loginShellPath),
        ]
    }
}
