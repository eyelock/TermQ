import Foundation

/// The kinds of memory ynm keeps, in the order TermQ lists them.
public enum SeatMemoryKind: Hashable, Sendable {
    case working
    case episodic
    case semantic
    case procedural
    case reflective
    case reference
    /// A kind added to ynm after this build.
    case other(String)

    public static let known: [SeatMemoryKind] = [
        .procedural, .semantic, .reflective, .episodic, .working, .reference,
    ]

    public init(rawValue: String) {
        self = Self.known.first { $0.rawValue == rawValue } ?? .other(rawValue)
    }

    public var rawValue: String {
        switch self {
        case .working: return "working"
        case .episodic: return "episodic"
        case .semantic: return "semantic"
        case .procedural: return "procedural"
        case .reflective: return "reflective"
        case .reference: return "reference"
        case .other(let raw): return raw
        }
    }
}

/// One memory of a seat, as `ynm list --json` gives it.
public struct SeatMemory: Equatable, Sendable, Identifiable {
    public let id: String
    public let kind: SeatMemoryKind
    /// The memory's first line, for a list.
    public let title: String
    public let content: String
    public let tags: [String]
    /// 0 to 1.
    public let importance: Double
    public let isPinned: Bool
    public let createdAt: Date?
    public let updatedAt: Date?
    public let versions: Int
    /// How much weight ynm still gives the memory for its age, 0 to 1. Nil
    /// from a ynm that doesn't say: TermQ doesn't work it out for itself.
    public let recency: Double?
    /// Where ynm keeps it, such as `seat/rook`.
    public let namespace: String

    public init(
        id: String, kind: SeatMemoryKind, title: String, content: String, tags: [String] = [],
        importance: Double = 0.5, isPinned: Bool = false, createdAt: Date? = nil, updatedAt: Date? = nil,
        versions: Int = 1, recency: Double? = nil, namespace: String = ""
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.content = content
        self.tags = tags
        self.importance = importance
        self.isPinned = isPinned
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.versions = versions
        self.recency = recency
        self.namespace = namespace
    }

    /// Whether every word of `query` is in the memory's text or tags.
    public func matches(_ query: String) -> Bool {
        let words = query.split(whereSeparator: \.isWhitespace)
        return words.allSatisfy { word in
            content.localizedCaseInsensitiveContains(word) || title.localizedCaseInsensitiveContains(word)
                || tags.contains { $0.localizedCaseInsensitiveContains(word) }
        }
    }
}

/// Everything read about a seat's memory at one time.
public struct SeatMemorySnapshot: Equatable, Sendable {
    /// Newest first, as ynm lists them.
    public let memories: [SeatMemory]
    /// The ids of every memory ynm loads when a session starts here, this
    /// seat's or not. A seat can look up more as it wakes; ynm can't say which.
    /// Nil when ynm couldn't say.
    public let loadedAtStart: Set<String>?

    public init(memories: [SeatMemory], loadedAtStart: Set<String>?) {
        self.memories = memories
        self.loadedAtStart = loadedAtStart
    }

    public func isLoadedAtStart(_ memory: SeatMemory) -> Bool { loadedAtStart?.contains(memory.id) ?? false }

    /// The kinds present and how many of each, known kinds first.
    public func counts(startOnly: Bool = false) -> [(kind: SeatMemoryKind, count: Int)] {
        let shown = startOnly ? memories.filter(isLoadedAtStart) : memories
        let byKind = Dictionary(grouping: shown, by: \.kind).mapValues(\.count)
        let others = byKind.keys.filter { !SeatMemoryKind.known.contains($0) }.sorted { $0.rawValue < $1.rawValue }
        return (SeatMemoryKind.known + others).compactMap { kind in byKind[kind].map { (kind, $0) } }
    }

    public func filtered(kind: SeatMemoryKind?, startOnly: Bool, query: String) -> [SeatMemory] {
        memories.filter { memory in
            (kind == nil || memory.kind == kind) && (!startOnly || isLoadedAtStart(memory)) && memory.matches(query)
        }
    }
}

/// Reads a seat's memory with the `ynm` command. Only reads: nothing here
/// pins, changes or forgets a memory.
public enum SeatMemoryReader {
    public enum Outcome: Equatable, Sendable {
        case loaded(SeatMemorySnapshot)
        case notInstalled
        case failed(String)
    }

    /// Where a seat keeps its memories in ynm.
    public static func namespace(forSeat command: String) -> String { "seat/\(command)" }

    /// Where every seat's memories are, under one.
    public static let seatsNamespace = "seat"

    /// The memories in `ynm list --json` output that are in `namespace`, nil
    /// when it isn't a list. ynm matches a namespace by its start, so another
    /// seat's can come back too; those are dropped, as are forgotten ones.
    public static func parseList(_ data: Data, namespace: String) -> [SeatMemory]? {
        guard let rows = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return nil }
        let dates = ToolDateParser()
        return rows.compactMap { row in
            guard let id = row["memoryId"] as? String, !id.isEmpty,
                let place = row["namespace"] as? String, place == namespace || place.hasPrefix(namespace + "/"),
                (row["tombstoned"] as? Bool) != true
            else { return nil }
            let current = row["current"] as? [String: Any] ?? [:]
            let content = current["content"] as? String ?? ""
            let summary = current["summary"] as? String ?? ""
            return SeatMemory(
                id: id,
                kind: SeatMemoryKind(rawValue: row["type"] as? String ?? ""),
                title: title(summary: summary, content: content),
                content: content.isEmpty ? summary : content,
                tags: row["tags"] as? [String] ?? [],
                importance: (row["importance"] as? NSNumber)?.doubleValue ?? 0,
                isPinned: row["pinned"] as? Bool ?? false,
                createdAt: (row["createdAt"] as? String).flatMap(dates.date),
                updatedAt: (row["updatedAt"] as? String).flatMap(dates.date),
                versions: (row["versions"] as? NSNumber)?.intValue ?? 1,
                recency: (row["recency"] as? NSNumber)?.doubleValue,
                namespace: place)
        }
    }

    private static func title(summary: String, content: String) -> String {
        for text in [summary, content] {
            let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
            let trimmed = line.trimmingCharacters(in: CharacterSet(charactersIn: "# ").union(.whitespaces))
            if !trimmed.isEmpty { return trimmed }
        }
        return ""
    }

    /// The memory ids in `ynm context --json` output; nil when it can't be read.
    public static func parseStart(_ data: Data) -> Set<String>? {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
            let ids = object["included"] as? [String]
        else { return nil }
        return Set(ids)
    }

    static let timeout: TimeInterval = 30

    /// Reads the seat's memories and what it would start with, from the
    /// Wheelhouse root.
    public static func fetch(seatCommand: String, root: String) async -> Outcome {
        let candidates = WheelhouseIdentity.ynmCandidates
        guard let ynm = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            return .notInstalled
        }
        let place = namespace(forSeat: seatCommand)
        // Asked as ynm's own session-start hook asks, for no namespace: the
        // seat's memories compete with all the others for room.
        async let start = try? run(ynm, ["context", "--json"], root: root)
        do {
            let list = try await run(ynm, ["list", "--json", "--namespace", place], root: root)
            let loaded = await start
            guard list.exitCode == 0, let memories = parseList(Data(list.stdout.utf8), namespace: place) else {
                return .failed(failure(list, command: "ynm list"))
            }
            let context = loaded.flatMap { $0.exitCode == 0 ? parseStart(Data($0.stdout.utf8)) : nil }
            return .loaded(SeatMemorySnapshot(memories: memories, loadedAtStart: context))
        } catch {
            return .failed(StackProcessError.describe(error, command: "ynm list", timeout: timeout))
        }
    }

    public enum ListOutcome: Equatable, Sendable {
        case loaded([SeatMemory])
        case notInstalled
        case failed(String)
    }

    /// Reads every seat's memories at once, from the Wheelhouse root.
    public static func fetchAll(root: String) async -> ListOutcome {
        let candidates = WheelhouseIdentity.ynmCandidates
        guard let ynm = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            return .notInstalled
        }
        do {
            let list = try await run(ynm, ["list", "--json", "--namespace", seatsNamespace], root: root)
            guard list.exitCode == 0,
                let memories = parseList(Data(list.stdout.utf8), namespace: seatsNamespace)
            else { return .failed(failure(list, command: "ynm list")) }
            return .loaded(memories)
        } catch {
            return .failed(StackProcessError.describe(error, command: "ynm list", timeout: timeout))
        }
    }

    private static func run(_ ynm: String, _ arguments: [String], root: String) async throws -> StackProcessResult {
        try await StackProcessRunner.run(
            ynm, arguments, cwd: root, env: await ToolEnvironment.environment(for: ynm), timeout: timeout,
            terminateOnCancel: true)
    }

    private static func failure(_ result: StackProcessResult, command: String) -> String {
        let message = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        return message.isEmpty ? "\(command) exited with status \(result.exitCode)" : message
    }
}

/// Reads the RFC 3339 times the YN tools write, with or without a fraction.
/// Make one per read: its formatters are slow to create.
struct ToolDateParser {
    private let fractional: ISO8601DateFormatter
    private let plain: ISO8601DateFormatter

    init() {
        fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        plain = ISO8601DateFormatter()
    }

    func date(_ text: String) -> Date? { fractional.date(from: text) ?? plain.date(from: text) }
}
