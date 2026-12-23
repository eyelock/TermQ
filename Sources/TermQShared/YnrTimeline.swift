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

    public let id: Int
    public let time: Date
    public let event: Event

    public init(id: Int, time: Date, event: Event) {
        self.id = id
        self.time = time
        self.event = event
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
    }

    public static func parse(_ data: Data, session: String) -> [YnrTimelineEntry]? {
        guard let rows = YnrActivity.rows(data) else { return nil }
        let dates = ToolDateParser()
        let records = rows.compactMap { row -> Record? in
            guard let time = (row["time"] as? String).flatMap(dates.date) else { return nil }
            func text(_ key: String) -> String { row[key] as? String ?? "" }
            return Record(
                time: time, name: text("name"), session: text("session"),
                seat: YnhPresence.seatCommand(forHarness: text("seat")), detail: text("detail"),
                outcome: text("outcome"), failed: text("status") == "error",
                seconds: ((row["duration_ms"] as? NSNumber)?.doubleValue ?? 0) / 1000, item: text("item"))
        }
        return build(records, session: session)
    }

    private static func build(_ records: [Record], session: String) -> [YnrTimelineEntry] {
        var lines: [(time: Date, event: YnrTimelineEntry.Event)] = []
        var tools: [String: Int] = [:]
        var toolsStart: Date?
        var failed = 0

        func endTools() {
            guard let start = toolsStart else { return }
            let counts = tools.map { YnrTimelineEntry.ToolCount(name: $0.key, count: $0.value) }
                .sorted { ($1.count, $0.name) < ($0.count, $1.name) }
            lines.append((start, .tools(counts, failed: failed)))
            (tools, toolsStart, failed) = ([:], nil, 0)
        }

        for record in records {
            // The run itself: one span per call, and a failed one is an error.
            if record.name == "claude_code.tool.execution" {
                tools[toolName(record.detail), default: 0] += 1
                if record.failed { failed += 1 }
                toolsStart = toolsStart ?? record.time
            } else if let event = event(for: record, session: session) {
                endTools()
                lines.append((record.time, event))
            }
        }
        endTools()
        return lines.enumerated().map {
            YnrTimelineEntry(id: $0.offset, time: $0.element.time, event: $0.element.event)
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
