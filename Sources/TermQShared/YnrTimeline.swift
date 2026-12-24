import Foundation

/// One line of what happened in a session.
public struct YnrTimelineEntry: Equatable, Sendable, Identifiable {
    public enum Event: Equatable, Sendable {
        case started
        case finished(outcome: String)
        /// It started a session of another seat.
        case startedSeat(String)
        case skill(String)
        case tookItem(String)
        case releasedItem(String)
        case closedItem(String)
        /// Tool calls in a row, by tool, most used first.
        case tools([ToolCount], failed: Int)
        /// The seat waited for the human to allow a tool.
        case waited(tool: String, seconds: Double)
    }

    public struct ToolCount: Equatable, Sendable {
        public let name: String
        public let count: Int

        public init(name: String, count: Int) {
            self.name = name
            self.count = count
        }
    }

    /// What one model request used.
    public struct Usage: Equatable, Sendable {
        public let inputTokens: Int
        public let outputTokens: Int
        public let costUSD: Double

        public init(inputTokens: Int, outputTokens: Int, costUSD: Double) {
            self.inputTokens = inputTokens
            self.outputTokens = outputTokens
            self.costUSD = costUSD
        }
    }

    /// One tool call of a run of them.
    public struct Call: Equatable, Sendable {
        public let time: Date
        public let name: String
        public let seconds: Double
        public let failed: Bool
        /// The model request that asked for this call. One request can ask for
        /// several, so only the first of them has it. Nil from a ynr that
        /// doesn't say.
        public let usage: Usage?

        public init(time: Date, name: String, seconds: Double, failed: Bool, usage: Usage? = nil) {
            self.time = time
            self.name = name
            self.seconds = seconds
            self.failed = failed
            self.usage = usage
        }
    }

    public let id: Int
    public let time: Date
    public let event: Event
    /// Each call behind a `.tools` line, in order; empty on other lines.
    public let calls: [Call]
    /// On a `.startedSeat` line, the id of the session it started.
    public let startedSession: String?

    public init(id: Int, time: Date, event: Event, calls: [Call] = [], startedSession: String? = nil) {
        self.id = id
        self.time = time
        self.event = event
        self.calls = calls
        self.startedSession = startedSession
    }
}

/// Turns `ynr query session --format json` into the lines a person reads:
/// runs of tool calls become one line, and records about the vendor's own
/// setup are left out.
public enum YnrTimeline {
    /// A wait shorter than this is a prompt answered at once, or none at all.
    static let shortestWait: Double = 5

    private struct Record {
        let time: Date
        let name: String
        let session: String
        let seat: String
        let detail: String
        let outcome: String
        let failed: Bool
        let seconds: Double
        let item: String
        let toolUse: String
        let request: String
        let usage: YnrTimelineEntry.Usage?
    }

    public static func parse(_ data: Data, session: String) -> [YnrTimelineEntry]? {
        guard let rows = YnrActivity.rows(data) else { return nil }
        let dates = ToolDateParser()
        let records = rows.compactMap { row -> Record? in
            guard let time = (row["time"] as? String).flatMap(dates.date) else { return nil }
            func text(_ key: String) -> String { row[key] as? String ?? "" }
            func number(_ key: String) -> NSNumber? { row[key] as? NSNumber }
            // A request's figures are on its span.
            let usage =
                text("name") == "claude_code.llm_request"
                ? number("cost_usd").map {
                    YnrTimelineEntry.Usage(
                        inputTokens: number("input_tokens")?.intValue ?? 0,
                        outputTokens: number("output_tokens")?.intValue ?? 0, costUSD: $0.doubleValue)
                } : nil
            return Record(
                time: time, name: text("name"), session: text("session"),
                seat: YnhPresence.seatCommand(forHarness: text("seat")), detail: text("detail"),
                outcome: text("outcome"), failed: text("status") == "error",
                seconds: (number("duration_ms")?.doubleValue ?? 0) / 1000, item: text("item"),
                toolUse: text("tool_use_id"), request: text("request_id"), usage: usage)
        }
        return build(records, session: session)
    }

    /// A line before it has its place in the list.
    private struct Line {
        let time: Date
        let event: YnrTimelineEntry.Event
        var calls: [YnrTimelineEntry.Call] = []
        var startedSession: String?
    }

    private static func build(_ records: [Record], session: String) -> [YnrTimelineEntry] {
        var lines: [Line] = []
        var tools: [String: Int] = [:]
        var toolsStart: Date?
        var failed = 0
        var calls: [YnrTimelineEntry.Call] = []
        // The call's own span doesn't name its request: its result does.
        let requestOfCall = Dictionary(
            records.filter { !$0.toolUse.isEmpty && !$0.request.isEmpty }.map { ($0.toolUse, $0.request) },
            uniquingKeysWith: { first, _ in first })
        var unclaimed = Dictionary(
            records.compactMap { record in record.usage.map { (record.request, $0) } },
            uniquingKeysWith: { first, _ in first })

        func endTools() {
            guard let start = toolsStart else { return }
            let counts = tools.map { YnrTimelineEntry.ToolCount(name: $0.key, count: $0.value) }
                .sorted { ($1.count, $0.name) < ($0.count, $1.name) }
            lines.append(Line(time: start, event: .tools(counts, failed: failed), calls: calls))
            (tools, toolsStart, failed, calls) = ([:], nil, 0, [])
        }

        for record in records {
            // The run itself: one span per call, and a failed one is an error.
            if record.name == "claude_code.tool.execution" {
                tools[toolName(record.detail), default: 0] += 1
                if record.failed { failed += 1 }
                calls.append(
                    .init(
                        time: record.time, name: toolName(record.detail), seconds: record.seconds,
                        failed: record.failed,
                        usage: requestOfCall[record.toolUse].flatMap { unclaimed.removeValue(forKey: $0) }))
                toolsStart = toolsStart ?? record.time
            } else if let event = event(for: record, session: session) {
                endTools()
                var child: String?
                if case .startedSeat = event { child = record.session }
                lines.append(Line(time: record.time, event: event, startedSession: child))
            }
        }
        endTools()
        return lines.enumerated().map {
            YnrTimelineEntry(
                id: $0.offset, time: $0.element.time, event: $0.element.event, calls: $0.element.calls,
                startedSession: $0.element.startedSession)
        }
    }

    private static func event(for record: Record, session: String) -> YnrTimelineEntry.Event? {
        switch record.name {
        case "ynh.session.started":
            return record.session == session ? .started : .startedSeat(record.seat)
        case "ynh.session.finished":
            return record.session == session ? .finished(outcome: record.outcome) : nil
        case "ynh.item.claimed": return .tookItem(record.item)
        case "ynh.item.released": return .releasedItem(record.item)
        case "ynh.item.closed": return .closedItem(record.item)
        case "skill_activated": return .skill(record.detail)
        case "claude_code.tool.blocked_on_user" where record.seconds >= shortestWait:
            return .waited(tool: toolName(record.detail), seconds: record.seconds)
        default: return nil
        }
    }

    /// `mcp__server__tool` as `tool`.
    static func toolName(_ name: String) -> String {
        guard name.hasPrefix("mcp__"), let last = name.components(separatedBy: "__").last, !last.isEmpty else {
            return name
        }
        return last
    }
}
