import AppKit
import TermQShared

/// What the Wheelhouse's Activity and Memory pages show: sessions read from
/// ynr, and a seat's memories read from ynm. Both only read.
///
/// Reads are `async` and end with the task that asked, so leaving a page, or
/// picking another window, stops the command it was waiting on.
@MainActor
final class WheelhouseInsightStore: ObservableObject {
    static let shared = WheelhouseInsightStore()

    /// Why there is nothing to show.
    enum Problem: Equatable {
        case notInstalled
        case needsNewerVersion
        case failed(String)
    }

    struct SessionsRead: Equatable {
        var sessions: [YnrSession]
        var since: Date
        /// When ynr was asked, and what ynh listed then.
        var moment: YnrReadMoment
        var at: Date { moment.at }
    }

    typealias SessionsFetch = @Sendable (Date) async -> YnrActivity.Outcome<[YnrSession]>
    typealias TimelineFetch = @Sendable (YnrSession) async -> YnrActivity.Outcome<[YnrTimelineEntry]>
    typealias MemoryFetch =
        @Sendable (_ seat: WheelhouseSeat, _ root: String, _ wheelhouse: String?) async -> SeatMemoryReader.Outcome

    typealias AllMemoryFetch =
        @Sendable (_ root: String, _ wheelhouse: String?) async -> SeatMemoryReader.ListOutcome

    /// What ynh lists and when it was asked, or nil when it can't be.
    typealias RunningFetch = @MainActor () async -> YnrReadMoment?

    @Published var window: YnrWindow = .today {
        didSet {
            guard window != oldValue else { return }
            sessionList = SessionListState()
            timelineZoom = nil
        }
    }

    /// What a seat's memory page has picked and filtered.
    struct MemoryViewState: Equatable {
        var startOnly = false
        /// The block size picked; nil for the one the seat's sessions get.
        var size: SeatMemorySize?
        var kind: SeatMemoryKind?
        var query = ""
        var picked: String?
    }
    /// The day and page of the list of sessions, and the stretch of the
    /// timeline zoomed into. Kept here so Back finds them as they were.
    struct SessionListState: Equatable {
        var day: Date?
        var page = 0
    }
    @Published var sessionList = SessionListState()
    @Published var timelineZoom: ClosedRange<Date>?

    @Published var memoryViews: [String: MemoryViewState] = [:]
    /// The last good read of each window, so switching back shows it at once.
    @Published private(set) var reads: [YnrWindow: SessionsRead] = [:]
    @Published private var sessionsProblems: [YnrWindow: Problem] = [:]
    @Published private(set) var sessionReadsUnderWay = 0

    @Published private(set) var timelines: [String: [YnrTimelineEntry]] = [:]
    @Published private(set) var timelineProblems: Set<String> = []
    /// Sessions whose timeline was read long enough after they ended to be all
    /// there: records reach ynr a little after the fact.
    private var settledTimelines: Set<String> = []
    private static let settlingTime: TimeInterval = 300

    @Published private(set) var memories: [String: SeatMemorySnapshot] = [:]
    @Published private(set) var memoryProblems: [String: Problem] = [:]
    @Published private(set) var memoryReadsUnderWay = 0

    /// Every seat's memories, by Wheelhouse root, newest first.
    @Published private(set) var wheelhouseMemories: [String: [SeatMemory]] = [:]
    @Published private(set) var wheelhouseMemoryProblems: [String: Problem] = [:]

    private let fetchAllMemory: AllMemoryFetch
    private let fetchSessions: SessionsFetch
    private let fetchTimeline: TimelineFetch
    private let fetchMemory: MemoryFetch
    private let listRunning: RunningFetch

    init(
        fetchSessions: @escaping SessionsFetch = { await YnrActivity.fetchSessions(since: $0) },
        fetchTimeline: @escaping TimelineFetch = { await YnrActivity.fetchTimeline(of: $0) },
        fetchMemory: @escaping MemoryFetch = {
            await SeatMemoryReader.fetch(seat: $0, root: $1, wheelhouse: $2)
        },
        listRunning: @escaping RunningFetch = { await WheelhouseStore.shared.freshPresence() },
        fetchAllMemory: @escaping AllMemoryFetch = { await SeatMemoryReader.fetchAll(root: $0, wheelhouse: $1) }
    ) {
        self.fetchAllMemory = fetchAllMemory
        self.fetchSessions = fetchSessions
        self.fetchTimeline = fetchTimeline
        self.fetchMemory = fetchMemory
        self.listRunning = listRunning
    }

    var current: SessionsRead? { reads[window] }
    var sessionsProblem: Problem? { sessionsProblems[window] }
    var isReadingSessions: Bool { sessionReadsUnderWay > 0 }
    var isReadingMemory: Bool { memoryReadsUnderWay > 0 }

    // MARK: Sessions

    /// How long to wait between reads while a page is open. A longer window
    /// takes longer to read and changes less.
    static func refreshInterval(_ window: YnrWindow) -> Duration {
        window == .today ? .seconds(60) : .seconds(300)
    }

    /// Reads `window` now, and again every so often until the task ends. While
    /// nobody can see TermQ it waits, and reads soon after it is back in view.
    func keepReadingSessions(_ window: YnrWindow) async {
        while !Task.isCancelled {
            guard NSApp?.occlusionState.contains(.visible) != false else {
                try? await Task.sleep(for: .seconds(2))
                continue
            }
            await readSessions(window)
            try? await Task.sleep(for: Self.refreshInterval(window))
        }
    }

    /// Reads `window` once. A failed read says what went wrong, and keeps what
    /// was shown before unless the window has moved on: yesterday isn't today.
    func readSessions(_ window: YnrWindow, now: Date = Date()) async {
        sessionReadsUnderWay += 1
        defer { sessionReadsUnderWay -= 1 }
        let since = window.start(now: now)
        // Asked first: a session that ends after this may be missing its end.
        let moment = await listRunning() ?? YnrReadMoment(at: now, running: [])
        guard !Task.isCancelled else { return }
        let outcome = await fetchSessions(since)
        guard !Task.isCancelled else { return }
        switch outcome {
        case .loaded(let sessions):
            reads[window] = SessionsRead(sessions: sessions, since: since, moment: moment)
            sessionsProblems[window] = nil
            return
        case .notInstalled: sessionsProblems[window] = .notInstalled
        case .needsNewerYnr: sessionsProblems[window] = .needsNewerVersion
        case .failed(let message):
            sessionsProblems[window] = .failed(message)
            TermQLogger.ui.warning("wheelhouse activity: ynr query failed")
        }
        if reads[window]?.since != since { reads[window] = nil }
    }

    /// Reads what happened in `session`, again each time until it has ended
    /// and settled.
    func readTimeline(of session: YnrSession, now: Date = Date()) async {
        guard session.isRecorded, !settledTimelines.contains(session.id) else { return }
        let outcome = await fetchTimeline(session)
        guard !Task.isCancelled else { return }
        guard case .loaded(let entries) = outcome else {
            timelineProblems.insert(session.id)
            TermQLogger.ui.warning("wheelhouse activity: ynr session query failed")
            return
        }
        timelines[session.id] = entries
        timelineProblems.remove(session.id)
        if let ended = session.endedAt, now.timeIntervalSince(ended) > Self.settlingTime {
            settledTimelines.insert(session.id)
        }
    }

    // MARK: Memory

    nonisolated static func key(_ seat: WheelhouseSeat, in wheelhouse: Wheelhouse) -> String {
        "\(wheelhouse.root)\n\(seat.command)"
    }

    func readMemory(of seat: WheelhouseSeat, in wheelhouse: Wheelhouse) async {
        memoryReadsUnderWay += 1
        defer { memoryReadsUnderWay -= 1 }
        let key = Self.key(seat, in: wheelhouse)
        let outcome = await fetchMemory(seat, wheelhouse.root, wheelhouse.memoryName)
        guard !Task.isCancelled else { return }
        switch outcome {
        case .loaded(let snapshot):
            memories[key] = snapshot
            memoryProblems[key] = nil
        case .notInstalled: memoryProblems[key] = .notInstalled
        case .failed(let message):
            memoryProblems[key] = .failed(message)
            // Not the message: it can quote the store.
            TermQLogger.ui.warning("wheelhouse memory: ynm list failed")
        }
    }

    /// Reads the memories of every seat of `wheelhouse`. Seats that aren't in
    /// its roster are left out.
    func readMemory(of wheelhouse: Wheelhouse) async {
        memoryReadsUnderWay += 1
        defer { memoryReadsUnderWay -= 1 }
        let root = wheelhouse.root
        let outcome = await fetchAllMemory(root, wheelhouse.memoryName)
        guard !Task.isCancelled else { return }
        switch outcome {
        case .loaded(let memories):
            wheelhouseMemories[root] = memories.filter { wheelhouse.seat(owning: $0) != nil }
            wheelhouseMemoryProblems[root] = nil
        case .notInstalled: wheelhouseMemoryProblems[root] = .notInstalled
        case .failed(let message):
            wheelhouseMemoryProblems[root] = .failed(message)
            TermQLogger.ui.warning("wheelhouse memory: ynm list failed")
        }
    }
}

extension Wheelhouse {
    /// The seat whose notes `memory` is among, if it is one of this
    /// Wheelhouse's.
    func seat(owning memory: SeatMemory) -> WheelhouseSeat? {
        seats.first { SeatMemoryNames.isPlace(memory.namespace, ofSeat: $0.command, wheelhouse: memoryName) }
    }
}

/// The sessions of the Wheelhouses in view, each with its seat and how it
/// stands, worked out once for a page.
struct WheelhouseActivity {
    struct Row: Identifiable {
        let session: YnrSession
        let seat: WheelhouseSeat
        let wheelhouse: Wheelhouse
        let state: YnrSessionState
        var id: String { session.id }
        var seatKey: String { WheelhouseInsightStore.key(seat, in: wheelhouse) }
    }

    /// For each session that started others: what it cost together with all
    /// of those, and the ones they started. Those with no cost add nothing.
    static func costsWithStarted(_ rows: [Row]) -> [String: Double] {
        let children = Dictionary(grouping: rows.filter { $0.session.parentId != nil }) { $0.session.parentId ?? "" }
        var seen: Set<String> = []
        func total(_ row: Row) -> Double {
            guard seen.insert(row.id).inserted else { return 0 }
            return (row.session.costUSD ?? 0) + (children[row.id] ?? []).reduce(0) { $0 + total($1) }
        }
        var costs: [String: Double] = [:]
        for row in rows where children[row.id] != nil {
            seen = []
            let sum = total(row)
            if sum > 0 { costs[row.id] = sum }
        }
        return costs
    }

    /// One seat's sessions, newest first.
    struct SeatRows {
        let seat: WheelhouseSeat
        let rows: [Row]
    }

    /// A seat whose sessions keep going wrong the same way.
    struct Notable: Identifiable {
        /// The newest that did.
        let latest: Row
        let count: Int
        var id: String { latest.id }
    }

    /// Newest first.
    let rows: [Row]
    let summary: YnrSummary
    let notable: [Notable]
    let since: Date
    let now: Date
    let seatCount: Int
    let seatsReportingCost: Int

    /// A session is counted once, in the first Wheelhouse it fits: two can have
    /// the same seat and nothing that tells their sessions apart. A running one
    /// is told apart by its folder. `running` is what ynh listed at
    /// `runningAsOf`; a session only ynh knows gets a row too. `among` is every
    /// Wheelhouse there is, so a session of one not in view isn't taken for one
    /// of these.
    init(
        sessions: [YnrSession], since: Date, wheelhouses: [Wheelhouse], among: [Wheelhouse]? = nil,
        running: [YnhSession]?, runningAsOf: Date? = nil, read: YnrReadMoment? = nil, now: Date
    ) {
        let homes = Self.homes(of: (running ?? []) + (read?.running ?? []), among: among ?? wheelhouses)
        let labels = Set((among ?? wheelhouses).compactMap(\.label))
        let presence = YnrPresence(sessions: sessions, running: running, asOf: runningAsOf, read: read) {
            guard let theirs = $0.labels["wheelhouse"], let home = homes[$1.address] else { return true }
            // A Wheelhouse with no label can't have a session with another's.
            return home.label.map { $0 == theirs } ?? !labels.contains(theirs)
        }
        func root(of session: YnrSession) -> String? {
            presence.listing(of: session).flatMap { homes[$0.address]?.root }
        }
        var rows: [Row] = []
        var placed: Set<String> = []
        for wheelhouse in wheelhouses {
            let seats = Dictionary(wheelhouse.seats.map { ($0.command, $0) }, uniquingKeysWith: { first, _ in first })
            let known = YnrActivity.sessions(sessions, in: wheelhouse)
                .filter { (root(of: $0) ?? wheelhouse.root) == wheelhouse.root }
            let others = presence.unrecorded.filter { root(of: $0) == wheelhouse.root }
            for session in known + others {
                guard let seat = seats[session.seatCommand], placed.insert(session.id).inserted else { continue }
                let (session, state) = presence.resolve(session, now: now)
                rows.append(Row(session: session, seat: seat, wheelhouse: wheelhouse, state: state))
            }
        }
        self.rows = rows.sorted { $0.session.startedAt > $1.session.startedAt }
        summary = YnrSummary(sessions: self.rows.map { ($0.session, $0.state) }, since: since, now: now)
        notable = Self.notable(self.rows)
        seatsReportingCost = Set(self.rows.filter { $0.session.costUSD != nil }.map(\.seatKey)).count
        seatCount = wheelhouses.reduce(0) { $0 + $1.seats.count }
        self.since = since
        self.now = now
    }

    /// The Wheelhouse each running session is in, by its address: the innermost
    /// that holds its folder and has its seat.
    private static func homes(of running: [YnhSession], among wheelhouses: [Wheelhouse]) -> [String: Wheelhouse] {
        let innermost = wheelhouses.sorted { $0.root.count > $1.root.count }
        var homes: [String: Wheelhouse] = [:]
        for live in running where homes[live.address] == nil {
            homes[live.address] = innermost.first { house in
                YnhPresence.isWithin(live.cwd, root: house.root)
                    && house.seats.contains { $0.command == live.seatCommand }
            }
        }
        return homes
    }

    /// One entry per seat and way of going wrong, the most pressing first, then
    /// the newest. `rows` is newest first.
    private static func notable(_ rows: [Row]) -> [Notable] {
        YnrSessionState.notable.flatMap { state in
            Dictionary(grouping: rows.filter { $0.state == state }, by: \.seatKey).values
                .map { Notable(latest: $0[0], count: $0.count) }
                .sorted { $0.latest.session.startedAt > $1.latest.session.startedAt }
        }
    }

    /// The rows of each seat that has any, in roster order.
    func bySeat(_ wheelhouses: [Wheelhouse]) -> [SeatRows] {
        let groups = Dictionary(grouping: rows, by: \.seatKey)
        return wheelhouses.flatMap { wheelhouse in
            wheelhouse.seats.compactMap { seat in
                groups[WheelhouseInsightStore.key(seat, in: wheelhouse)].map { SeatRows(seat: seat, rows: $0) }
            }
        }
    }

    /// The span the timeline draws: today starts at the hour of the first
    /// session, so an afternoon isn't squeezed against an empty morning.
    func span(_ window: YnrWindow, calendar: Calendar = .current) -> ClosedRange<Date> {
        guard window == .today, let first = rows.last?.session.startedAt else { return since...max(now, since) }
        let hour = calendar.dateInterval(of: .hour, for: max(first, since))?.start ?? since
        return hour...max(now, hour.addingTimeInterval(3600))
    }
}
