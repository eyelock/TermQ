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

/// The block of memories ynm prints at one size.
public struct SeatStartBlock: Equatable, Sendable {
    /// The ids of the memories in it, in the order ynm ranks them.
    public let included: [String]
    public let characters: Int
    /// How many memories didn't fit. Nil when more than one hook prints a
    /// block: their counts overlap.
    public let leftOut: Int?
    /// How many hooks print it, each held to the size's limit.
    public let parts: Int

    public init(included: [String], characters: Int = 0, leftOut: Int? = 0, parts: Int = 1) {
        self.parts = parts
        self.included = included
        self.characters = characters
        self.leftOut = leftOut
    }
}

extension SeatStartBlock {
    /// What a session gets when each of several hooks prints a block.
    static func together(_ blocks: [SeatStartBlock]) -> SeatStartBlock? {
        guard blocks.count > 1 else { return blocks.first }
        var seen: Set<String> = []
        return SeatStartBlock(
            included: blocks.flatMap(\.included).filter { seen.insert($0).inserted },
            characters: blocks.reduce(0) { $0 + $1.characters }, leftOut: nil, parts: blocks.count)
    }
}

/// What a seat loads when a session starts, asked as its own hook asks.
public struct SeatStart: Equatable, Sendable {
    /// The size the seat's sessions get.
    public let sizeInUse: SeatMemorySize
    public let blocks: [SeatMemorySize: SeatStartBlock]
    /// The memories the blocks name, this seat's or not.
    public let notes: [SeatMemory]

    public init(sizeInUse: SeatMemorySize, blocks: [SeatMemorySize: SeatStartBlock], notes: [SeatMemory]) {
        self.sizeInUse = sizeInUse
        self.blocks = blocks
        self.notes = notes
    }
}

/// Whether what a seat loads at start could be read, and why not.
public enum SeatStartReading: Equatable, Sendable {
    case known(SeatStart)
    /// The seat's harness manifest can't be read, or has no ynm start hook.
    case noHook
    /// The hook names something only a shell could work out.
    case needsShell
    /// This ynm can't be asked for a block size.
    case needsNewerYnm
    case failed
}

/// Something wrong with what a seat loads at start.
public enum SeatStartFault: Hashable, Sendable {
    /// A hook names no namespace, so ynm fills the block from every seat's.
    case noNamespace
    /// The harness runs more than one ynm start hook.
    case severalHooks
    /// The seat has memories, and none is in the block.
    case noneOfOwn
    /// The block has another seat's memories.
    case otherSeats
}

/// Everything read about a seat's memory at one time.
public struct SeatMemorySnapshot: Equatable, Sendable {
    public let seat: String
    public let wheelhouse: String?
    /// The seat's own, newest first, as ynm lists them.
    public let memories: [SeatMemory]
    public let start: SeatStartReading
    /// What is wrong with the hooks themselves, whatever the size.
    public let hookFaults: [SeatStartFault]

    public init(
        seat: String, wheelhouse: String? = nil, memories: [SeatMemory], start: SeatStartReading = .noHook,
        hookFaults: [SeatStartFault] = []
    ) {
        self.seat = seat
        self.wheelhouse = wheelhouse
        self.memories = memories
        self.start = start
        self.hookFaults = hookFaults
    }

    public var knownStart: SeatStart? {
        if case .known(let start) = start { return start }
        return nil
    }

    public func owner(of memory: SeatMemory) -> SeatMemoryNames.Owner {
        SeatMemoryNames.owner(of: memory.namespace, seat: seat, wheelhouse: wheelhouse)
    }

    public func isLoaded(_ memory: SeatMemory, at size: SeatMemorySize) -> Bool {
        knownStart?.blocks[size]?.included.contains(memory.id) ?? false
    }

    /// What is in the block, the seat's own first, then shared, the human's
    /// and, when something is wrong, other seats'.
    public func loaded(at size: SeatMemorySize) -> [SeatMemory] {
        guard let start = knownStart, let block = start.blocks[size] else { return [] }
        let byId = Dictionary(start.notes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let notes = block.included.compactMap { byId[$0] }
        return SeatMemoryNames.Owner.allCases.flatMap { group in notes.filter { owner(of: $0) == group } }
    }

    /// How many memories of the block TermQ couldn't read.
    public func unread(at size: SeatMemorySize) -> Int {
        (knownStart?.blocks[size]?.included.count ?? 0) - loaded(at: size).count
    }

    public func faults(at size: SeatMemorySize) -> [SeatStartFault] {
        guard knownStart?.blocks[size] != nil else { return hookFaults }
        let owners = Set(loaded(at: size).map(owner))
        var faults = hookFaults
        if !memories.isEmpty, !owners.contains(.ownSeat) { faults.append(.noneOfOwn) }
        if owners.contains(.otherSeat) { faults.append(.otherSeats) }
        return faults
    }

    /// The memories to show: the seat's own, or with `startSize` what is in
    /// the block of that size.
    private func shown(startSize: SeatMemorySize?) -> [SeatMemory] {
        startSize.map(loaded(at:)) ?? memories
    }

    /// The kinds present and how many of each, known kinds first.
    public func counts(startSize: SeatMemorySize? = nil) -> [(kind: SeatMemoryKind, count: Int)] {
        let byKind = Dictionary(grouping: shown(startSize: startSize), by: \.kind).mapValues(\.count)
        let others = byKind.keys.filter { !SeatMemoryKind.known.contains($0) }.sorted { $0.rawValue < $1.rawValue }
        return (SeatMemoryKind.known + others).compactMap { kind in byKind[kind].map { (kind, $0) } }
    }

    public func filtered(kind: SeatMemoryKind?, startSize: SeatMemorySize? = nil, query: String) -> [SeatMemory] {
        shown(startSize: startSize).filter { memory in
            (kind == nil || memory.kind == kind) && memory.matches(query)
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

    /// The memories in `ynm list --json` output, nil when it isn't a list.
    /// Forgotten ones are dropped.
    public static func parseList(_ data: Data) -> [SeatMemory]? {
        guard let rows = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return nil }
        let dates = ToolDateParser()
        return rows.compactMap { row in
            guard let id = row["memoryId"] as? String, !id.isEmpty, let place = row["namespace"] as? String,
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

    /// The block in `ynm context --json` output; nil when it can't be read.
    public static func parseStart(_ data: Data) -> SeatStartBlock? {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
            let ids = object["included"] as? [String]
        else { return nil }
        // ynm leaves briefs out of `included`, and says them only here.
        let reasons = object["reasons"] as? [[String: Any]] ?? []
        let briefs = reasons.filter { $0["reason"] as? String == "brief" }.compactMap { $0["id"] as? String }
        return SeatStartBlock(
            included: ids + briefs.filter { !ids.contains($0) },
            // ynm counts as JavaScript does.
            characters: (object["markdown"] as? String)?.utf16.count ?? 0,
            leftOut: (object["leftOut"] as? NSNumber)?.intValue ?? 0)
    }

    /// The `context` settings of one of ynm's config files; nil when it has none.
    static func configuredContext(_ data: Data) -> [String: Any]? {
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        return object?["context"] as? [String: Any]
    }

    /// The size a seat's sessions get, in the order ynm settles it. Of its
    /// config files, the last with `context` settings replaces the others'.
    static func sizeInUse(
        hook: SeatStartHook, environment: [String: String], root: String, home: String = NSHomeDirectory()
    ) -> SeatMemorySize {
        let project = URL(fileURLWithPath: root).appendingPathComponent(".ynm")
        let global = URL(fileURLWithPath: environment["YNM_HOME"] ?? "\(home)/.ynm")
        let files = [
            project.appendingPathComponent("config.local.json"), project.appendingPathComponent("config.json"),
            global.appendingPathComponent("config.json"),
        ]
        let context = files.lazy.compactMap { (try? Data(contentsOf: $0)).flatMap(configuredContext) }.first
        let configured = (context?["size"] as? String).flatMap(SeatMemorySize.init(rawValue:))
        return hook.memory ?? environment["AGENT_MEMORY_SIZE"].flatMap(SeatMemorySize.init(rawValue:))
            ?? configured ?? .large
    }

    static let timeout: TimeInterval = 30

    /// The ynm start hooks of the seat's harness; none when its manifest
    /// can't be read.
    static func startHooks(root: String, seat: WheelhouseSeat) -> [SeatStartHook] {
        let folder = URL(fileURLWithPath: WheelhouseSeatHealth.harnessDirectory(root: root, seat: seat))
        let manifests = WheelhouseLoader.manifestCandidates.lazy.compactMap { candidate in
            (try? Data(contentsOf: folder.appendingPathComponent(candidate))).flatMap(SeatStartHook.parse(manifest:))
        }
        return manifests.first ?? []
    }

    /// Reads the seat's memories and what it would start with, from the
    /// Wheelhouse root. `wheelhouse` is the Wheelhouse's name.
    public static func fetch(seat: WheelhouseSeat, root: String, wheelhouse: String?) async -> Outcome {
        let candidates = WheelhouseIdentity.ynmCandidates
        guard let ynm = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            return .notInstalled
        }
        return await read(
            ynm, seat: seat.command, root: root, wheelhouse: wheelhouse, hooks: startHooks(root: root, seat: seat))
    }

    static func read(
        _ ynm: String, seat: String, root: String, wheelhouse: String?, hooks: [SeatStartHook]
    ) async -> Outcome {
        // The hook can say the Wheelhouse's name when the harness has no label.
        let name =
            wheelhouse
            ?? hooks.flatMap(\.literalPlaces).compactMap { SeatMemoryNames.seat(of: $0) }.first {
                $0.seat == seat
            }?.wheelhouse
        let bare = hooks.contains { $0.namespaces.isEmpty }
        let faults: [SeatStartFault] = (bare ? [.noNamespace] : []) + (hooks.count > 1 ? [.severalHooks] : [])
        do {
            async let asked = blocks(ynm, hooks: hooks, root: root)
            let places = SeatMemoryNames.places(forSeat: seat, wheelhouse: name)
            // With no namespace the block can hold any memory there is.
            var read = try await list(ynm, places: bare ? [nil] : places + hooks.flatMap(\.places), root: root)
            let own = read.filter { SeatMemoryNames.isPlace($0.namespace, ofSeat: seat, wheelhouse: name) }
            let (problem, blocks) = await asked
            var start = problem ?? .failed
            if let hook = hooks.first, problem == nil {
                var included = Set(blocks.values.flatMap(\.included))
                included.subtract(read.map(\.id))
                // A namespace ynm reads differently from how it lists, such as `user/@me`.
                if !included.isEmpty, !bare { read += try await list(ynm, places: [nil], root: root) }
                let named = Set(blocks.values.flatMap(\.included))
                // ynm inherits TermQ's environment, with these on top.
                let environment = ProcessInfo.processInfo.environment
                    .merging(await ToolEnvironment.environment(for: ynm)) { _, override in override }
                start = .known(
                    SeatStart(
                        sizeInUse: sizeInUse(hook: hook, environment: environment, root: root),
                        blocks: blocks, notes: newestFirst(read.filter { named.contains($0.id) })))
            }
            return .loaded(
                SeatMemorySnapshot(
                    seat: seat, wheelhouse: name, memories: own, start: start, hookFaults: faults))
        } catch let failure as ListFailure {
            return .failed(failure.message)
        } catch {
            return .failed(StackProcessError.describe(error, command: "ynm list", timeout: timeout))
        }
    }

    /// The block of every size, as the hooks ask for it. Without all of them,
    /// none, and what stopped it.
    private static func blocks(
        _ ynm: String, hooks: [SeatStartHook], root: String
    ) async -> (problem: SeatStartReading?, blocks: [SeatMemorySize: SeatStartBlock]) {
        guard !hooks.isEmpty else { return (.noHook, [:]) }
        guard !hooks.contains(where: \.needsShell) else { return (.needsShell, [:]) }
        let results = await withTaskGroup(of: (SeatMemorySize, Int, StackProcessResult?).self) { group in
            for size in SeatMemorySize.allCases {
                for (index, hook) in hooks.enumerated() {
                    let arguments =
                        ["context", "--json", "--memory", size.rawValue]
                        + hook.namespaces.flatMap { ["--namespace", $0] }
                    group.addTask { (size, index, try? await run(ynm, arguments, root: root)) }
                }
            }
            var results: [SeatMemorySize: [Int: StackProcessResult]] = [:]
            for await (size, index, result) in group { results[size, default: [:]][index] = result }
            return results
        }
        var blocks: [SeatMemorySize: SeatStartBlock] = [:]
        for (size, answers) in results {
            let parsed = hooks.indices.compactMap { index in
                answers[index].flatMap { $0.exitCode == 0 ? parseStart(Data($0.stdout.utf8)) : nil }
            }
            if parsed.count == hooks.count { blocks[size] = .together(parsed) }
        }
        guard blocks.count == SeatMemorySize.allCases.count else {
            let tooOld = results.values.flatMap(\.values).contains { $0.stderr.contains("Nonexistent flag") }
            return (tooOld ? .needsNewerYnm : .failed, [:])
        }
        return (nil, blocks)
    }

    private struct ListFailure: Error { let message: String }

    /// The memories in each of `places`, once each; a nil place is all of
    /// them. Newest first.
    private static func list(_ ynm: String, places: [String?], root: String) async throws -> [SeatMemory] {
        let wanted = places.reduce(into: [String?]()) { if !$0.contains($1) { $0.append($1) } }
        let lists = try await withThrowingTaskGroup(of: [SeatMemory].self) { group in
            for place in wanted {
                let arguments = ["list", "--json"] + (place.map { ["--namespace", $0] } ?? [])
                group.addTask {
                    let result = try await run(ynm, arguments, root: root)
                    guard result.exitCode == 0, let memories = parseList(Data(result.stdout.utf8)) else {
                        throw ListFailure(message: failure(result, command: "ynm list"))
                    }
                    return memories
                }
            }
            return try await group.reduce(into: [[SeatMemory]]()) { $0.append($1) }
        }
        return newestFirst(lists.flatMap { $0 })
    }

    private static func newestFirst(_ memories: [SeatMemory]) -> [SeatMemory] {
        var seen: Set<String> = []
        return
            memories
            .filter { seen.insert($0.id).inserted }
            .sorted { ($0.updatedAt ?? .distantPast, $0.id) > ($1.updatedAt ?? .distantPast, $1.id) }
    }

    public enum ListOutcome: Equatable, Sendable {
        case loaded([SeatMemory])
        case notInstalled
        case failed(String)
    }

    /// Reads every seat's memories at once, from the Wheelhouse root.
    public static func fetchAll(root: String, wheelhouse: String?) async -> ListOutcome {
        let candidates = WheelhouseIdentity.ynmCandidates
        guard let ynm = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            return .notInstalled
        }
        do {
            let places = SeatMemoryNames.allSeatPlaces(wheelhouse: wheelhouse)
            let memories = try await list(ynm, places: places, root: root)
            return .loaded(memories.filter { SeatMemoryNames.seat(of: $0.namespace) != nil })
        } catch let failure as ListFailure {
            return .failed(failure.message)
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
