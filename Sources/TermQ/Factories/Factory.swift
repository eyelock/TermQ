import Foundation

/// A ynf factory found in a repository's working tree: the folder holding its
/// `factory.yaml` and `lanes.yaml`, and what they say. TermQ only reads it.
struct Factory: Equatable, Sendable, Identifiable {
    /// The factory's folder name, or the repository's when it is at the root.
    var name: String
    /// What `factory.yaml` calls it and says it is for.
    var title: String?
    var summary: String?
    /// The folder holding the factory (not its config folder).
    let path: String
    /// `path` relative to the repository; `"."` at the root.
    let relativePath: String
    /// The folder with `factory.yaml` and `lanes.yaml`.
    var configPath: String
    /// Repositories the factory works on, as `factory.yaml` lists them.
    var repos: [String] = []
    /// The harness kept beside the factory, if there is one.
    var harness: FactoryHarness?
    /// The branch of the worktree it was found in, when the repository's own
    /// checkout doesn't have it.
    var branch: String?
    /// Whether that worktree is kept outside the repository's own worktree
    /// folder, as an agent's scratch copy is.
    var isScratch = false
    /// The branch of the repository's own checkout, when this is in it.
    var checkoutBranch: String?
    var lanes: [FactoryLane] = []
    /// The fingerprint of `lanes.yaml` as ynf showed it, when ynf can edit it.
    var lanesFingerprint: String?
    /// Files that are there but could not be read.
    var problems: [FactoryProblem] = []

    var id: String { configPath }

    var displayName: String { title ?? name }

    /// The branch it is on, wherever it is.
    var onBranch: String? { branch ?? checkoutBranch }

    /// The vendor ynf starts for an agent lane that names none, whatever the
    /// harness says.
    static let ynfDefaultVendor = "claude"

    /// Whether it is the same factory with the same contents, wherever it is.
    func saysTheSame(as other: Factory) -> Bool {
        relativePath == other.relativePath && title == other.title && summary == other.summary
            && repos == other.repos && harness == other.harness
            && lanes == other.lanes && problems == other.problems
    }

    /// One of each set of copies that say the same: the first of them that
    /// `preferred` names, else the first, in the order given.
    static func distinct(_ copies: [Factory], preferring preferred: [(Factory) -> Bool]) -> [Factory] {
        var sets: [[Factory]] = []
        for copy in copies {
            if let index = sets.firstIndex(where: { $0[0].saysTheSame(as: copy) }) {
                sets[index].append(copy)
            } else {
                sets.append([copy])
            }
        }
        return sets.map { set in
            preferred.lazy.compactMap { set.first(where: $0) }.first ?? set[0]
        }
    }

    /// The harnesses the factory uses: the one beside it, then any a lane names.
    var harnessNames: [String] {
        var names = [harness?.name].compactMap { $0 }
        for name in lanes.compactMap(harnessName(of:)) where !names.contains(name) { names.append(name) }
        return names
    }
}

struct FactoryHarness: Equatable, Sendable, Decodable {
    let name: String
    let description: String?
    let defaultVendor: String?

    enum CodingKeys: String, CodingKey {
        case name, description
        case defaultVendor = "default_vendor"
    }
}

/// Something in a factory's files worth a look before it runs.
enum FactoryIssue: Equatable, Sendable, Hashable {
    case unreadable(file: String)
    /// ynf reads the file and finds it wrong.
    case invalid(file: String)
    /// The lane hands the agent a key without saying which vendor it is for.
    case keyWithoutVendor(lane: String)
    /// Lanes that are on and have the same search, so go for the same work.
    case sameSearch(lanes: [String])
}

extension Factory {
    var issues: [FactoryIssue] {
        let unreadable = problems.map {
            $0.isInvalid ? FactoryIssue.invalid(file: $0.file) : .unreadable(file: $0.file)
        }
        let keys = lanes.filter(\.passesKeyWithoutVendor).map { FactoryIssue.keyWithoutVendor(lane: $0.name) }
        var searches: [String: [String]] = [:]
        for lane in lanes where lane.enabled {
            for query in Set(lane.intake.map(\.query)) where !query.isEmpty {
                searches["\(lane.adopts) \(query)", default: []].append(lane.name)
            }
        }
        let shared = Set(searches.values.filter { $0.count > 1 })
            .sorted { $0.joined() < $1.joined() }
            .map { FactoryIssue.sameSearch(lanes: $0) }
        return unreadable + keys + shared
    }

    /// The vendor an agent lane runs.
    func vendor(of lane: FactoryLane) -> String? {
        lane.usesYnh ? lane.vendor ?? (lane.isOverride ? nil : Self.ynfDefaultVendor) : nil
    }

    /// The harness a lane runs, by name where it is the one beside the factory.
    func harnessName(of lane: FactoryLane) -> String? {
        usesOwnHarness(lane) ? harness?.name ?? lane.harness : lane.harness
    }

    /// `.` is the harness at the top of the repository, so it is the one beside
    /// a factory only when the factory is there too.
    private func usesOwnHarness(_ lane: FactoryLane) -> Bool {
        lane.harness == nil || (lane.harness == "." && relativePath == ".")
    }

    /// Every vendor its lanes run, by name.
    var vendors: [String] { Set(lanes.compactMap(vendor(of:))).sorted() }

    /// Every ticket system its lanes read, by name.
    var sources: [String] { Set(lanes.flatMap(\.intake).map(\.source.system)).sorted() }
}

struct FactoryProblem: Equatable, Sendable, Identifiable {
    let file: String
    let reason: String
    var isInvalid = false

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
            case tracker = "Tracker"

            /// The system behind it, whichever way work arrives from there.
            var system: String {
                switch self {
                case .github, .githubWebhook: return Source.github.rawValue
                case .jira, .jiraWebhook: return Source.jira.rawValue
                case .topic, .tracker: return rawValue
                }
            }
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
    /// Whether it takes over pull requests that exist, rather than tickets.
    var adopts = false
    var intake: [Intake] = []
    var executor: String
    var image: String?
    var harness: String?
    /// Whether the lane runs an agent through ynh, rather than its own command.
    var usesYnh = true
    /// The vendor the lane names; nil when it leaves the choice to ynf.
    var vendor: String?
    var model: String?
    var effort: String?
    /// The vendors a ticket may be started with, when the lane lists any.
    var allowedVendors: [String] = []
    /// Only overrides a lane in the configuration repository, as far as ynf can tell.
    var isOverride = false
    var focus: String?
    var profile: String?
    /// Names of the environment variables handed to the agent, never values.
    var env: [String] = []
    /// The names the lane hands over only to the vendor it runs.
    var vendorEnv: [String] = []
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

    var passesKeyWithoutVendor: Bool {
        usesYnh && !isOverride && vendor == nil && env.contains { $0.hasSuffix("_API_KEY") }
    }
}
