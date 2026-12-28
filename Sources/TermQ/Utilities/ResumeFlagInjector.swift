import Foundation

/// Adds `--resume` to a `ynh run` init command at send time.
///
/// The flag is injected when the command is dispatched rather than stored on
/// the card, because `initCommand` is persisted and replayed on every open.
/// Baking the flag in would mean rewriting a stored — and possibly hand-edited
/// — command string every time the card's resume setting changed. Injecting
/// late keeps a single source of truth (`TerminalCard.autoResumeSession`) and
/// leaves whatever the user typed untouched on disk.
struct ResumeFlagInjector {
    static let flag = "--resume"

    /// Returns `command` with `--resume` inserted, or unchanged when it should
    /// not apply.
    ///
    /// Placement matters: `ynh run` takes a trailing prompt after a `--`
    /// separator, and anything appended past that separator becomes part of the
    /// prompt rather than a flag. The flag is therefore inserted immediately
    /// before the separator when one is present, and appended otherwise.
    func inject(into command: String) -> String {
        let trimmed = command.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return command }

        // Only `ynh run` understands the flag. A harness card whose command was
        // hand-edited to a wrapper script or another binary is left alone.
        guard isYNHRunCommand(trimmed) else { return command }

        // Already resuming — whether TermQ added it or the user typed it.
        // Matches "--resume" and "--resume=<id>"; an explicit id the user wrote
        // by hand always wins.
        if containsResumeFlag(trimmed) { return command }

        return insert(Self.flag, into: trimmed)
    }

    /// Returns `command` with `argument` placed before the prompt separator,
    /// or at the end when there is none.
    func insert(_ argument: String, into command: String) -> String {
        guard let separatorRange = promptSeparatorRange(in: command) else {
            return command + " " + argument
        }

        let head = command[command.startIndex..<separatorRange.lowerBound]
            .trimmingCharacters(in: .whitespaces)
        let tail = command[separatorRange.lowerBound...]
        return head + " " + argument + " " + tail
    }

    /// Returns `command` without its trailing ` -- <prompt>` tail.
    ///
    /// Reopening a card should continue the session, not replay the prompt the
    /// card was first launched with into it. Only `ynh run` commands are
    /// touched, and the separator is found with the same quote-aware scan
    /// `inject` uses, so a `--` inside a quoted argument is never cut.
    func removingPrompt(from command: String) -> String {
        let trimmed = command.trimmingCharacters(in: .whitespaces)
        guard isYNHRunCommand(trimmed),
            let separatorRange = promptSeparatorRange(in: trimmed)
        else { return command }

        return trimmed[trimmed.startIndex..<separatorRange.lowerBound]
            .trimmingCharacters(in: .whitespaces)
    }

    /// Whether the command already carries a resume flag in any form.
    func containsResumeFlag(_ command: String) -> Bool {
        containsFlag(Self.flag, in: command)
    }

    /// Whether `flag` is one of the command's own flags, bare or as
    /// `flag=value`. Words after the prompt separator don't count.
    func containsFlag(_ flag: String, in command: String) -> Bool {
        let end = promptSeparatorRange(in: command)?.lowerBound ?? command.endIndex
        return tokens(of: String(command[..<end])).contains {
            $0 == flag || $0.hasPrefix(flag + "=")
        }
    }

    /// Whether the command invokes `ynh run`, by name or by path.
    func isYNHRunCommand(_ command: String) -> Bool {
        let parts = tokens(of: command)
        guard parts.count >= 2, parts[1] == "run" else { return false }
        let executable = parts[0]
        return executable == "ynh" || executable.hasSuffix("/ynh")
    }

    // MARK: - Internals

    private static let quotes: Set<Character> = ["\"", "'"]
    private static let separators: Set<Character> = [" ", "\t"]

    /// Range of the ` -- ` prompt separator, if the command has one.
    ///
    /// Matched on token boundaries and outside quotes, so a `--` inside a
    /// quoted argument (or a flag that merely starts with `--`) is never
    /// mistaken for the separator.
    private func promptSeparatorRange(in command: String) -> Range<String.Index>? {
        var quote: Character?
        var index = command.startIndex

        while index < command.endIndex {
            let char = command[index]
            let next = command.index(after: index)

            if let open = quote {
                if char == open { quote = nil }
            } else if Self.quotes.contains(char) {
                quote = char
            } else if char == "-", next < command.endIndex, command[next] == "-" {
                let end = command.index(after: next)
                let precededByBoundary =
                    index == command.startIndex
                    || Self.separators.contains(command[command.index(before: index)])
                let followedByBoundary = end == command.endIndex || Self.separators.contains(command[end])
                if precededByBoundary && followedByBoundary {
                    return index..<end
                }
                index = end
                continue
            }
            index = next
        }
        return nil
    }

    /// Whitespace-split tokens, ignoring quoted regions so a `--resume`
    /// appearing inside a prompt string is not read as a flag.
    private func tokens(of command: String) -> [String] {
        var result: [String] = []
        var current = ""
        var quote: Character?

        for char in command {
            if let open = quote {
                if char == open { quote = nil } else { current.append(char) }
                continue
            }
            switch char {
            case _ where Self.quotes.contains(char):
                quote = char
            case _ where Self.separators.contains(char):
                if !current.isEmpty {
                    result.append(current)
                    current = ""
                }
            default:
                current.append(char)
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }
}
