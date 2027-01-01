import Foundation
import TermQShared
import XCTest

@testable import TermQ

/// The Wheelhouse's Activity and Memory pages: where they sit beside the
/// terminals, how reads land, and what the page works out from them.
@MainActor
final class WheelhouseInsightTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_797_948_000)  // 2026-12-22T14:00:00Z

    private func makeStage() throws -> WheelhouseStage {
        WheelhouseStage(defaults: try XCTUnwrap(UserDefaults(suiteName: "WheelhouseInsightTests-\(UUID().uuidString)")))
    }

    private func wheelhouse(_ root: String, _ commands: [String], label: String? = nil) -> Wheelhouse {
        let seats = commands.map { WheelhouseSeat(name: $0.capitalized, group: .crew, command: $0) }
        let labels = label.map { ["wheelhouse": $0] } ?? [:]
        let harness = WheelhouseSeatHarness(launchFocus: nil, focuses: [], labels: labels)
        return Wheelhouse(
            root: root, roster: WheelhouseRoster(seats: seats),
            harnesses: Dictionary(uniqueKeysWithValues: commands.map { ($0, harness) }))
    }

    private func session(
        _ id: String, _ seat: String, minutesAgo: Double, ended: Bool = true, outcome: String = "exited"
    ) -> YnrSession {
        let start = now.addingTimeInterval(-minutesAgo * 60)
        return YnrSession(
            id: id, seatCommand: seat, startedAt: start, endedAt: ended ? start.addingTimeInterval(60) : nil,
            outcome: outcome)
    }

    // MARK: The panel

    func testAPageEndsTheZoomAndShowingATerminalLeavesThePage() throws {
        let stage = try makeStage()
        let card = UUID()
        XCTAssertTrue(stage.showsTerminals)
        stage.zoom(card)
        stage.showActivity()
        XCTAssertNil(stage.zoomed)
        XCTAssertFalse(stage.showsTerminals)
        XCTAssertTrue(stage.isOnStage(card), "the terminal stays on the stage behind the page")
        stage.show(card)
        XCTAssertTrue(stage.showsTerminals)
    }

    func testASeatsPageKeepsItsTabAndSession() throws {
        let stage = try makeStage()
        let page = WheelhouseSeatPage(root: "/h", command: "rook", tab: .memory, session: "a1")
        stage.showSeat(page)
        XCTAssertEqual(stage.panel, .seat(page))
        stage.showTerminals()
        XCTAssertTrue(stage.showsTerminals)
    }

    func testPickingAnotherWheelhouseClosesASeatsPageButFocusModeDoesNot() throws {
        let stage = try makeStage()
        let page = WheelhouseSeatPage(root: "/b", command: "rook", tab: .memory)
        stage.showSeat(page)
        stage.focusMode = true
        XCTAssertEqual(stage.panel, .seat(page))
        stage.selectedRoot = "/b"
        XCTAssertEqual(stage.panel, .seat(page))
        stage.selectedRoot = "/a"
        XCTAssertEqual(stage.panel, .wheelhouse(root: "/a", tab: .memory))
    }

    func testAWheelhousesPageFollowsFromOneTabToTheOther() throws {
        let stage = try makeStage()
        stage.showWheelhouse("/h", tab: .activity)
        stage.showMemoriesTab(fallback: nil)
        XCTAssertEqual(stage.panel, .wheelhouse(root: "/h", tab: .memory))
        stage.showTerminals()
        stage.showActivityTab()
        XCTAssertEqual(stage.panel, .wheelhouse(root: "/h", tab: .activity))
    }

    func testMemoriesFromAllSeatsStartsOnTheFallbackWheelhouse() throws {
        let stage = try makeStage()
        stage.showActivity()
        stage.showMemoriesTab(fallback: .wheelhouse(root: "/h", tab: .memory))
        XCTAssertEqual(stage.panel, .wheelhouse(root: "/h", tab: .memory))
    }

    func testTheSeatInViewFollowsFromOneTabToTheOther() throws {
        let stage = try makeStage()
        let rook = WheelhouseSeatPage(root: "/h", command: "rook", tab: .activity, session: "a1")
        stage.showSeat(rook)
        stage.showSeat(WheelhouseSeatPage(root: "/h", command: "finch", tab: .memory))
        stage.showTerminals()
        stage.showActivityTab()
        XCTAssertEqual(stage.panel, .seat(WheelhouseSeatPage(root: "/h", command: "finch", tab: .activity)))
        stage.showMemoriesTab(fallback: nil)
        XCTAssertEqual(stage.panel, .seat(WheelhouseSeatPage(root: "/h", command: "finch", tab: .memory)))
    }

    func testTheSameSeatComesBackWithItsPickedSession() throws {
        let stage = try makeStage()
        let activity = WheelhouseSeatPage(root: "/h", command: "rook", tab: .activity, session: "a1")
        stage.showSeat(activity)
        stage.showMemoriesTab(fallback: nil)
        stage.showActivityTab()
        XCTAssertEqual(stage.panel, .seat(activity))
    }

    func testMemoriesStartsOnTheSeatWhoseActivityIsOpenElseTheFallback() throws {
        let stage = try makeStage()
        let first = WheelhouseSeatPage(root: "/h", command: "finch", tab: .memory)
        stage.showMemoriesTab(fallback: .seat(first))
        XCTAssertEqual(stage.panel, .seat(first))

        let other = try makeStage()
        other.showSeat(WheelhouseSeatPage(root: "/h", command: "rook", tab: .activity))
        other.showMemoriesTab(fallback: .seat(first))
        XCTAssertEqual(other.panel, .seat(WheelhouseSeatPage(root: "/h", command: "rook", tab: .memory)))
    }

    func testAPlaceInAnotherWheelhouseIsNotComeBackTo() throws {
        let stage = try makeStage()
        stage.showSeat(WheelhouseSeatPage(root: "/b", command: "rook", tab: .activity))
        stage.showSeat(WheelhouseSeatPage(root: "/b", command: "rook", tab: .memory))
        stage.showTerminals()
        stage.selectedRoot = "/a"
        stage.showActivityTab()
        XCTAssertEqual(stage.panel, .activity)
        let fallback = WheelhouseSeatPage(root: "/a", command: "finch", tab: .memory)
        stage.showMemoriesTab(fallback: .seat(fallback))
        XCTAssertEqual(stage.panel, .seat(fallback))
    }

    func testAPageForARemovedSeatIsNotComeBackTo() throws {
        let stage = try makeStage()
        stage.showSeat(WheelhouseSeatPage(root: "/h", command: "rook", tab: .memory))
        stage.showActivity()
        stage.showTerminals()
        stage.forgetPages { _ in false }
        let fallback = WheelhouseSeatPage(root: "/h", command: "finch", tab: .memory)
        stage.showMemoriesTab(fallback: .seat(fallback))
        XCTAssertEqual(stage.panel, .seat(fallback))
    }

    func testBackAndForwardRetraceTheSeatsPagesAndSkipTheTerminals() throws {
        let stage = try makeStage()
        let rook = WheelhouseSeatPage(root: "/h", command: "rook", tab: .activity)
        var picked = rook
        picked.session = "a1"
        let finch = WheelhouseSeatPage(root: "/h", command: "finch", tab: .activity, session: "b2")
        stage.showSeat(rook)
        stage.follow(from: picked, to: finch)
        stage.showTerminals()
        stage.goBack()
        XCTAssertEqual(stage.panel, .seat(picked))
        stage.goForward()
        XCTAssertEqual(stage.panel, .seat(finch))
        XCTAssertTrue(stage.history.later.isEmpty)
    }

    func testFollowingFromAPageThatPickedItsOwnSessionIsOneStepBack() throws {
        let stage = try makeStage()
        let rook = WheelhouseSeatPage(root: "/h", command: "rook", tab: .activity)
        var picked = rook
        picked.session = "a1"
        stage.showSeat(rook)
        stage.follow(from: picked, to: WheelhouseSeatPage(root: "/h", command: "finch", tab: .activity))
        stage.goBack()
        XCTAssertEqual(stage.panel, .seat(picked))
        XCTAssertTrue(stage.history.earlier.isEmpty)
    }

    func testBackNeverReturnsToAWheelhouseSwitchedAwayFromOrRemoved() throws {
        let stage = try makeStage()
        stage.showWheelhouse("/b", tab: .activity)
        stage.selectedRoot = "/a"
        XCTAssertTrue(stage.history.earlier.isEmpty)
        stage.selectedRoot = ""
        stage.showWheelhouse("/c", tab: .memory)
        stage.showActivity()
        stage.forgetPages(where: { _ in true }, wheelhouseExists: { $0 != "/c" })
        XCTAssertFalse(stage.history.earlier.contains(.wheelhouse(root: "/c", tab: .memory)))
    }

    func testGoingSomewhereNewDropsWhatWasAhead() throws {
        let stage = try makeStage()
        stage.showWheelhouse("/h", tab: .activity)
        stage.showWheelhouse("/h", tab: .memory)
        stage.goBack()
        XCTAssertEqual(stage.history.later.count, 1)
        stage.showActivity()
        XCTAssertTrue(stage.history.later.isEmpty)
    }

    func testAPageOfSessionsStaysWithinThoseThereAre() {
        XCTAssertEqual(WheelhouseActivityView.page(0, of: 60, size: 25).range, 0..<25)
        XCTAssertEqual(WheelhouseActivityView.page(9, of: 60, size: 25).range, 50..<60)
        XCTAssertEqual(WheelhouseActivityView.page(2, of: 0, size: 25).range, 0..<0)
    }

    func testDraggingEitherWayZoomsToThatStretchAndNeverToUnderAMinute() {
        let span = now.addingTimeInterval(-1000)...now
        let back = WheelhouseSessionTimeline.zoomed(span, from: 0.75, to: 0.25)
        XCTAssertEqual(back, now.addingTimeInterval(-750)...now.addingTimeInterval(-250))
        let tiny = WheelhouseSessionTimeline.zoomed(span, from: 1, to: 1.4)
        XCTAssertEqual(tiny, now.addingTimeInterval(-60)...now)
    }

    // MARK: Reads

    func testAFailedReadKeepsWhatWasShown() async {
        let answers = Answers<YnrActivity.Outcome<[YnrSession]>>([
            .loaded([session("1", "rook", minutesAgo: 5)]), .failed("no"), .needsNewerYnr, .loaded([]),
        ])
        let store = WheelhouseInsightStore(fetchSessions: { _ in await answers.next() })
        await store.readSessions(.today, now: now)
        XCTAssertEqual(store.current?.sessions.count, 1)
        XCTAssertNil(store.sessionsProblem)
        await store.readSessions(.today, now: now)
        XCTAssertEqual(store.current?.sessions.count, 1)
        XCTAssertEqual(store.sessionsProblem, .failed("no"))
        await store.readSessions(.today, now: now)
        XCTAssertEqual(store.sessionsProblem, .needsNewerVersion)
        await store.readSessions(.today, now: now)
        XCTAssertEqual(store.current?.sessions.count, 0)
        XCTAssertNil(store.sessionsProblem)
        XCTAssertFalse(store.isReadingSessions)
    }

    func testEachWindowKeepsItsOwnRead() async {
        let old = session("old", "rook", minutesAgo: 9000)
        let twoDaysAgo = now.addingTimeInterval(-2 * 86_400)
        let store = WheelhouseInsightStore(fetchSessions: { since in .loaded(since < twoDaysAgo ? [old] : []) })
        await store.readSessions(.month, now: now)
        XCTAssertNil(store.current, "the month's sessions are not shown as today's")
        store.window = .month
        XCTAssertEqual(store.current?.sessions.map(\.id), ["old"])
    }

    func testYesterdaysSessionsAreNotKeptAsTodaysWhenTheReadFails() async {
        let answers = Answers<YnrActivity.Outcome<[YnrSession]>>([
            .loaded([session("1", "rook", minutesAgo: 5)]), .failed("no"),
        ])
        let store = WheelhouseInsightStore(fetchSessions: { _ in await answers.next() })
        await store.readSessions(.today, now: now)
        await store.readSessions(.today, now: now.addingTimeInterval(86_400))
        XCTAssertNil(store.current)
        XCTAssertEqual(store.sessionsProblem, .failed("no"))
        store.window = .week
        XCTAssertNil(store.sessionsProblem, "one window's failure is not another's")
    }

    /// A session read while it was open is read again once it ends, and for a
    /// while after: its last records arrive late.
    func testATimelineIsReadUntilItsSessionHasEndedAndSettled() async {
        let count = Answers<Int>([1, 2, 3, 4])
        let store = WheelhouseInsightStore(fetchTimeline: { _ in
            let read = await count.next()
            return .loaded([YnrTimelineEntry(id: read, time: .distantPast, event: .started)])
        })
        await store.readTimeline(of: session("a", "rook", minutesAgo: 9, ended: false), now: now)
        let ended = session("a", "rook", minutesAgo: 9)  // Ended 8 minutes before `now`.
        await store.readTimeline(of: ended, now: now.addingTimeInterval(-6 * 60))
        XCTAssertEqual(store.timelines["a"]?.first?.id, 2, "just ended: read again")
        await store.readTimeline(of: ended, now: now)
        await store.readTimeline(of: ended, now: now)
        XCTAssertEqual(store.timelines["a"]?.first?.id, 3, "settled: read once more, then kept")
    }

    func testAFailedTimelineReadSaysSoAndKeepsWhatWasShown() async {
        let answers = Answers<YnrActivity.Outcome<[YnrTimelineEntry]>>([
            .loaded([YnrTimelineEntry(id: 1, time: .distantPast, event: .started)]), .failed("no"), .loaded([]),
        ])
        let store = WheelhouseInsightStore(fetchTimeline: { _ in await answers.next() })
        let open = session("o", "rook", minutesAgo: 9, ended: false)
        await store.readTimeline(of: open)
        await store.readTimeline(of: open)
        XCTAssertEqual(store.timelines["o"]?.count, 1)
        XCTAssertEqual(store.timelineProblems, ["o"])
        await store.readTimeline(of: open)
        XCTAssertTrue(store.timelineProblems.isEmpty)
    }

    func testMemoriesAreKeptPerSeatAndWheelhouse() async throws {
        let store = WheelhouseInsightStore(fetchMemory: { seat, root, _ in
            root == "/none"
                ? .notInstalled
                : .loaded(
                    SeatMemorySnapshot(
                        seat: seat.command,
                        memories: [SeatMemory(id: root + seat.command, kind: .semantic, title: "t", content: "c")]))
        })
        let one = wheelhouse("/a", ["rook"])
        let two = wheelhouse("/b", ["rook"])
        let missing = wheelhouse("/none", ["rook"])
        for house in [one, two, missing] { await store.readMemory(of: house.seats[0], in: house) }
        func key(_ house: Wheelhouse) -> String { WheelhouseInsightStore.key(house.seats[0], in: house) }
        XCTAssertEqual(store.memories[key(one)]?.memories.map(\.id), ["/arook"])
        XCTAssertEqual(store.memories[key(two)]?.memories.map(\.id), ["/brook"])
        XCTAssertNil(store.memories[key(missing)])
        XCTAssertEqual(store.memoryProblems[key(missing)], .notInstalled)
    }

    func testEverySeatsMemoriesAreKeptUnderEitherName() async {
        func memory(_ id: String, _ namespace: String) -> SeatMemory {
            SeatMemory(id: id, kind: .semantic, title: id, content: id, namespace: namespace)
        }
        let read = [
            memory("short", "seat/rook"), memory("long", "wheelhouse/h/seat/rook"),
            memory("theirs", "wheelhouse/other/seat/rook"), memory("stranger", "seat/finch"),
        ]
        let store = WheelhouseInsightStore(fetchAllMemory: { _, _ in .loaded(read) })
        let house = wheelhouse("/h", ["rook"], label: "h")
        await store.readMemory(of: house)
        XCTAssertEqual(store.wheelhouseMemories["/h"]?.map(\.id), ["short", "long"])
    }

    // MARK: What the page works out

    func testActivityHasOnlyTheWheelhousesSeatsNewestFirst() {
        let house = wheelhouse("/h", ["juno", "rook", "pike"])
        let sessions = [
            session("1", "rook", minutesAgo: 60), session("2", "greeter", minutesAgo: 50),
            session("3", "juno", minutesAgo: 40, outcome: "refused"), session("4", "rook", minutesAgo: 30),
        ]
        let model = WheelhouseActivity(
            sessions: sessions, since: .distantPast, wheelhouses: [house], running: nil, now: now)
        XCTAssertEqual(model.rows.map(\.id), ["4", "3", "1"])
        XCTAssertEqual(model.summary.sessions, 3)
        XCTAssertEqual(model.seatCount, 3)
        XCTAssertEqual(model.notable.map(\.latest.seat.command), ["juno"])
        let seats = model.bySeat([house])
        XCTAssertEqual(seats.map(\.seat.command), ["juno", "rook"], "roster order, only seats with sessions")
        XCTAssertEqual(seats[1].rows.map(\.id), ["4", "1"])
    }

    /// Without a relay ynr hears nothing of a session after it starts, so one
    /// from yesterday isn't in today's read, but it is open all the same.
    func testASessionFromBeforeTheWindowThatStillRunsIsOpen() {
        let live = YnhSession(
            address: "ynh:x", harness: "local--rook", mode: "interactive", status: "live", cwd: "/h",
            startedAt: now.addingTimeInterval(-20 * 3600))
        let since = now.addingTimeInterval(-14 * 3600)
        let model = WheelhouseActivity(
            sessions: [], since: since, wheelhouses: [wheelhouse("/h", ["rook"])], running: [live], runningAsOf: now,
            read: YnrReadMoment(at: now, running: [live]), now: now)
        XCTAssertEqual(model.rows.map(\.state), [.open])
        XCTAssertEqual(model.summary.open, 1)
        XCTAssertEqual(model.summary.time, 14 * 3600, "only the part inside the window")
        XCTAssertTrue(model.notable.isEmpty)
    }

    /// What ynh lists must be from before ynr is asked: a session that ended
    /// in between may have no end in the answer.
    func testYnhIsAskedBeforeYnr() async {
        let live = YnhSession(address: "ynh:x", harness: "rook", mode: "interactive", status: "live", cwd: "/h")
        let moment = YnrReadMoment(at: now.addingTimeInterval(-3), running: [live])
        let (asked, ask) = AsyncStream<String>.makeStream()
        let store = WheelhouseInsightStore(
            fetchSessions: { _ in
                ask.yield("ynr")
                return .loaded([])
            },
            listRunning: {
                ask.yield("ynh")
                return moment
            })
        await store.readSessions(.today, now: now)
        ask.finish()
        var order: [String] = []
        for await tool in asked { order.append(tool) }
        XCTAssertEqual(order, ["ynh", "ynr"])
        XCTAssertEqual(store.current?.moment, moment)
    }

    /// Two Wheelhouses with the same seat, both started within a minute. ynr
    /// has only one of the sessions, and its label says whose it is.
    func testAnotherWheelhousesRecordDoesNotHideARunningSession() {
        func house(_ root: String, _ label: String) -> Wheelhouse {
            Wheelhouse(
                root: root, roster: wheelhouse(root, ["rook"]).roster,
                harnesses: ["rook": WheelhouseSeatHarness(launchFocus: nil, focuses: [], labels: ["wheelhouse": label])]
            )
        }
        func live(_ root: String, _ secondsAgo: Double) -> YnhSession {
            YnhSession(
                address: "ynh:\(root)", harness: "rook", mode: "interactive", status: "live", cwd: root,
                startedAt: now.addingTimeInterval(-secondsAgo))
        }
        let theirs = YnrSession(
            id: "b", seatCommand: "rook", startedAt: now.addingTimeInterval(-600), outcome: "(open)",
            labels: ["wheelhouse": "two"])
        let model = WheelhouseActivity(
            sessions: [theirs], since: .distantPast, wheelhouses: [house("/a", "one"), house("/b", "two")],
            running: [live("/a", 600), live("/b", 580)], runningAsOf: now, now: now)
        XCTAssertEqual(Set(model.rows.map { "\($0.wheelhouse.root) \($0.id)" }), ["/a ynh:/a", "/b b"])
        XCTAssertEqual(model.summary.open, 2)
    }

    /// With no label to go by, a running session is placed by its folder.
    func testARunningSessionIsPlacedByItsFolder() {
        let houses = [wheelhouse("/a", ["rook"]), wheelhouse("/b", ["rook"])]
        let live = YnhSession(
            address: "ynh:x", harness: "rook", mode: "interactive", status: "live", cwd: "/b/src",
            startedAt: now.addingTimeInterval(-600))
        let model = WheelhouseActivity(
            sessions: [session("1", "rook", minutesAgo: 10, ended: false)], since: .distantPast, wheelhouses: houses,
            running: [live], runningAsOf: now, now: now)
        XCTAssertEqual(model.rows.map { "\($0.wheelhouse.root) \($0.id)" }, ["/b 1"])
        // With only the other one in view, it isn't taken for one of its own.
        let scoped = WheelhouseActivity(
            sessions: [session("1", "rook", minutesAgo: 10, ended: false)], since: .distantPast,
            wheelhouses: [houses[0]], among: houses, running: [live], runningAsOf: now, now: now)
        XCTAssertTrue(scoped.rows.isEmpty)
        // One Wheelhouse inside another: the inner one's.
        let nested = WheelhouseActivity(
            sessions: [], since: .distantPast, wheelhouses: [wheelhouse("/", ["rook"]), houses[1]], running: [live],
            runningAsOf: now, now: now)
        XCTAssertEqual(nested.rows.map(\.wheelhouse.root), ["/b"])
    }

    func testALabelledRecordIsNotPairedWithAnUnlabelledWheelhousesSession() {
        let labelled = Wheelhouse(
            root: "/a", roster: wheelhouse("/a", ["rook"]).roster,
            harnesses: ["rook": WheelhouseSeatHarness(launchFocus: nil, focuses: [], labels: ["wheelhouse": "one"])])
        let live = YnhSession(
            address: "ynh:x", harness: "rook", mode: "interactive", status: "live", cwd: "/b",
            startedAt: now.addingTimeInterval(-600))
        let record = YnrSession(
            id: "a", seatCommand: "rook", startedAt: now.addingTimeInterval(-600), outcome: "(open)",
            labels: ["wheelhouse": "one"])
        let model = WheelhouseActivity(
            sessions: [record], since: .distantPast, wheelhouses: [labelled, wheelhouse("/b", ["rook"])],
            running: [live], runningAsOf: now, now: now)
        XCTAssertEqual(Set(model.rows.map { "\($0.id) \($0.state)" }), ["a noEndRecorded", "ynh:x open"])
    }

    func testAPickedSessionStaysPickedOnceYnrHasIt() {
        let sessions = [session("new", "rook", minutesAgo: 5), session("recorded", "rook", minutesAgo: 30)]
        let rows = WheelhouseActivity(
            sessions: sessions, since: .distantPast, wheelhouses: [wheelhouse("/h", ["rook"])], running: nil, now: now
        ).rows
        var page = WheelhouseSeatPage(root: "/h", command: "rook", tab: .activity, session: "ynh:x")
        page.sessionStart = now.addingTimeInterval(-30 * 60 + 12)
        XCTAssertEqual(WheelhouseSeatActivityView.picked(page, in: rows)?.id, "recorded")
        page.session = "new"
        XCTAssertEqual(WheelhouseSeatActivityView.picked(page, in: rows)?.id, "new")
        page.session = "ynh:y"
        page.sessionStart = now.addingTimeInterval(-3600)
        XCTAssertNil(WheelhouseSeatActivityView.picked(page, in: rows))
    }

    func testASessionYnrDoesNotHaveIsNotAskedFor() async {
        let store = WheelhouseInsightStore(fetchTimeline: { _ in .failed("no such session") })
        let live = YnrSession(id: "ynh:x", seatCommand: "rook", startedAt: now, outcome: "(open)", isRecorded: false)
        await store.readTimeline(of: live)
        XCTAssertTrue(store.timelineProblems.isEmpty)
    }

    func testFreshPresenceWaitsForTheAnswerAndAsksOnlyWhenDue() async {
        let live = YnhSession(address: "ynh:x", harness: "rook", mode: "interactive", status: "live", cwd: "/h")
        let answers = Answers<[YnhSession]?>([[live]])
        let store = WheelhouseStore(fetchPresence: {
            try? await Task.sleep(for: .milliseconds(20))
            return await answers.next()
        })
        XCTAssertNil(store.runningSessions, "nothing is claimed before ynh has answered")
        let before = Date()
        let first = await store.freshPresence()
        XCTAssertEqual(first?.running, [live])
        XCTAssertGreaterThanOrEqual(first?.at ?? .distantPast, before)
        // Asked a moment ago: a second fetch would run out of answers.
        let second = await store.freshPresence()
        XCTAssertEqual(second, first)
    }

    func testFreshPresenceIsNilWhenYnhCannotAnswer() async {
        let store = WheelhouseStore(fetchPresence: { nil })
        let moment = await store.freshPresence()
        XCTAssertNil(moment)
        XCTAssertNil(store.runningSessions)
    }

    func testPresenceIsReadByWhicheverViewIsUp() {
        XCTAssertTrue(WheelhouseStore.presenceIsDue(askedAt: nil, now: now))
        XCTAssertFalse(WheelhouseStore.presenceIsDue(askedAt: now.addingTimeInterval(-5), now: now))
        XCTAssertTrue(WheelhouseStore.presenceIsDue(askedAt: now.addingTimeInterval(-10), now: now))
    }

    func testWhatHappenedIsSplitByDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let entries = [-20.0, -15, -13, -1].enumerated().map {
            YnrTimelineEntry(id: $0.offset, time: now.addingTimeInterval($0.element * 3600), event: .started)
        }
        let days = WheelhouseSessionDetail.days(of: entries, calendar: calendar)
        XCTAssertEqual(days.map { $0.entries.map(\.id) }, [[0, 1], [2, 3]])
    }

    func testNotableGroupsBySeatAndWayOfGoingWrong() {
        let sessions = [
            session("1", "rook", minutesAgo: 60, outcome: "refused"),
            session("2", "rook", minutesAgo: 30, outcome: "refused"),
            session("3", "rook", minutesAgo: 20, outcome: "failed"),
            session("4", "juno", minutesAgo: 10, outcome: "refused"), session("5", "rook", minutesAgo: 5),
        ]
        let model = WheelhouseActivity(
            sessions: sessions, since: .distantPast, wheelhouses: [wheelhouse("/h", ["juno", "rook"])], running: nil,
            now: now)
        XCTAssertEqual(model.notable.map(\.id), ["4", "2", "3"], "launches that didn't start come first")
        XCTAssertEqual(model.notable.map(\.count), [1, 2, 1])
    }

    func testTwoWheelhousesWithTheSameSeatCountASessionOnce() {
        let houses = [wheelhouse("/a", ["rook"]), wheelhouse("/b", ["rook"])]
        let paid = YnrSession(id: "1", seatCommand: "rook", startedAt: now, endedAt: now, outcome: "exited", costUSD: 2)
        let model = WheelhouseActivity(
            sessions: [paid], since: .distantPast, wheelhouses: houses, running: nil, now: now)
        XCTAssertEqual(model.rows.map(\.wheelhouse.root), ["/a"])
        XCTAssertEqual(model.summary.costUSD, 2)
        XCTAssertEqual(model.seatsReportingCost, 1)
        XCTAssertEqual(model.seatCount, 2)
    }

    func testACancelledReadIsNotShown() async {
        let (entered, enter) = AsyncStream<Void>.makeStream()
        let store = WheelhouseInsightStore(fetchSessions: { _ in
            enter.yield()
            try? await Task.sleep(for: .seconds(30))
            return .loaded([])
        })
        let reading = Task { await store.readSessions(.today) }
        for await _ in entered { break }
        reading.cancel()
        await reading.value
        XCTAssertNil(store.current)
        XCTAssertFalse(store.isReadingSessions)
    }

    func testTodaysTimelineStartsAtTheFirstSessionsHour() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let since = YnrWindow.today.start(now: now, calendar: calendar)
        let model = WheelhouseActivity(
            sessions: [session("1", "rook", minutesAgo: 95)], since: since, wheelhouses: [wheelhouse("/h", ["rook"])],
            running: nil, now: now)
        XCTAssertEqual(model.span(.today, calendar: calendar), now.addingTimeInterval(-2 * 3600)...now)
        XCTAssertEqual(model.span(.week, calendar: calendar), since...now)
    }

    func testTheAxisHasAFewRoundTimes() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        for hours: Double in [1, 5, 24, 168, 720] {
            let ticks = WheelhouseSessionTimeline.tickDates(
                in: now.addingTimeInterval(-hours * 3600)...now, calendar: calendar)
            XCTAssertFalse(ticks.isEmpty, "\(hours) hours")
            XCTAssertLessThanOrEqual(ticks.count, 10, "\(hours) hours")
            XCTAssertTrue(ticks.allSatisfy { calendar.component(.minute, from: $0) == 0 }, "\(hours) hours")
        }
    }
}

/// Hands out its values in order, one per call.
private actor Answers<Value: Sendable> {
    private var values: [Value]
    init(_ values: [Value]) { self.values = values }
    func next() -> Value { values.removeFirst() }
}
