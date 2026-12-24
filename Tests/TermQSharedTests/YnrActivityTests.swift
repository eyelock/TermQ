import Foundation
import XCTest

@testable import TermQShared

final class YnrActivityTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_797_948_000)  // 2026-12-22T14:00:00Z

    private func session(
        _ id: String = "s", seat: String = "rook", minutesAgo: Double, lasting minutes: Double? = nil,
        outcome: String = "exited", cost: Double? = nil, labels: [String: String] = [:]
    ) -> YnrSession {
        let start = now.addingTimeInterval(-minutesAgo * 60)
        return YnrSession(
            id: id, seatCommand: seat, startedAt: start, endedAt: minutes.map { start.addingTimeInterval($0 * 60) },
            outcome: outcome, costUSD: cost, labels: labels)
    }

    private func live(_ seat: String, minutesAgo: Double, status: String = "live") -> YnhSession {
        YnhSession(
            address: "ynh:another-id", harness: "local--\(seat)", mode: "interactive", status: status, cwd: "/",
            startedAt: now.addingTimeInterval(-minutesAgo * 60 + 12))
    }

    // MARK: Parsing

    func testParsesSessions() throws {
        let json = """
            {"query": "sessions", "columns": [], "rows": [
              {"session": "a1", "seat": "local/rook", "parent": "b2", "parent_seat": "local/juno", "item": "hb-41",
               "started": "2026-12-22T13:30:00.083103Z", "ended": null, "last_seen": "2026-12-22T13:58:00Z",
               "outcome": "(open)", "exit_code": null, "requests": 64, "input_tokens": 2100000, "output_tokens": 18400,
               "cost_usd": 1.12, "model_s": 1860, "tool_s": 1020.5, "waiting_s": 480,
               "labels": "seat:rook,wheelhouse:harbour"},
              {"session": "c3", "seat": "(unknown)", "started": "2026-12-22T09:00:00Z", "ended": "2026-12-22T09:00:01Z",
               "outcome": "refused", "exit_code": 1, "cost_usd": null, "labels": null},
              {"session": "no-start", "seat": "local/rook"}
            ]}
            """
        let sessions = try XCTUnwrap(YnrActivity.parseSessions(Data(json.utf8)))
        XCTAssertEqual(sessions.map(\.id), ["a1", "c3"])
        let first = sessions[0]
        XCTAssertEqual(first.seatCommand, "rook")
        XCTAssertEqual(first.startedBy, "juno")
        XCTAssertEqual(first.item, "hb-41")
        XCTAssertNil(first.endedAt)
        XCTAssertEqual(first.requests, 64)
        XCTAssertEqual(first.costUSD, 1.12)
        XCTAssertEqual(first.toolSeconds, 1020.5)
        XCTAssertTrue(first.hasBreakdown)
        XCTAssertEqual(first.labels, ["seat": "rook", "wheelhouse": "harbour"])
        XCTAssertNil(sessions[1].costUSD)
        XCTAssertFalse(sessions[1].hasBreakdown)
        XCTAssertEqual(sessions[1].exitCode, 1)
        XCTAssertNil(YnrActivity.parseSessions(Data("no records".utf8)))
    }

    func testAnOlderYnrIsToldFromAFailure() {
        func outcome(_ code: Int32, _ stderr: String, stdout: String = "") -> String {
            let result = StackProcessResult(exitCode: code, stdout: stdout, stderr: stderr)
            switch YnrActivity.outcome(of: result, parse: YnrActivity.parseSessions) {
            case .loaded(let rows): return "loaded \(rows.count)"
            case .notInstalled: return "not installed"
            case .needsNewerYnr: return "needs newer"
            case .failed(let message): return message
            }
        }
        XCTAssertEqual(outcome(2, "ynr: no query \"sessions\"\n\nNamed queries"), "needs newer")
        XCTAssertEqual(outcome(20, "ynr: reading the spool: denied\n"), "ynr: reading the spool: denied")
        XCTAssertEqual(outcome(0, "", stdout: #"{"rows": []}"#), "loaded 0")
        XCTAssertEqual(outcome(0, "", stdout: "junk"), "ynr query exited with status 0")
    }

    func testASessionIdCannotBeAFlag() {
        XCTAssertTrue(YnrActivity.isSessionId("ac1e6bf3faf3dbb9"))
        for bad in ["", "--store", "a b", "a;b"] { XCTAssertFalse(YnrActivity.isSessionId(bad), bad) }
    }

    // MARK: State

    /// How `session` stands beside what ynh lists, when it is ynr's only one.
    private func state(
        _ session: YnrSession, running: [YnhSession]?, read: YnrReadMoment? = nil
    ) -> YnrSessionState {
        YnrPresence(sessions: [session], running: running, asOf: now, read: read).resolve(session, now: now).state
    }

    func testStateFromTheRecordWhenYnhCannotBeAsked() {
        let expected: [(String, YnrSessionState)] = [
            ("exited", .ended), ("failed", .failed), ("signalled", .stopped), ("refused", .didNotStart),
            ("(open)", .open), ("(open, no telemetry)", .open), ("(stale)", .noEndRecorded),
            ("something new", .ended),
        ]
        for (outcome, expected) in expected {
            XCTAssertEqual(state(session(minutesAgo: 90, outcome: outcome), running: nil), expected, outcome)
        }
    }

    func testAFailureFromASignalIsNotAnError() {
        let expected: [(Int, YnrSessionState)] = [
            (1, .failed), (130, .stopped), (137, .killed), (143, .stopped),
        ]
        for (code, expected) in expected {
            let session = YnrSession(
                id: "a", seatCommand: "rook", startedAt: now, outcome: "failed", exitCode: code)
            XCTAssertEqual(state(session, running: nil), expected, "\(code)")
        }
    }

    func testYnhSaysWhetherASessionWithNoEndIsStillRunning() {
        // No relay: ynr hears nothing for half an hour and calls it stale.
        let quiet = session(minutesAgo: 90, outcome: "(stale)")
        XCTAssertEqual(state(quiet, running: [live("rook", minutesAgo: 90)]), .open)
        XCTAssertEqual(state(quiet, running: [live("rook", minutesAgo: 20)]), .noEndRecorded)
        XCTAssertEqual(state(quiet, running: [live("juno", minutesAgo: 90)]), .noEndRecorded)
        XCTAssertEqual(state(quiet, running: [live("rook", minutesAgo: 90, status: "idle")]), .noEndRecorded)
        // Ended is ended, whatever else the seat is running.
        XCTAssertEqual(state(session(minutesAgo: 90, lasting: 5), running: [live("rook", minutesAgo: 90)]), .ended)
    }

    func testASessionThatJustStartedIsNotCalledLostBeforeYnhListsIt() {
        XCTAssertEqual(state(session(minutesAgo: 1, outcome: "(open)"), running: []), .open)
        XCTAssertEqual(state(session(minutesAgo: 10, outcome: "(open)"), running: []), .noEndRecorded)
    }

    /// ynh is asked every few seconds and ynr every minute or more, so a
    /// session that has just ended is missing its end until ynr is next read.
    func testASessionThatEndedSinceYnrWasReadIsNotAProblem() {
        let quiet = session(minutesAgo: 90, outcome: "(stale)")
        let before = YnrReadMoment(at: now.addingTimeInterval(-30), running: [live("rook", minutesAgo: 90)])
        XCTAssertEqual(state(quiet, running: [], read: before), .ended)
        XCTAssertEqual(state(quiet, running: before.running, read: before), .open)
        // It had gone before ynr was read, and ynr still has no end for it.
        XCTAssertEqual(state(quiet, running: [], read: YnrReadMoment(at: now, running: [])), .noEndRecorded)
        // Too new at the read for ynh to have listed it then.
        let early = YnrReadMoment(at: now.addingTimeInterval(-3.5 * 60), running: [])
        XCTAssertEqual(state(session(minutesAgo: 4, outcome: "(open)"), running: [], read: early), .ended)
    }

    /// A page can come back to a read made hours ago, before it reads again.
    func testASessionThatEndedSinceYnrWasReadIsAsLongAsItWasThen() {
        let quiet = session(minutesAgo: 200, outcome: "(open)")
        let read = YnrReadMoment(at: now.addingTimeInterval(-190 * 60), running: [live("rook", minutesAgo: 200)])
        let resolved = YnrPresence(sessions: [quiet], running: [], asOf: now, read: read).resolve(quiet, now: now)
        XCTAssertEqual(resolved.state, .ended)
        XCTAssertEqual(resolved.session.duration(state: resolved.state, now: now), 600)
    }

    func testSessionsOnlyYnhListsAreAdded() {
        func live(_ id: String, _ seat: String, _ minutesAgo: Double?, status: String = "live") -> YnhSession {
            YnhSession(
                address: "ynh:\(id)", harness: "local--\(seat)", mode: "delegate", status: status, cwd: "/h",
                parentAddress: id == "boss" ? nil : "ynh:boss", bead: "hb-7",
                startedAt: minutesAgo.map { now.addingTimeInterval(-$0 * 60) })
        }
        let running = [
            live("boss", "juno", 900), live("known", "rook", 30), live("delegate", "rook", 10),
            live("idle", "rook", 5, status: "idle"), live("no-start", "rook", nil),
        ]
        let read = YnrReadMoment(at: now.addingTimeInterval(-60), running: running + [live("gone", "rook", 20)])
        let presence = YnrPresence(
            sessions: [session("r", minutesAgo: 30, outcome: "(open)")], running: running, asOf: now, read: read)
        let added = presence.unrecorded
        XCTAssertEqual(added.map(\.id), ["ynh:boss", "ynh:delegate", "ynh:gone"])
        XCTAssertEqual(added[1].startedBy, "juno")
        XCTAssertEqual(added[1].item, "hb-7")
        XCTAssertFalse(added[1].isRecorded)
        XCTAssertEqual(added.map { presence.resolve($0, now: now).state }, [.open, .open, .ended])
        XCTAssertEqual(added[2].duration(state: .ended, now: now), 19 * 60, "until it was last known alive")
    }

    func testASeatRelaunchedWithinAMinuteHasTwoSessions() {
        let relaunched = live("rook", minutesAgo: 9.5)
        func added(_ session: YnrSession, asOf: Date, read: YnrReadMoment? = nil) -> Int {
            YnrPresence(sessions: [session], running: [relaunched], asOf: asOf, read: read).unrecorded.count
        }
        let ended = session(minutesAgo: 10, lasting: 0.2)
        XCTAssertEqual(added(ended, asOf: now), 1)
        // ynh was asked before it ended, so it is the one ynh lists.
        XCTAssertEqual(added(ended, asOf: now.addingTimeInterval(-9.9 * 60)), 0)
        // ynr hasn't said that it ended, but ynh listed it as another session.
        let first = YnhSession(
            address: "ynh:first", harness: "rook", mode: "interactive", status: "live", cwd: "/",
            startedAt: now.addingTimeInterval(-600))
        let noEnd = session(minutesAgo: 10, outcome: "(open)")
        let read = YnrReadMoment(at: now.addingTimeInterval(-585), running: [first])
        XCTAssertEqual(added(noEnd, asOf: now, read: read), 1)
        XCTAssertEqual(state(noEnd, running: [relaunched], read: read), .ended)
    }

    func testTwoSessionsOfASeatStartedTogetherArePairedNearestFirst() {
        func live(_ id: String, _ secondsAgo: Double) -> YnhSession {
            YnhSession(
                address: id, harness: "rook", mode: "interactive", status: "live", cwd: "/",
                startedAt: now.addingTimeInterval(-secondsAgo))
        }
        let one = session("one", minutesAgo: 10, outcome: "(open)")
        let two = session("two", minutesAgo: 9.5, outcome: "(open)")
        let both = YnrPresence(sessions: [one, two], running: [live("b", 569), live("a", 599)], asOf: now)
        XCTAssertEqual(both.listing(of: one)?.address, "a")
        XCTAssertEqual(both.listing(of: two)?.address, "b")
        XCTAssertTrue(both.unrecorded.isEmpty)
        let left = YnrPresence(sessions: [one, two], running: [live("b", 569)], asOf: now)
        XCTAssertEqual(left.resolve(one, now: now).state, .noEndRecorded)
        XCTAssertEqual(left.resolve(two, now: now).state, .open)
    }

    func testDurationCountsOnlyWhatIsInsideTheWindow() {
        let since = now.addingTimeInterval(-3600)
        XCTAssertEqual(session(minutesAgo: 90, lasting: 60).duration(since: since, state: .ended, now: now), 1800)
        XCTAssertEqual(session(minutesAgo: 90, lasting: 10).duration(since: since, state: .ended, now: now), 0)
        XCTAssertEqual(session(minutesAgo: 30).duration(since: since, state: .open, now: now), 1800)
        // With no end recorded, it counts only to when it was last heard from.
        XCTAssertEqual(session(minutesAgo: 30).duration(since: since, state: .noEndRecorded, now: now), 0)
    }

    // MARK: Which Wheelhouse

    func testSessionsAreMatchedToTheirWheelhouse() {
        let seats = [WheelhouseSeat(name: "Rook", group: .crew, command: "rook")]
        let harness = WheelhouseSeatHarness(launchFocus: nil, focuses: [], labels: ["wheelhouse": "harbour"])
        let labelled = Wheelhouse(root: "/h", roster: WheelhouseRoster(seats: seats), harnesses: ["rook": harness])
        let sessions = [
            session("ours", minutesAgo: 1, labels: ["wheelhouse": "harbour"]),
            session("unlabelled", minutesAgo: 1),
            session("theirs", minutesAgo: 1, labels: ["wheelhouse": "other"]),
            session("not-a-seat", seat: "greeter", minutesAgo: 1, labels: ["wheelhouse": "harbour"]),
        ]
        XCTAssertEqual(YnrActivity.sessions(sessions, in: labelled).map(\.id), ["ours", "unlabelled"])
        let unlabelled = Wheelhouse(root: "/h", roster: WheelhouseRoster(seats: seats))
        XCTAssertNil(unlabelled.label)
        XCTAssertEqual(YnrActivity.sessions(sessions, in: unlabelled).map(\.id), ["ours", "unlabelled", "theirs"])
    }

    func testManifestLabelsAreRead() {
        let parsed = WheelhouseSeatHarness.parse(Data(#"{"labels": {"wheelhouse": "harbour", "n": 1}}"#.utf8))
        XCTAssertEqual(parsed?.labels, ["wheelhouse": "harbour"])
    }

    // MARK: Summaries

    func testSummaryAddsUpAndSaysWhoReportedCost() {
        let sessions = [
            session("1", minutesAgo: 60, lasting: 30, cost: 1),
            session("2", minutesAgo: 20, lasting: 10, cost: 0.5),
            session("3", seat: "juno", minutesAgo: 10, outcome: "(open)"),
        ]
        let rows = sessions.map { (session: $0, state: state($0, running: nil)) }
        let summary = YnrSummary(sessions: rows, since: .distantPast, now: now)
        XCTAssertEqual(summary.open, 1)
        XCTAssertEqual(summary.sessions, 3)
        XCTAssertEqual(summary.time, 50 * 60)
        XCTAssertEqual(summary.costUSD, 1.5)
        let free = YnrSummary(sessions: [rows[2]], since: .distantPast, now: now)
        XCTAssertNil(free.costUSD, "no report is not a cost of zero")
    }

    func testATimeoutSaysWhatTookTooLong() {
        XCTAssertEqual(
            StackProcessError.describe(StackProcessError.timedOut, command: "ynr query", timeout: 90),
            "ynr query took longer than 90 seconds")
    }

    func testWindowsStartAtMidnight() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let midnight = Date(timeIntervalSince1970: 1_797_897_600)
        XCTAssertEqual(YnrWindow.today.start(now: now, calendar: calendar), midnight)
        XCTAssertEqual(YnrWindow.week.start(now: now, calendar: calendar), midnight.addingTimeInterval(-6 * 86_400))
        XCTAssertEqual(YnrWindow.month.start(now: now, calendar: calendar), midnight.addingTimeInterval(-29 * 86_400))
    }

    // MARK: Timeline

    func testARequestsFiguresGoOnTheFirstCallItAskedFor() throws {
        func row(_ name: String, _ second: Int, _ more: String) -> String {
            #"{"time":"2026-12-23T10:00:0\#(second)Z","name":"\#(name)","session":"a1",\#(more)}"#
        }
        let rows = [
            row("claude_code.llm_request", 0, #""request_id":"r1","cost_usd":0.5,"input_tokens":10,"output_tokens":2"#),
            row("claude_code.tool.execution", 1, #""detail":"Bash","tool_use_id":"t1""#),
            row("tool_result", 2, #""tool_use_id":"t1","request_id":"r1""#),
            row("claude_code.tool.execution", 3, #""detail":"Read","tool_use_id":"t2""#),
            row("tool_result", 4, #""tool_use_id":"t2","request_id":"r1""#),
        ]
        let data = Data(#"{"version":1,"rows":[\#(rows.joined(separator: ","))]}"#.utf8)
        let line = try XCTUnwrap(YnrTimeline.parse(data, session: "a1")?.first)
        XCTAssertEqual(line.calls.map(\.usage), [.init(inputTokens: 10, outputTokens: 2, costUSD: 0.5), nil])
    }

    func testTimelineFoldsToolCallsAndLeavesOutSetup() throws {
        func row(_ minute: Int, _ name: String, _ more: String = "") -> String {
            #"{"time": "2026-12-22T13:\#(minute):00Z", "name": "\#(name)", "session": "a1"\#(more)}"#
        }
        let rows = [
            row(30, "ynh.session.started"),
            row(30, "hook_registered"),
            row(31, "claude_code.tool", #", "detail": "Read""#),
            row(31, "claude_code.tool.execution", #", "detail": "Read", "status": "unset""#),
            row(32, "claude_code.tool.execution", #", "detail": "Read""#),
            row(33, "claude_code.tool.execution", #", "detail": "mcp__inbox__inbox_take", "status": "error""#),
            row(34, "claude_code.tool.blocked_on_user", #", "detail": "Bash", "duration_ms": 200"#),
            row(35, "claude_code.tool.blocked_on_user", #", "detail": "Bash", "duration_ms": 480000"#),
            row(43, "claude_code.tool.execution", #", "detail": "Bash""#),
            #"{"time": "2026-12-22T13:50:00Z", "name": "ynh.session.started", "session": "b2", "seat": "local/juno"}"#,
            row(51, "ynh.item.claimed", #", "item": "hb-41""#),
            row(52, "skill_activated", #", "detail": "verify""#),
            row(58, "ynh.session.finished", #", "outcome": "exited""#),
        ]
        let data = Data("{\"rows\": [\(rows.joined(separator: ","))]}".utf8)
        let timeline = try XCTUnwrap(YnrTimeline.parse(data, session: "a1"))
        for entry in timeline {
            guard case .startedSeat = entry.event else {
                XCTAssertNil(entry.startedSession)
                continue
            }
            XCTAssertNotNil(entry.startedSession)
        }
        XCTAssertEqual(
            timeline.map(\.event),
            [
                .started,
                .tools([.init(name: "Read", count: 2), .init(name: "inbox_take", count: 1)], failed: 1),
                .waited(tool: "Bash", seconds: 480),
                .tools([.init(name: "Bash", count: 1)], failed: 0),
                .startedSeat("juno"),
                .tookItem("hb-41"),
                .skill("verify"),
                .finished(outcome: "exited"),
            ])
        XCTAssertEqual(timeline.map(\.id), Array(0..<8))
    }
}
