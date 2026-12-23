import Foundation

/// When ynr was asked, and the sessions ynh listed just before. A session that
/// has gone since then has ended, and ynr hasn't been asked how.
public struct YnrReadMoment: Equatable, Sendable {
    public let at: Date
    public let running: [YnhSession]

    public init(at: Date, running: [YnhSession]) {
        self.at = at
        self.running = running
    }
}

/// Puts ynr's sessions and the ones ynh lists side by side: ynr knows how a
/// session went, and only ynh knows which are alive.
///
/// The two give a session different ids, so they are paired by seat and start
/// time, nearest first. Each is used once, so two sessions of a seat started
/// within a minute stay two.
public struct YnrPresence {
    /// Sessions ynr has no row for: running now, or running when it was asked
    /// and gone since.
    public let unrecorded: [YnrSession]

    /// By session id, the running session it is.
    private let live: [String: YnhSession]
    /// The ids of ynr's sessions that were running when it was asked.
    private let wasLive: Set<String>
    private let readAt: Date?
    /// Whether ynh could be asked what is running now.
    private let isKnown: Bool

    /// `running` is what ynh listed at `asOf`, nil when it can't be asked.
    /// `fits` can rule out a pair for reasons other than seat and time.
    public init(
        sessions: [YnrSession], running: [YnhSession]?, asOf: Date? = nil, read: YnrReadMoment? = nil,
        fits: (YnrSession, YnhSession) -> Bool = { _, _ in true }
    ) {
        readAt = read?.at
        isKnown = running != nil
        guard let running else {
            (unrecorded, live, wasLive) = ([], [:], [])
            return
        }
        let runningNow = running.filter(\.isRunning)
        let atRead = (read?.running ?? []).filter(\.isRunning)
        let before = Self.pair(sessions, with: atRead, asOf: read?.at, fits: fits)
        // A session already known as another one isn't the one just started.
        let now = Self.pair(sessions, with: runningNow, asOf: asOf) { session, candidate in
            before[session.id].map { $0.address == candidate.address } ?? fits(session, candidate)
        }

        let listed = Set(runningNow.map(\.address))
        let everyone = runningNow + atRead.filter { !listed.contains($0.address) }
        let claimed = Set(now.values.map(\.address)).union(before.values.map(\.address))
        let extra = everyone.filter { $0.startedAt != nil && !claimed.contains($0.address) }
        unrecorded = extra.compactMap { session in
            guard let start = session.startedAt else { return nil }
            let parent = session.parentAddress.flatMap { address in everyone.first { $0.address == address } }
            return YnrSession(
                id: session.address, seatCommand: session.seatCommand, startedBy: parent?.seatCommand,
                item: session.bead, startedAt: start,
                lastSeenAt: listed.contains(session.address) ? nil : read?.at,
                outcome: listed.contains(session.address) ? "(open)" : "", isRecorded: false)
        }
        live = now.merging(extra.map { ($0.address, $0) }) { paired, _ in paired }
        wasLive = Set(before.keys)
    }

    /// What ynh lists, or listed, for `session`.
    public func listing(of session: YnrSession) -> YnhSession? { live[session.id] }

    /// How `session` stands, with the last time it is known to have been alive.
    ///
    /// ynh's word wins on whether it is running, once it has had time to list
    /// it. ynh is asked more often than ynr, so one that was alive when ynr was
    /// asked and has gone since has ended; only a later read can say that it
    /// recorded no end.
    public func resolve(_ session: YnrSession, now: Date) -> (session: YnrSession, state: YnrSessionState) {
        guard isKnown, session.isRecorded, session.endedAt == nil,
            now.timeIntervalSince(session.startedAt) > Self.listingTime
        else { return (session, session.recordedState) }
        if live[session.id] != nil { return (session, .open) }
        guard let readAt,
            wasLive.contains(session.id) || readAt.timeIntervalSince(session.startedAt) <= Self.listingTime
        else { return (session, .noEndRecorded) }
        return (session.alive(at: readAt), .ended)
    }

    // MARK: Pairing

    /// How far apart ynh and the session's own record can put its start.
    static let startTolerance: TimeInterval = 60
    /// How long ynh is given to list a session that has started.
    static let listingTime: TimeInterval = 2 * startTolerance

    private struct Candidate {
        let gap: TimeInterval
        let session: String
        let live: YnhSession
    }

    /// A session that had ended by `asOf`, when `running` was listed, isn't one
    /// of them.
    private static func pair(
        _ sessions: [YnrSession], with running: [YnhSession], asOf: Date?, fits: (YnrSession, YnhSession) -> Bool
    ) -> [String: YnhSession] {
        guard !running.isEmpty else { return [:] }
        var candidates: [Candidate] = []
        for session in sessions {
            if let ended = session.endedAt, ended < asOf ?? .distantFuture { continue }
            for live in running where live.seatCommand == session.seatCommand {
                guard let start = live.startedAt else { continue }
                let gap = abs(start.timeIntervalSince(session.startedAt))
                if gap <= startTolerance, fits(session, live) {
                    candidates.append(Candidate(gap: gap, session: session.id, live: live))
                }
            }
        }
        var paired: [String: YnhSession] = [:]
        var taken: Set<String> = []
        for candidate in candidates.sorted(by: { $0.gap < $1.gap })
        where paired[candidate.session] == nil && taken.insert(candidate.live.address).inserted {
            paired[candidate.session] = candidate.live
        }
        return paired
    }
}
