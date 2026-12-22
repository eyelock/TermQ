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
    let lastRun: LastRun?
    let updated: String

    enum CodingKeys: String, CodingKey {
        case key, lane, ticket, forge, repo, number, state, reason, pr, updated
        case lastRun = "last_run"
    }

    var id: String { key }

    /// What went wrong or where it stands. While it waits for a person that is
    /// the last run's own account; a retried ticket still carries the old one.
    var account: String? { (canRetry ? lastRun?.detail?.nonEmpty : nil) ?? reason?.nonEmpty }

    /// Whether it waits for a person, so it can be retried.
    var canRetry: Bool { state == "escalated" || state == "quarantined" }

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
}

/// The command that runs a lane, for a shell that has the model's key. TermQ
/// never holds that key, so it doesn't start runs itself.
enum FactoryCommand {
    static func sweep(lane: String) -> String {
        "ynf -v sweep --until-settled --lane '\(lane.replacingOccurrences(of: "'", with: "'\\''"))'"
    }
}
