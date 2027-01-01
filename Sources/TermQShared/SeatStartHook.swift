import Foundation

/// The sizes of the block of memories ynm prints when a session starts.
public enum SeatMemorySize: String, Sendable, CaseIterable, Identifiable {
    case small
    case medium
    case large

    public var id: String { rawValue }

    /// ynm's limit for the size, in characters.
    public var limit: Int {
        switch self {
        case .small: return 3000
        case .medium: return 6000
        case .large: return 10000
        }
    }
}

/// One `ynm hook session-start` a seat's harness runs, read from its manifest.
/// The command is only read, never run.
public struct SeatStartHook: Equatable, Sendable {
    /// Each as written: `<namespace>` or `<namespace>=<percent>%`.
    public let namespaces: [String]
    public let memory: SeatMemorySize?
    /// A value only a shell could work out, such as `$(id -un)`.
    public let needsShell: Bool

    public init(namespaces: [String], memory: SeatMemorySize? = nil, needsShell: Bool = false) {
        self.namespaces = namespaces
        self.memory = memory
        self.needsShell = needsShell
    }

    /// The places whose names are written out, not left for a shell.
    public var literalPlaces: [String] { places.filter { !$0.contains("$") && !$0.contains("`") } }

    /// The namespaces without their share of the block.
    public var places: [String] {
        namespaces.map { $0.split(separator: "=").first.map(String.init) ?? $0 }
    }

    /// The ynm start hooks in a harness manifest, in the order they run. Nil
    /// when it isn't a JSON object.
    public static func parse(manifest data: Data) -> [SeatStartHook]? {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        let hooks = object["hooks"] as? [String: Any] ?? [:]
        let entries = hooks["on_session_start"] as? [[String: Any]] ?? []
        return entries.compactMap { $0["command"] as? String }.flatMap(parse(command:))
    }

    /// The ynm start hooks in one hook command, which may hold more than one.
    static func parse(command: String) -> [SeatStartHook] {
        commands(in: command).compactMap { words in
            guard
                let at = words.indices.dropLast(2).first(where: {
                    (words[$0] as NSString).lastPathComponent == "ynm" && words[$0 + 1] == "hook"
                        && words[$0 + 2] == "session-start"
                })
            else { return nil }
            var namespaces: [String] = []
            var memory: String?
            var flag: String?
            // Set in front of the command, it is what ynm reads without a flag.
            let assigned = words.prefix(at).last { $0.hasPrefix("AGENT_MEMORY_SIZE=") }
            for word in words.dropFirst(at + 3) {
                if let name = flag {
                    if name == "--namespace" { namespaces.append(word) } else { memory = word }
                    flag = nil
                } else if word == "--namespace" || word == "--memory" {
                    flag = word
                } else if word.hasPrefix("--namespace=") {
                    namespaces.append(String(word.dropFirst("--namespace=".count)))
                } else if word.hasPrefix("--memory=") {
                    memory = String(word.dropFirst("--memory=".count))
                }
            }
            memory = memory ?? assigned.map { String($0.dropFirst("AGENT_MEMORY_SIZE=".count)) }
            let values = namespaces + [memory].compactMap { $0 }
            return SeatStartHook(
                namespaces: namespaces, memory: memory.flatMap(SeatMemorySize.init(rawValue:)),
                needsShell: values.contains { $0.contains("$") || $0.contains("`") })
        }
    }

    /// Splits a shell command into the words of each command in it, taking
    /// quotes off. Enough to read flags; it expands nothing.
    static func commands(in command: String) -> [[String]] {
        var commands: [[String]] = []
        var words: [String] = []
        var word = ""
        var hasWord = false
        var quote: Character?
        var escaped = false
        func endWord() {
            if hasWord { words.append(word) }
            word = ""
            hasWord = false
        }
        for character in command {
            if escaped {
                word.append(character)
                hasWord = true
                escaped = false
            } else if character == "\\", quote != "'" {
                escaped = true
            } else if let open = quote {
                if character == open { quote = nil } else { word.append(character) }
            } else if character == "'" || character == "\"" {
                quote = character
                hasWord = true
            } else if ";&|<>\n".contains(character) {
                endWord()
                if !words.isEmpty { commands.append(words) }
                words = []
            } else if character.isWhitespace {
                endWord()
            } else {
                word.append(character)
                hasWord = true
            }
        }
        endWord()
        if !words.isEmpty { commands.append(words) }
        return commands
    }
}
