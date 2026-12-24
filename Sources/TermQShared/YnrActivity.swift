import Foundation

/// How a session stands, for the activity views.
public enum YnrSessionState: Hashable, Sendable {
    case open
    case ended
    /// Its harness exited with an error.
    case failed
    /// Forced to quit, which can be the system short of memory.
    case killed
    /// Ended by a signal: stopped, or its terminal was closed.
    case stopped
    /// ynh refused to launch it.
    case didNotStart
    /// It started, and nothing says it ended.
    case noEndRecorded

    /// Worth pointing out to the human, most pressing first.
    public static let notable: [YnrSessionState] = [.didNotStart, .failed, .killed, .noEndRecorded]
}

/// One session of a seat: a row of `ynr query sessions --format json`.
public struct YnrSession: Equatable, Sendable, Identifiable {
    public let id: String
    /// The seat command, however ynh spelled the harness.
    public let seatCommand: String
    /// The seat of the session that started this one, when ynr knows it.
    public let startedBy: String?
    /// The id of the session that started this one, when ynr knows it.
    public let parentId: String?
    public let item: String?
    public let startedAt: Date
    public let endedAt: Date?
    public private(set) var lastSeenAt: Date
    /// As ynr gives it: `exited`, `failed`, `(open)`, `(stale)` and so on.
    public let outcome: String
    public let exitCode: Int?
    public let requests: Int?
    public let inputTokens: Int?
    public let outputTokens: Int?
    public let costUSD: Double?
    public let modelSeconds: Double?
    public let toolSeconds: Double?
    public let waitingSeconds: Double?
    /// The run's labels, such as `wheelhouse:harbour`.
    public let labels: [String: String]
    /// Whether ynr has it. One that only ynh lists has no timeline to read.
    public let isRecorded: Bool

    public init(
        id: String, seatCommand: String, startedBy: String? = nil, item: String? = nil, startedAt: Date,
        endedAt: Date? = nil, lastSeenAt: Date? = nil, outcome: String, exitCode: Int? = nil, requests: Int? = nil,
        inputTokens: Int? = nil, outputTokens: Int? = nil, costUSD: Double? = nil, modelSeconds: Double? = nil,
        toolSeconds: Double? = nil, waitingSeconds: Double? = nil, labels: [String: String] = [:],
        isRecorded: Bool = true, parentId: String? = nil
    ) {
        self.id = id
        self.seatCommand = seatCommand
        self.startedBy = startedBy
        self.parentId = parentId
        self.item = item
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.lastSeenAt = lastSeenAt ?? endedAt ?? startedAt
        self.outcome = outcome
        self.exitCode = exitCode
        self.requests = requests
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.costUSD = costUSD
        self.modelSeconds = modelSeconds
        self.toolSeconds = toolSeconds
        self.waitingSeconds = waitingSeconds
        self.labels = labels
        self.isRecorded = isRecorded
    }

    /// Whether the vendor's own records say where the time went.
    public var hasBreakdown: Bool { modelSeconds != nil || toolSeconds != nil }

    /// This session, known to have still been alive at `date`.
    func alive(at date: Date) -> YnrSession {
        var copy = self
        copy.lastSeenAt = max(lastSeenAt, date)
        return copy
    }

    /// How its own record says it stands.
    var recordedState: YnrSessionState {
        switch outcome {
        // Without the vendor's telemetry ynr can't tell when one goes quiet.
        case "(open)", "(open, no telemetry)": return .open
        case "(stale)": return .noEndRecorded
        // A harness that catches a signal and exits gives 128 plus its number,
        // which reads as a failure though something else ended it.
        case "failed":
            switch exitCode {
            case 130, 143: return .stopped  // interrupted, terminated
            case 137: return .killed
            default: return .failed
            }
        case "signalled": return .stopped
        case "refused": return .didNotStart
        default: return .ended
        }
    }

    /// When the session's bar ends: its end, now while it is open, else when
    /// it was last heard from.
    public func effectiveEnd(state: YnrSessionState, now: Date) -> Date {
        if let endedAt { return endedAt }
        return state == .open ? max(now, startedAt) : lastSeenAt
    }

    /// How long it ran inside the window that starts at `since`.
    public func duration(since: Date = .distantPast, state: YnrSessionState, now: Date) -> TimeInterval {
        max(0, effectiveEnd(state: state, now: now).timeIntervalSince(max(startedAt, since)))
    }
}

/// How far back the activity views look.
public enum YnrWindow: String, CaseIterable, Sendable {
    case today
    case week
    case month

    /// The start of the window: midnight, today or some days ago.
    public func start(now: Date, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        switch self {
        case .today: return today
        case .week: return calendar.date(byAdding: .day, value: -6, to: today) ?? today
        case .month: return calendar.date(byAdding: .day, value: -29, to: today) ?? today
        }
    }
}

/// Reads what seats did from ynr, with the `ynr` command. ynr reads its own
/// spool and store; TermQ only reads its answer.
public enum YnrActivity {
    public enum Outcome<Value: Sendable>: Sendable {
        case loaded(Value)
        case notInstalled
        /// This ynr has no such query.
        case needsNewerYnr
        case failed(String)
    }

    // MARK: Parsing

    /// The rows of a `ynr query … --format json` answer.
    static func rows(_ data: Data) -> [[String: Any]]? {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        return object["rows"] as? [[String: Any]]
    }

    /// A row with no start is left out: ynr knows neither when it started nor
    /// whose it is.
    public static func parseSessions(_ data: Data) -> [YnrSession]? {
        guard let rows = rows(data) else { return nil }
        let dates = ToolDateParser()
        return rows.compactMap { row in
            guard let id = row["session"] as? String, !id.isEmpty,
                let started = (row["started"] as? String).flatMap(dates.date)
            else { return nil }
            let parent = (row["parent_seat"] as? String).map(YnhPresence.seatCommand(forHarness:))
            return YnrSession(
                id: id,
                seatCommand: YnhPresence.seatCommand(forHarness: row["seat"] as? String ?? ""),
                startedBy: parent.flatMap { $0.isEmpty ? nil : $0 },
                item: row["item"] as? String,
                startedAt: started,
                endedAt: (row["ended"] as? String).flatMap(dates.date),
                lastSeenAt: (row["last_seen"] as? String).flatMap(dates.date),
                outcome: row["outcome"] as? String ?? "",
                exitCode: int(row["exit_code"]),
                requests: int(row["requests"]),
                inputTokens: int(row["input_tokens"]),
                outputTokens: int(row["output_tokens"]),
                costUSD: double(row["cost_usd"]),
                modelSeconds: double(row["model_s"]),
                toolSeconds: double(row["tool_s"]),
                waitingSeconds: double(row["waiting_s"]),
                labels: labels(row["labels"] as? String ?? ""),
                parentId: (row["parent"] as? String).flatMap { $0.isEmpty ? nil : $0 })
        }
    }

    private static func int(_ value: Any?) -> Int? { (value as? NSNumber)?.intValue }
    private static func double(_ value: Any?) -> Double? { (value as? NSNumber)?.doubleValue }

    /// `seat:rook,wheelhouse:harbour` as a dictionary.
    private static func labels(_ text: String) -> [String: String] {
        var found: [String: String] = [:]
        for pair in text.split(separator: ",") {
            let parts = pair.split(separator: ":", maxSplits: 1)
            if parts.count == 2 { found[String(parts[0])] = String(parts[1]) }
        }
        return found
    }

    /// The sessions of `wheelhouse`'s seats. A session that says which
    /// Wheelhouse it is from must match; one that doesn't is matched by seat.
    public static func sessions(_ sessions: [YnrSession], in wheelhouse: Wheelhouse) -> [YnrSession] {
        let commands = Set(wheelhouse.seats.map(\.command))
        let label = wheelhouse.label
        return sessions.filter { session in
            guard commands.contains(session.seatCommand) else { return false }
            guard let label, let theirs = session.labels["wheelhouse"] else { return true }
            return theirs == label
        }
    }

    // MARK: Running ynr

    /// Where `ynr` usually lives, a development build first.
    public static var ynrCandidates: [String] {
        ["\(NSHomeDirectory())/.ynr/bin/ynr", "/opt/homebrew/bin/ynr", "/usr/local/bin/ynr"]
    }

    static let timeout: TimeInterval = 90

    /// Every session on this machine that ran since `since`.
    public static func fetchSessions(since: Date) async -> Outcome<[YnrSession]> {
        await query(["sessions"], since: since, parse: parseSessions)
    }

    /// What one session recorded.
    public static func fetchTimeline(of session: YnrSession) async -> Outcome<[YnrTimelineEntry]> {
        guard isSessionId(session.id) else { return .failed("not a session id") }
        return await query(["session", session.id], since: session.startedAt.addingTimeInterval(-60)) {
            YnrTimeline.parse($0, session: session.id)
        }
    }

    /// Letters, digits and dashes only, so an id can't be taken for a flag.
    static func isSessionId(_ id: String) -> Bool {
        !id.isEmpty && !id.hasPrefix("-") && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
    }

    private static func query<Value: Sendable>(
        _ arguments: [String], since: Date, parse: @Sendable (Data) -> Value?
    ) async -> Outcome<Value> {
        guard let ynr = ynrCandidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            return .notInstalled
        }
        let start = ISO8601DateFormatter().string(from: since)
        do {
            let result = try await StackProcessRunner.run(
                ynr, ["query"] + arguments + ["--since", start, "--format", "json"], cwd: nil,
                env: await ToolEnvironment.environment(for: ynr), timeout: timeout, terminateOnCancel: true)
            return outcome(of: result, parse: parse)
        } catch {
            return .failed(StackProcessError.describe(error, command: "ynr query", timeout: timeout))
        }
    }

    static func outcome<Value: Sendable>(
        of result: StackProcessResult, parse: (Data) -> Value?
    ) -> Outcome<Value> {
        if result.exitCode == 0, let value = parse(Data(result.stdout.utf8)) { return .loaded(value) }
        let message = result.stderr.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        if message.contains("no query \"") { return .needsNewerYnr }
        return .failed(message.isEmpty ? "ynr query exited with status \(result.exitCode)" : message)
    }
}

// MARK: - Summaries

/// What the activity view says about a set of sessions.
public struct YnrSummary: Equatable, Sendable {
    public let open: Int
    public let sessions: Int
    public let time: TimeInterval
    /// Nil when no session reported a cost.
    public let costUSD: Double?

    public init(sessions: [(session: YnrSession, state: YnrSessionState)], since: Date, now: Date) {
        open = sessions.filter { $0.state == .open }.count
        self.sessions = sessions.count
        time = sessions.reduce(0) { $0 + $1.session.duration(since: since, state: $1.state, now: now) }
        let costs = sessions.compactMap(\.session.costUSD)
        costUSD = costs.isEmpty ? nil : costs.reduce(0, +)
    }
}
