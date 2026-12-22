import Foundation

/// A ynf factory found in a repository's working tree: the folder holding its
/// `factory.yaml` and `lanes.yaml`, and what they say. TermQ only reads it.
struct Factory: Equatable, Sendable, Identifiable {
    /// The factory's folder name, or the repository's when it is at the root.
    let name: String
    /// The folder holding the factory (not its config folder).
    let path: String
    /// `path` relative to the repository; `"."` at the root.
    let relativePath: String
    /// The folder with `factory.yaml` and `lanes.yaml`.
    let configPath: String
    /// Repositories the factory works on, as `factory.yaml` lists them.
    var repos: [String] = []
    /// The name of the harness kept beside the factory, if there is one.
    var harness: String?
    var lanes: [FactoryLane] = []
    /// Files that are there but could not be read.
    var problems: [FactoryProblem] = []

    var id: String { configPath }

    /// The harnesses the factory uses: the one beside it, then any a lane names.
    var harnessNames: [String] {
        var names = [harness].compactMap { $0 }
        for name in lanes.compactMap(\.harness) where !names.contains(name) { names.append(name) }
        return names
    }
}

struct FactoryProblem: Equatable, Sendable, Identifiable {
    let file: String
    let reason: String

    var id: String { file }
}

/// One lane with the file's `defaults` applied, as ynf applies them.
struct FactoryLane: Equatable, Sendable, Identifiable {
    struct Intake: Equatable, Sendable {
        enum Source: String, Sendable {
            case github = "GitHub"
            case jira = "JIRA"
            case githubWebhook = "GitHub webhook"
            case jiraWebhook = "JIRA webhook"
            case topic = "Topic"
        }

        let source: Source
        let query: String
        let every: String?

        /// The query without the terms every search repeats (`repo:`, `is:`),
        /// for a narrow list. The whole query when nothing else is left.
        var shortQuery: String {
            let terms = Self.terms(query).filter { !$0.hasPrefix("repo:") && !$0.hasPrefix("is:") }
            if terms.isEmpty { return query.isEmpty ? source.rawValue : query }
            return terms.joined(separator: " ")
        }

        /// Splits on spaces outside double quotes.
        private static func terms(_ query: String) -> [String] {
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
            return current.isEmpty ? terms : terms + [current]
        }
    }

    /// What ynf does for one outcome, in ynf's own words.
    struct Outcome: Equatable, Sendable, Identifiable {
        let name: String
        let reaction: String

        var id: String { name }
    }

    struct LabelChange: Equatable, Sendable, Identifiable {
        let event: String
        let add: [String]
        let remove: [String]

        var id: String { event }
    }

    let name: String
    let enabled: Bool
    var intake: [Intake] = []
    var executor: String
    var image: String?
    var harness: String?
    /// Whether the lane runs an agent through ynh, rather than its own command.
    var usesYnh = true
    /// The vendor the lane names; nil when it leaves the choice to ynf.
    var vendor: String?
    var model: String?
    var focus: String?
    var profile: String?
    /// Names of the environment variables handed to the agent, never values.
    var env: [String] = []
    var allowedHosts: [String] = []
    var attempts: Int
    var maxOpenProposals: Int?
    /// The lane's budgets in ynf's own words, such as `max_turns 40`.
    var budgets: [String] = []
    var draft: Bool
    var allowedPaths: [String] = []
    var protectedPaths: [String] = []
    var outcomes: [Outcome] = []
    var labels: [LabelChange] = []

    var id: String { name }
}
