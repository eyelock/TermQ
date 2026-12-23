import Foundation

/// The parts of a GitHub search the editor offers as pickers. Terms it doesn't
/// offer are kept as they are.
struct FactorySearchQuery: Equatable, Sendable {
    private(set) var terms: [String]

    init(_ query: String) {
        var terms: [String] = []
        var current = ""
        var quoted = false
        for character in query {
            if character == "\"" { quoted.toggle() }
            if character == " " && !quoted {
                if !current.isEmpty { terms.append(current) }
                current = ""
            } else {
                current.append(character)
            }
        }
        self.terms = current.isEmpty ? terms : terms + [current]
    }

    var text: String { terms.joined(separator: " ") }

    var repository: String? {
        get { values("repo:").first }
        set { replace("repo:", with: newValue.map { ["repo:\($0)"] } ?? []) }
    }

    private static let issueTerms = ["is:issue", "type:issue"]
    private static let pullTerms = ["is:pr", "type:pr"]

    /// `issue`, `pr` or nil for either.
    var type: String? {
        get {
            terms.contains(where: Self.issueTerms.contains)
                ? "issue" : terms.contains(where: Self.pullTerms.contains) ? "pr" : nil
        }
        set {
            let all = Self.issueTerms + Self.pullTerms
            let index = terms.firstIndex(where: all.contains)
            terms.removeAll(where: all.contains)
            if let newValue { terms.insert("is:\(newValue)", at: min(index ?? terms.count, terms.count)) }
        }
    }

    var openOnly: Bool {
        get { terms.contains("is:open") }
        set {
            if newValue, !openOnly { terms.append("is:open") }
            if !newValue { terms.removeAll { $0 == "is:open" } }
        }
    }

    /// The labels each term asks for alone. `label:a,b` means either, so it is
    /// not offered and stays as typed.
    var labels: [String] {
        get {
            terms.filter(Self.isOneLabel)
                .map { String($0.dropFirst(6)).trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
        }
        set {
            let index = terms.firstIndex(where: Self.isOneLabel) ?? terms.count
            terms.removeAll(where: Self.isOneLabel)
            terms.insert(contentsOf: newValue.map { "label:\"\($0)\"" }, at: min(index, terms.count))
        }
    }

    private static func isOneLabel(_ term: String) -> Bool {
        guard term.hasPrefix("label:") else { return false }
        let value = term.dropFirst(6)
        if value.hasPrefix("\""), value.hasSuffix("\""), value.filter({ $0 == "\"" }).count == 2 { return true }
        return !value.contains(",")
    }

    private func values(_ prefix: String) -> [String] {
        terms.filter { $0.hasPrefix(prefix) }
            .map { String($0.dropFirst(prefix.count)).trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
    }

    /// Where the first of them was, else at the end.
    private mutating func replace(_ prefix: String, with new: [String]) {
        let index = terms.firstIndex { $0.hasPrefix(prefix) } ?? terms.count
        terms.removeAll { $0.hasPrefix(prefix) }
        terms.insert(contentsOf: new, at: min(index, terms.count))
    }
}
