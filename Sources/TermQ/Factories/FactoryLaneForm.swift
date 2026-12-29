import Foundation
import Yams

/// A value as ynf reads and writes it in a lanes file.
indirect enum FactoryValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([FactoryValue])
    case object([String: FactoryValue])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int.self) {
            self = .int(value)
        } else if let value = try? container.decode(Double.self) {
            self = .double(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([FactoryValue].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: FactoryValue].self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .int(let value): try container.encode(value)
        case .double(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }

    subscript(path: [String]) -> FactoryValue? {
        guard let first = path.first else { return self }
        guard case .object(let object) = self else { return nil }
        return object[first]?[Array(path.dropFirst())]
    }

    /// As YAML would write it on one line. A string on its own is left as it is.
    var inline: String {
        switch self {
        case .null: ""
        case .bool(let value): "\(value)"
        case .int(let value): "\(value)"
        case .double(let value): "\(value)"
        case .string(let value): value
        case .array(let values): "[" + values.map(\.nested).joined(separator: ", ") + "]"
        case .object(let object):
            "{"
                + object.keys.sorted()
                .map { "\(FactoryValue.string($0).nested): \(object[$0]?.nested ?? "")" }
                .joined(separator: ", ") + "}"
        }
    }

    /// A one-entry list's text without the brackets: a string quoted as a rule needs it.
    var quotedEntry: String {
        guard case .array(let values) = self, case .string(let text)? = values.first else { return inline }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        return (try? encoder.encode(text)).flatMap { String(data: $0, encoding: .utf8) } ?? text
    }

    /// Inside a list or mapping, a string is quoted unless it reads back as
    /// itself without.
    private var nested: String {
        guard case .string(let text) = self else { return self == .null ? "null" : inline }
        let special = CharacterSet(charactersIn: ",[]{}:#'\"").union(.newlines)
        if text.rangeOfCharacter(from: special) == nil, Self.typed(text) == self,
            text == text.trimmingCharacters(in: .whitespaces), !text.isEmpty
        {
            return text
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        return (try? encoder.encode(text)).flatMap { String(data: $0, encoding: .utf8) } ?? text
    }

    /// What someone typed, read as YAML reads it. Text that isn't YAML stays
    /// text, for ynf to judge.
    static func typed(_ text: String) -> FactoryValue {
        func convert(_ value: Any) -> FactoryValue {
            switch value {
            case let value as Bool: .bool(value)
            case let value as Int: .int(value)
            case let value as Double: .double(value)
            case let value as String: .string(value)
            case let value as [Any]: .array(value.map(convert))
            case let value as [AnyHashable: Any]:
                .object(Dictionary(value.map { ("\($0.key)", convert($0.value)) }) { $1 })
            default: .string(text)
            }
        }
        guard let loaded = try? Yams.load(yaml: text) else { return .string(text) }
        return convert(loaded)
    }
}

/// One change `ynf lanes edit` makes; without a value the setting is removed.
struct FactoryChange: Encodable, Equatable, Sendable {
    let op: String
    let path: String
    var value: FactoryValue?

    static func set(_ keys: [String], _ value: FactoryValue) -> FactoryChange {
        .init(op: "set", path: pointer(keys), value: value)
    }

    static func unset(_ keys: [String]) -> FactoryChange {
        .init(op: "unset", path: pointer(keys))
    }

    /// A JSON Pointer.
    private static func pointer(_ keys: [String]) -> String {
        keys.map { "/" + $0.replacingOccurrences(of: "~", with: "~0").replacingOccurrences(of: "/", with: "~1") }
            .joined()
    }
}

/// A setting of a lane that can be edited, named as the file names it.
struct FactoryLaneField: Equatable, Sendable, Identifiable {
    enum Kind: Equatable, Sendable {
        case text
        /// A number or a yes/no, as YAML reads what is typed.
        case value
        case choice([String])
        /// One entry a line.
        case lines
    }

    enum Section: Int, CaseIterable, Sendable {
        case picksUp, doesTheWork, limits, happensNext
    }

    let keys: [String]
    var kind: Kind = .text
    let section: Section

    var id: String { keys.joined(separator: "\u{1}") }
    /// As `ynf lanes set` names it.
    var name: String { keys.joined(separator: ".") }

    private init(_ name: String, _ kind: Kind = .text, _ section: Section) {
        keys = name.split(separator: ".").map(String.init)
        self.kind = kind
        self.section = section
    }

    init(keys: [String], kind: Kind = .value, section: Section) {
        self.keys = keys
        self.kind = kind
        self.section = section
    }

    private static let flag = Kind.choice(["true", "false"])
    private static let outcomes = [
        "converged", "changes_requested", "ci_failed", "no_ci", "outcome.budget", "outcome.stuck", "outcome.tamper",
        "outcome.operator_error", "outcome.error", "outcome.aborted",
    ]

    static let all: [FactoryLaneField] =
        [
            .init("kind", .choice(["originate", "adopt"]), .picksUp),
            .init("guards.eligible", .text, .picksUp),
            .init("run.runner", .choice(["ynh", "command"]), .doesTheWork),
            .init("run.ynh.harness", .text, .doesTheWork),
            .init("run.ynh.vendor", .choice(["claude", "codex", "cursor", "opencode"]), .doesTheWork),
            .init("run.ynh.model", .text, .doesTheWork),
            .init("run.ynh.effort", .choice(["low", "medium", "high"]), .doesTheWork),
            .init("run.ynh.vendors", .value, .doesTheWork),
            .init("run.ynh.focus", .text, .doesTheWork),
            .init("run.ynh.profile", .text, .doesTheWork),
            .init("run.ynh.base", .text, .doesTheWork),
            .init("run.ynh.auto_approve", .choice(["edits", "all"]), .doesTheWork),
            .init("run.ynh.sandbox", .choice(["srt"]), .doesTheWork),
            .init("run.ynh.sensor_scope", .value, .doesTheWork),
            .init("run.ynh.telemetry_relay", flag, .doesTheWork),
            .init("run.command.argv", .lines, .doesTheWork),
            .init("run.command.image", .text, .doesTheWork),
            .init("run.command.image_user", flag, .doesTheWork),
            .init("run.command.result_file", .text, .doesTheWork),
            .init("executor", .choice(["docker", "ecs", "k8s-job", "ci-inline", "process"]), .doesTheWork),
            .init("run.image", .text, .doesTheWork),
            .init("run.env", .lines, .doesTheWork),
            .init("run.egress.allow", .lines, .doesTheWork),
            .init("attempts", .value, .limits),
            .init("run.ynh.budgets.max_turns", .value, .limits),
            .init("run.ynh.budgets.max_tokens", .value, .limits),
            .init("run.ynh.budgets.max_wall", .text, .limits),
            .init("stop.max_open_proposals", .value, .limits),
            .init("stop.yield_floor", .value, .limits),
            .init("stop.min_sample", .value, .limits),
            .init("stop.review_time_ceiling", .text, .limits),
            .init("stop.escaped_defects", .value, .limits),
            .init("pr.allowed_paths", .lines, .limits),
            .init("pr.protected_paths", .lines, .limits),
            .init("pr.append_only_paths", .lines, .limits),
            .init("pr.review_paths", .lines, .limits),
            .init("retention", .text, .limits),
            .init("no_ci_after", .text, .limits),
        ]
        // Outcome names hold a dot, so their keys aren't split on it.
        + outcomes.map { .init(keys: ["when", $0], section: .happensNext) }
        + [.init("pr.draft", flag, .happensNext)]
        + ["on_claim", "on_propose", "on_review", "on_escalate", "on_done"].flatMap { event in
            ["add", "remove"].map { .init("labels.\(event).\($0)", .lines, .happensNext) }
        }
}

/// A lane as it is being edited: what the file sets, typed text, and what
/// applies where it sets nothing.
struct FactoryLaneForm: Equatable, Sendable {
    /// A search the lane takes work from.
    struct Search: Equatable, Sendable, Identifiable {
        var id = UUID()
        /// `github.search`, `jira.search` or `tracker`; nil for another kind, kept as it is.
        var key: String?
        var query = ""
        var every = ""
        var original: FactoryValue?

        init(_ value: FactoryValue) {
            original = value
            key = ["github.search", "jira.search", "tracker"].first { value[[$0]] != nil }
            query = key.flatMap { value[[$0]]?.inline } ?? value.inline
            every = value[["every"]]?.inline ?? ""
        }

        init() {
            key = "github.search"
            every = "15m"
        }

        var value: FactoryValue {
            guard let key else { return original ?? .null }
            var object: [String: FactoryValue] = [:]
            if case .object(let old) = original { object = old }
            object[key] = .string(query)
            object["every"] = every.isEmpty ? nil : .string(every)
            return .object(object)
        }
    }

    let lane: String
    /// The fingerprint of the file these values were read from.
    let fingerprint: String
    private let set: FactoryValue
    private let effective: FactoryValue
    var texts: [String: String] = [:]
    /// Lists the editor removed every entry of.
    var emptied: Set<String> = []
    var searches: [Search]
    private let originalSearches: [Search]

    init(lane: String, fingerprint: String, set: FactoryValue, effective: FactoryValue) {
        self.lane = lane
        self.fingerprint = fingerprint
        self.set = set
        self.effective = effective
        var found: [Search] = []
        if case .array(let entries) = set[["intake"]] ?? effective[["intake"]] {
            found = entries.map { Search($0) }
        }
        searches = found
        originalSearches = found
        for field in fields { texts[field.id] = Self.text(set[field.keys], field) }
    }

    /// The settings of this lane. ynf runs `run.executor` over `executor`, so
    /// a lane that has one is edited there.
    var fields: [FactoryLaneField] {
        let runs = ["run", "executor"]
        guard set[runs] != nil || effective[runs] != nil else { return FactoryLaneField.all }
        return FactoryLaneField.all.map {
            $0.keys == ["executor"] ? .init(keys: runs, kind: $0.kind, section: $0.section) : $0
        }
    }

    /// Whether a list holds an entry that a line can't, so editing it as lines
    /// would change it. It is left to the file.
    func isLocked(_ field: FactoryLaneField) -> Bool {
        guard field.kind == .lines, case .array(let entries) = set[field.keys] ?? effective[field.keys] else {
            return false
        }
        return entries.contains {
            let text = $0.inline
            return text.isEmpty || text.contains(where: \.isNewline)
                || text != text.trimmingCharacters(in: .whitespaces)
        }
    }

    /// What applies to a setting the file leaves out.
    func inherited(_ field: FactoryLaneField) -> String {
        set[field.keys] == nil ? Self.text(effective[field.keys], field) : ""
    }

    /// Only what was changed; a setting emptied is removed.
    var changes: [FactoryChange] {
        var changes: [FactoryChange] = []
        if searches.map(\.value) != originalSearches.map(\.value) {
            let keys = ["lanes", lane, "intake"]
            changes.append(searches.isEmpty ? .unset(keys) : .set(keys, .array(searches.map(\.value))))
        }
        for field in fields where !isLocked(field) {
            let text = texts[field.id] ?? ""
            let keys = ["lanes", lane] + field.keys
            if emptied.contains(field.id), text.isEmpty {
                // Nothing to write when nothing applied.
                if case .array(let old)? = set[field.keys] ?? effective[field.keys], !old.isEmpty {
                    changes.append(.set(keys, .array([])))
                }
                continue
            }
            guard text != Self.text(set[field.keys], field) else { continue }
            let lines = text.split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            if lines.isEmpty {
                if set[field.keys] != nil { changes.append(.unset(keys)) }
                continue
            }
            let value: FactoryValue =
                switch field.kind {
                case .lines: .array(lines.map { .string($0) })
                case .text: .string(text)
                case .value, .choice: .typed(text)
                }
            changes.append(.set(keys, value))
        }
        return changes
    }

    private static func text(_ value: FactoryValue?, _ field: FactoryLaneField) -> String {
        guard let value else { return "" }
        if field.kind == .lines, case .array(let entries) = value {
            return entries.map(\.inline).joined(separator: "\n")
        }
        return value.inline
    }
}
