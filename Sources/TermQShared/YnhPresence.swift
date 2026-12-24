import Foundation

/// One session of `ynh ps --json`: a harness ynh launched, or a delegate an
/// A2A endpoint answers for.
public struct YnhSession: Equatable, Sendable, Identifiable {
    public let address: String
    /// The harness as ynh printed it: `local--ynw`, `local/ynw` or `ynw`.
    public let harness: String
    /// `interactive`, `delegate`, `one-shot`, or whatever ynh adds later.
    public let mode: String
    /// `live`, `idle`, `orphaned`, `unreachable`, or whatever ynh adds later.
    public let status: String
    public let cwd: String
    /// Known only from its A2A endpoint: no process of its own.
    public let isEndpointOnly: Bool
    /// The address (`ynh:<id>`) of the session that started this one.
    public let parentAddress: String?
    public let bead: String?
    /// When the process started; nil for an endpoint-only delegate, which has
    /// none.
    public let startedAt: Date?

    public var id: String { address }

    public init(
        address: String, harness: String, mode: String, status: String, cwd: String,
        isEndpointOnly: Bool = false, parentAddress: String? = nil, bead: String? = nil,
        startedAt: Date? = nil
    ) {
        self.address = address
        self.harness = harness
        self.mode = mode
        self.status = status
        self.cwd = cwd
        self.isEndpointOnly = isEndpointOnly
        self.parentAddress = parentAddress
        self.bead = bead
        self.startedAt = startedAt
    }

    /// Has a process of its own that `ynh stop` can end. An endpoint-only
    /// delegate has none, and `ynh stop` does not stop it.
    public var isStoppable: Bool { address.hasPrefix("ynh:") && !address.hasPrefix("ynh:-") }

    /// The seat command this session is for, however ynh spelled the harness.
    public var seatCommand: String { YnhPresence.seatCommand(forHarness: harness) }

    /// Doing something now: a process is alive, or a task of the delegate is
    /// running. An orphan still has a process.
    public var isRunning: Bool { status == "live" || status == "orphaned" }
}

/// What a seat is doing according to ynh, for the seat's dot.
public struct SeatPresence: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// A session of the seat is running (any mode), or one of its tasks.
        case running
        /// Known to ynh and ready, but nothing is running.
        case attached
    }

    public let kind: Kind
    /// The seat command of the session that started it, when ynh says.
    public let startedBy: String?
    public let bead: String?
}

/// What a seat's dot says, most pressing first.
public enum SeatStatus: Equatable, Sendable {
    /// Rang the bell: the human is next.
    case needsYou
    /// Its terminal's session is running in TermQ.
    case open
    /// A session is open for it that TermQ has no terminal for. ynh can't say
    /// whether it is busy, so this does not claim work.
    case background(startedBy: String?)
    /// Checked in on a bead recently.
    case working
    /// Reachable by its A2A endpoint, with no task running.
    case connected
    /// Nothing of it is running or reachable.
    case closed

    public static func resolve(
        needsYou: Bool, hasOpenTerminal: Bool, presence: SeatPresence?, workedOnBeadRecently: Bool
    ) -> SeatStatus {
        if needsYou { return .needsYou }
        if hasOpenTerminal { return .open }
        if let presence, presence.kind == .running { return .background(startedBy: presence.startedBy) }
        if workedOnBeadRecently { return .working }
        if presence?.kind == .attached { return .connected }
        return .closed
    }
}

/// Reads ynh's presence (`ynh ps --json`) and answers "what is this seat
/// doing?". Only ynh's documented command and JSON are used.
public enum YnhPresence {
    /// `local--ynw`, `local/ynw`, `github.com--org--repo--ynw` and `ynw` are
    /// all the harness `ynw`.
    public static func seatCommand(forHarness harness: String) -> String {
        let slashed = harness.split(separator: "/").last.map(String.init) ?? harness
        let folderSafe = slashed.components(separatedBy: "--")
        return folderSafe.last.flatMap { $0.isEmpty ? nil : $0 } ?? harness
    }

    /// The sessions in `ynh ps --json` output: `{"sessions": [...]}` or a bare
    /// array. Nil when it isn't either. Rows missing an address are skipped.
    public static func parse(_ data: Data) -> [YnhSession]? {
        guard let json = try? JSONSerialization.jsonObject(with: data) else { return nil }
        let rows: [[String: Any]]
        if let object = json as? [String: Any], let list = object["sessions"] as? [[String: Any]] {
            rows = list
        } else if let list = json as? [[String: Any]] {
            rows = list
        } else {
            return nil
        }
        return rows.compactMap { row in
            guard let address = row["address"] as? String, !address.isEmpty else { return nil }
            let owner = (row["owner_session"] as? String).flatMap { $0.isEmpty ? nil : "ynh:\($0)" }
            let parent = (row["parent"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? owner
            return YnhSession(
                address: address,
                harness: row["harness"] as? String ?? "",
                mode: row["mode"] as? String ?? "",
                status: row["status"] as? String ?? "",
                cwd: row["cwd"] as? String ?? "",
                isEndpointOnly: (row["source"] as? String) == "endpoint" || address.hasPrefix("a2a:"),
                parentAddress: parent,
                bead: (row["bead"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                startedAt: (row["started_at"] as? String).flatMap(parseDate))
        }
    }

    private static func parseDate(_ text: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        guard let date = fractional.date(from: text) ?? plain.date(from: text) else { return nil }
        // ynh writes the zero time for "no start time".
        return date.timeIntervalSince1970 > 0 ? date : nil
    }

    /// Whether `cwd` is the Wheelhouse `root` or inside it.
    public static func isWithin(_ cwd: String, root: String) -> Bool {
        let folder = normalized(cwd)
        let base = normalized(root)
        guard !folder.isEmpty, !base.isEmpty else { return false }
        return folder == base || folder.hasPrefix(base + "/")
    }

    private static func normalized(_ path: String) -> String {
        guard !path.isEmpty else { return "" }
        return URL(fileURLWithPath: path).standardizedFileURL.path
    }

    /// The seat's sessions that have a process to stop, newest first.
    public static func stoppableSessions(
        of seatCommand: String, root: String, in sessions: [YnhSession]
    )
        -> [YnhSession]
    {
        sessions
            .filter { $0.seatCommand == seatCommand && isWithin($0.cwd, root: root) && $0.isStoppable }
            .sorted { ($0.startedAt ?? .distantPast) > ($1.startedAt ?? .distantPast) }
    }

    /// The seat's presence among `sessions`: nil when ynh knows nothing of it
    /// in this Wheelhouse. A running session wins over an idle one.
    public static func presence(of seatCommand: String, root: String, in sessions: [YnhSession]) -> SeatPresence? {
        let mine = sessions.filter {
            $0.seatCommand == seatCommand && isWithin($0.cwd, root: root) && $0.status != "unreachable"
        }
        guard !mine.isEmpty else { return nil }
        let chosen = mine.first(where: \.isRunning) ?? mine[0]
        let parent = chosen.parentAddress.flatMap { address in sessions.first { $0.address == address } }
        return SeatPresence(
            kind: chosen.isRunning ? .running : .attached, startedBy: parent?.seatCommand, bead: chosen.bead)
    }

    // MARK: - Reading

    /// Where `ynh` usually lives, a development build in `~/.ynh/bin` first.
    public static var ynhCandidates: [String] {
        ["\(NSHomeDirectory())/.ynh/bin/ynh", "/opt/homebrew/bin/ynh", "/usr/local/bin/ynh"]
    }

    public static func findYnh(candidates: [String] = ynhCandidates) -> String? {
        candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// How long a delegate is given to finish its step before `ynh stop`
    /// ends it. ynh's own default is five minutes, too long for a button.
    public static let stopGraceSeconds = 30

    /// Runs `ynh stop` on the session at `address`. Nil on success, else what
    /// went wrong. Only a `ynh:` address is accepted, so nothing read from
    /// `ynh ps` can be taken for a flag.
    public static func stop(address: String) async -> String? {
        guard address.hasPrefix("ynh:"), !address.hasPrefix("ynh:-") else { return "not a session ynh can stop" }
        guard let ynh = findYnh() else { return "ynh not found" }
        do {
            let result = try await StackProcessRunner.run(
                ynh, ["stop", "--grace", String(stopGraceSeconds), address], cwd: nil,
                env: await ToolEnvironment.environment(for: ynh))
            guard result.exitCode != 0 else { return nil }
            let message = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return message.isEmpty ? "ynh stop exited with status \(result.exitCode)" : message
        } catch {
            return error.localizedDescription
        }
    }

    /// `ynh ps` answers in under a second. The activity page waits for it, so
    /// one that hangs is given up on.
    static let fetchTimeout: TimeInterval = 15

    /// Runs `ynh ps --json`. Nil when `ynh` is missing, fails or takes too
    /// long; never throws.
    public static func fetch() async -> [YnhSession]? {
        guard let ynh = findYnh() else { return nil }
        guard
            let result = try? await StackProcessRunner.run(
                ynh, ["ps", "--json"], cwd: nil, env: await ToolEnvironment.environment(for: ynh), timeout: fetchTimeout
            ),
            result.exitCode == 0
        else { return nil }
        return parse(Data(result.stdout.utf8))
    }
}
