import Foundation

// The parts of ynf's `factory.yaml` and `lanes.yaml` that TermQ shows. Keys it
// doesn't know are ignored, so a newer ynf's files still load.

struct FactoryFile: Decodable {
    let title: String?
    let description: String?
    let repos: [String]?
}

struct LanesFile: Decodable {
    let defaults: LaneSettings?
    let lanes: [String: LaneSettings]?
}

/// A lane, or the file's `defaults`, which use a subset of the same keys.
struct LaneSettings: Decodable {
    struct Intake: Decodable {
        struct GitHubWebhook: Decodable {
            let labels: [String]?
            let repos: [String]?
        }

        struct JiraWebhook: Decodable {
            let jql: String?
        }

        struct Topic: Decodable {
            let url: String?
        }

        let githubSearch: String?
        let jiraSearch: String?
        let githubWebhook: GitHubWebhook?
        let jiraWebhook: JiraWebhook?
        let topic: Topic?
        /// The name of a tracker the factory declares, which finds the work itself.
        let tracker: String?
        let every: String?

        enum CodingKeys: String, CodingKey {
            case githubSearch = "github.search"
            case jiraSearch = "jira.search"
            case githubWebhook = "github.webhook"
            case jiraWebhook = "jira.webhook"
            case topic, tracker, every
        }

        /// What the entry listens to; nil for a kind TermQ doesn't know.
        var source: FactoryLane.Intake? {
            if let query = githubSearch { return .init(source: .github, query: query, every: every) }
            if let query = jiraSearch { return .init(source: .jira, query: query, every: every) }
            if let hook = githubWebhook {
                let terms = (hook.repos ?? []).map { "repo:\($0)" } + (hook.labels ?? []).map { "label:\"\($0)\"" }
                return .init(source: .githubWebhook, query: terms.joined(separator: " "), every: nil)
            }
            if let hook = jiraWebhook { return .init(source: .jiraWebhook, query: hook.jql ?? "", every: nil) }
            if let tracker { return .init(source: .tracker, query: tracker, every: every) }
            if let topic { return .init(source: .topic, query: topic.url ?? "", every: nil) }
            return nil
        }
    }

    struct Egress: Decodable {
        let allow: [String]?
    }

    struct Budgets: Decodable {
        let maxTurns: Int?
        let maxTokens: Int?
        let maxWall: String?

        enum CodingKeys: String, CodingKey {
            case maxTurns = "max_turns"
            case maxTokens = "max_tokens"
            case maxWall = "max_wall"
        }
    }

    struct Ynh: Decodable {
        let harness: String?
        let vendor: String?
        let model: String?
        let effort: String?
        let vendors: [String: AllowedVendor]?
        let focus: String?
        let profile: String?
        let budgets: Budgets?
    }

    struct AllowedVendor: Decodable {
        let env: [String]?
    }

    struct Command: Decodable {
        let image: String?
    }

    struct Run: Decodable {
        let runner: String?
        let executor: String?
        let image: String?
        let env: [String]?
        let egress: Egress?
        let ynh: Ynh?
        let command: Command?
    }

    struct PullRequest: Decodable {
        let draft: Bool?
        let allowedPaths: [String]?
        let protectedPaths: [String]?

        enum CodingKeys: String, CodingKey {
            case draft
            case allowedPaths = "allowed_paths"
            case protectedPaths = "protected_paths"
        }
    }

    struct Stop: Decodable {
        let maxOpenProposals: Int?

        enum CodingKeys: String, CodingKey {
            case maxOpenProposals = "max_open_proposals"
        }
    }

    struct LabelChange: Decodable {
        let add: [String]?
        let remove: [String]?
    }

    /// ynf's three shapes: an action, a retry then an action, or a resume.
    struct Reaction: Decodable {
        let text: String

        private enum CodingKeys: String, CodingKey {
            case retry, then, max
            case resumeWith = "resume_with"
        }

        init(from decoder: Decoder) throws {
            if let action = try? decoder.singleValueContainer().decode(String.self) {
                text = action
                return
            }
            let container = try decoder.container(keyedBy: CodingKeys.self)
            var parts: [String] = []
            if let retry = try container.decodeIfPresent(Int.self, forKey: .retry) { parts.append("retry: \(retry)") }
            if let then = try container.decodeIfPresent(String.self, forKey: .then) { parts.append("then: \(then)") }
            if let resume = try container.decodeIfPresent(String.self, forKey: .resumeWith) {
                parts.append("resume_with: \(resume)")
            }
            if let max = try container.decodeIfPresent(Int.self, forKey: .max) { parts.append("max: \(max)") }
            text = parts.joined(separator: ", ")
        }
    }

    var kind: String?
    var enabled: Bool?
    var intake: [Intake]?
    var run: Run?
    var when: [String: Reaction]?
    var pr: PullRequest?
    var stop: Stop?
    var executor: String?
    var attempts: Int?
    var egress: Egress?
    /// The vendor, model and effort `defaults` gives agent lanes.
    var ynh: Ynh?
    var labels: [String: LabelChange]?
}

extension FactoryLane {
    /// The order an item meets ynf's label events in.
    private static let labelEvents = ["on_claim", "on_propose", "on_review", "on_escalate", "on_done"]

    /// Applies `defaults` the way ynf does: a lane's own value wins, `stop` is
    /// taken whole, and ynf's built-in values fill the rest.
    init(name: String, lane: LaneSettings, defaults: LaneSettings?) {
        let run = lane.run
        // As ynf picks a runner: the one named, else ynh when it has a block.
        let usesCommand = run?.runner == "command" || (run?.runner == nil && run?.ynh == nil && run?.command != nil)
        let ynh = usesCommand ? nil : run?.ynh
        let stop = lane.stop ?? defaults?.stop
        let commandImage = usesCommand ? run?.command?.image : nil

        self.name = name
        enabled = lane.enabled ?? true
        adopts = lane.kind == "adopt"
        intake = (lane.intake ?? []).compactMap(\.source)
        executor = run?.executor ?? lane.executor ?? defaults?.executor ?? "docker"
        image = commandImage ?? run?.image
        usesYnh = !usesCommand
        harness = ynh?.harness
        vendor = usesCommand ? nil : ynh?.vendor ?? defaults?.ynh?.vendor
        model = usesCommand ? nil : ynh?.model ?? defaults?.ynh?.model
        effort = usesCommand ? nil : ynh?.effort ?? defaults?.ynh?.effort
        allowedVendors = (ynh?.vendors?.keys).map { $0.sorted() } ?? []
        focus = ynh?.focus
        profile = ynh?.profile
        env = run?.env ?? []
        vendorEnv = ynh?.vendors?[vendor ?? Factory.ynfDefaultVendor]?.env ?? []
        allowedHosts = (run?.egress ?? defaults?.egress)?.allow ?? []
        attempts = lane.attempts ?? defaults?.attempts ?? 3
        maxOpenProposals = stop?.maxOpenProposals
        budgets = [
            ynh?.budgets?.maxTurns.map { "max_turns \($0)" },
            ynh?.budgets?.maxTokens.map { "max_tokens \($0)" },
            ynh?.budgets?.maxWall.map { "max_wall \($0)" },
        ].compactMap { $0 }
        draft = lane.pr?.draft ?? defaults?.pr?.draft ?? true
        allowedPaths = lane.pr?.allowedPaths ?? defaults?.pr?.allowedPaths ?? []
        protectedPaths = lane.pr?.protectedPaths ?? defaults?.pr?.protectedPaths ?? []
        // Success first, then the rest by name.
        outcomes = (lane.when ?? [:])
            .map { Outcome(name: $0.key, reaction: $0.value.text) }
            .sorted { ($0.name != "converged" ? 1 : 0, $0.name) < ($1.name != "converged" ? 1 : 0, $1.name) }
        labels = Self.labelEvents.compactMap { event in
            guard let change = lane.labels?[event] ?? defaults?.labels?[event] else { return nil }
            return LabelChange(event: event, add: change.add ?? [], remove: change.remove ?? [])
        }
    }
}
