import Foundation

/// One thing found when a lane is checked.
struct FactoryCheckResult: Equatable, Sendable, Identifiable {
    enum Level: Sendable { case error, warning, passed }
    let level: Level
    let message: String
    var id: String { message }
}

/// What TermQ checks of a lane that ynf only finds out when it runs it.
enum FactoryLaneCheck {
    /// The facts a rule can read, as ynf hands them to it.
    private static let facts: [String: Set<String>] = [
        "ticket": ["number", "state", "labels"],
        "pr": [
            "number", "state", "merged", "draft", "fork", "checks", "changes_requested", "approved", "ci",
            "required_unknown",
        ],
        "lane": ["paused", "open_proposals"],
    ]

    /// The rule with one more condition. `||` binds looser than `&&`, so a rule
    /// with one is bracketed first.
    static func adding(_ condition: String, to rule: String) -> String {
        if rule.isEmpty { return condition }
        let loose = rule.contains("||") || rule.contains("?")
        return "\(loose ? "(\(rule))" : rule) && \(condition)"
    }

    /// A rule's brackets and quotes pair up, and it reads only facts there are.
    /// It isn't compiled: only ynf can do that.
    static func rule(_ rule: String, adopts: Bool) -> [String] {
        var open: [Character] = []
        var quote: Character?
        var escaped = false
        var code = ""
        var balanced = true
        for character in rule {
            if let mark = quote {
                if escaped {
                    escaped = false
                } else if character == "\\" {
                    escaped = true
                } else if character == mark {
                    quote = nil
                }
                continue
            }
            code.append(character)
            switch character {
            case "\"", "'": quote = character
            case "(": open.append(")")
            case "[": open.append("]")
            case "{": open.append("}")
            case ")", "]", "}": balanced = open.popLast() == character && balanced
            default: break
            }
        }
        var problems: [String] = []
        if !balanced || !open.isEmpty || quote != nil { problems.append(Strings.Factories.checkRuleUnbalanced) }
        // A new-work lane has a ticket and no pull request; an adopting one the reverse.
        let absent = adopts ? "ticket" : "pr"
        for match in code.matches(of: /facts\.([A-Za-z_]+)(?:\.([A-Za-z_]+))?/) {
            let group = String(match.1)
            let name = match.2.map(String.init)
            guard let fields = facts[group], group != absent, name.map(fields.contains) ?? true else {
                problems.append(Strings.Factories.checkRuleUnknown(String(match.0)))
                continue
            }
        }
        return problems
    }
}
