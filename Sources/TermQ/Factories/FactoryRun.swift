import Foundation

/// One ticket ynf has taken on, as `ynf items ls` reports it. States, reasons
/// and outcomes are ynf's own words.
struct FactoryRun: Decodable, Equatable, Sendable, Identifiable {
    struct Ticket: Decodable, Equatable, Sendable {
        let host: String
        let key: String
    }

    struct LastRun: Decodable, Equatable, Sendable {
        let outcome: String?
        let detail: String?
    }

    let key: String
    let lane: String
    let ticket: Ticket
    let forge: String
    let repo: String
    /// The issue or pull request number, when the ticket is one.
    let number: Int?
    let state: String
    let reason: String?
    let pr: Int?
    /// The branch ynf works on; on the forge once there is a pull request.
    var branch: String?
    let lastRun: LastRun?
    let updated: String
    /// The config file it was listed with; nil for ynf's default.
    var config: String?

    enum CodingKeys: String, CodingKey {
        case key, lane, ticket, forge, repo, number, state, reason, pr, branch, updated
        case lastRun = "last_run"
    }

    /// Two configs may know the same ticket.
    var id: String { "\(config ?? "")|\(key)" }

    /// What went wrong or where it stands. While it waits for a person that is
    /// the last run's own account; a retried ticket still carries the old one.
    var account: String? { (canRetry ? lastRun?.detail?.nonEmpty : nil) ?? reason?.nonEmpty }

    /// Whether it waits for a person, so it can be retried.
    var canRetry: Bool { state == "escalated" || state == "quarantined" }

    /// Started from a typed task, so its ticket has nothing to name or open.
    var isTyped: Bool { ticket.host == "adhoc" }

    /// Whether there is a branch a person can take over.
    var canTakeOver: Bool { pr != nil && branch?.nonEmpty != nil }

    var ticketURL: URL? {
        guard let number, ticket.host == forge else { return nil }
        return URL(string: "https://\(forge)/\(repo)/issues/\(number)")
    }

    var pullRequestURL: URL? {
        pr.flatMap { URL(string: "https://\(forge)/\(repo)/pull/\($0)") }
    }

    var updatedDate: Date? {
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = format.date(from: updated) { return date }
        format.formatOptions = [.withInternetDateTime]
        return format.date(from: updated)
    }
}

extension Factory {
    /// The tickets of one of its lanes, newest first. A run belongs to the
    /// factory that works on its repository.
    func runs(of lane: FactoryLane, in runs: [FactoryRun]) -> [FactoryRun] {
        runs.filter { run in
            run.lane == lane.name && repos.contains { $0 == run.repo || $0 == "\(run.forge)/\(run.repo)" }
        }
        .sorted { $0.updated > $1.updated }
    }

    /// The tickets of all its lanes, newest first.
    func runs(in runs: [FactoryRun]) -> [FactoryRun] {
        lanes.flatMap { self.runs(of: $0, in: runs) }.sorted { $0.updated > $1.updated }
    }
}

/// The parts a factory's details are split into.
enum FactoryDetailTab: CaseIterable {
    case needsYou, runs, lanes

    /// The one a factory opens at. A lane picked in the list is what was asked
    /// for; otherwise a ticket waiting for a person comes first.
    static func opening(lane: String?, waiting: Int) -> FactoryDetailTab {
        lane == nil && waiting > 0 ? .needsYou : .lanes
    }
}

/// The command that runs a lane once, in a shell that has the variables the
/// lane needs.
enum FactoryCommand {
    /// Nil for a lane name that can't safely be typed into a shell: quotes don't
    /// hold back a control character, and the name comes from a repository.
    /// `now` searches even when the lane's `every` isn't due; only a ynf that
    /// honours `every` knows the flag.
    static func sweep(
        lane: String, ynf: String = "ynf", now: Bool = false, config: String? = nil
    ) -> String? {
        let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        guard !lane.isEmpty, !lane.hasPrefix("-"), lane.unicodeScalars.allSatisfy(plain.contains),
            ![ynf, config ?? ""].joined().unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else { return nil }
        let tool = ynf == "ynf" ? ynf : quoted(ynf)
        let file = config.map { " --config \(quoted($0))" } ?? ""
        return "\(tool) -v\(file) sweep\(now ? " --now" : "") --lane \(quoted(lane))"
    }

    private static func quoted(_ text: String) -> String {
        "'\(text.replacingOccurrences(of: "'", with: "'\\''"))'"
    }
}

extension FactoryLane {
    /// The variables it needs that aren't among `set`. A shell profile may
    /// still provide them.
    func missingVariables(from set: Set<String>) -> [String] {
        Set(env + vendorEnv).subtracting(set).sorted()
    }
}
