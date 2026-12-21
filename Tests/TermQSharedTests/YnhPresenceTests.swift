import Foundation
import XCTest

@testable import TermQShared

final class YnhPresenceTests: XCTestCase {
    private let root = "/Users/me/ynw"

    /// Shaped like real `ynh ps --json`: a desk, a delegate it started, an
    /// endpoint-only idle delegate, and a delegate of another folder.
    private let json = """
        {"sessions": [
          {"address": "ynh:desk", "harness": "local--ynw", "mode": "interactive", "status": "live",
           "cwd": "/Users/me/ynw", "session_id": "desk"},
          {"address": "ynh:marr1", "harness": "local--marr", "mode": "delegate", "status": "live",
           "cwd": "/Users/me/ynw", "owner_session": "desk", "parent": "ynh:desk", "bead": "ynw-1"},
          {"address": "a2a:http://127.0.0.1:61184", "harness": "page", "mode": "delegate", "status": "idle",
           "source": "endpoint", "cwd": "/Users/me/ynw", "owner_session": "desk", "parent": "ynh:desk"},
          {"address": "ynh:other", "harness": "local--marr", "mode": "delegate", "status": "live",
           "cwd": "/Users/me/collectivew"},
          {"address": "", "harness": "local--bad"},
          {"harness": "local--noaddress"}
        ]}
        """

    private func sessions() -> [YnhSession] { YnhPresence.parse(Data(json.utf8)) ?? [] }

    func testHarnessNamesAllMeanTheSameSeat() {
        for name in ["local--ynw", "local/ynw", "ynw", "github.com--eyelock--ynw--ynw", "github.com/eyelock/ynw/ynw"] {
            XCTAssertEqual(YnhPresence.seatCommand(forHarness: name), "ynw", name)
        }
        XCTAssertEqual(YnhPresence.seatCommand(forHarness: "termq-dev-with-ynm"), "termq-dev-with-ynm")
        XCTAssertEqual(YnhPresence.seatCommand(forHarness: ""), "")
    }

    func testParsesSessionsAndSkipsRowsWithoutAnAddress() {
        XCTAssertEqual(sessions().map(\.address), ["ynh:desk", "ynh:marr1", "a2a:http://127.0.0.1:61184", "ynh:other"])
    }

    func testParsesABareArrayAndRejectsGarbage() {
        let bare = #"[{"address": "ynh:a", "harness": "x", "status": "live", "cwd": "/"}]"#
        XCTAssertEqual(YnhPresence.parse(Data(bare.utf8))?.count, 1)
        XCTAssertNil(YnhPresence.parse(Data("not json".utf8)))
        XCTAssertNil(YnhPresence.parse(Data(#"{"other": 1}"#.utf8)))
        XCTAssertEqual(YnhPresence.parse(Data(#"{"sessions": []}"#.utf8))?.count, 0)
    }

    func testParentComesFromParentOrFromOwnerSession() {
        let both = sessions().first { $0.address == "ynh:marr1" }
        XCTAssertEqual(both?.parentAddress, "ynh:desk")
        // 0.19 builds before `parent` was added carry only owner_session.
        let ownerOnly = #"[{"address": "ynh:a", "harness": "x", "cwd": "/", "owner_session": "desk"}]"#
        XCTAssertEqual(YnhPresence.parse(Data(ownerOnly.utf8))?.first?.parentAddress, "ynh:desk")
        let neither = sessions().first { $0.address == "ynh:desk" }
        XCTAssertNil(neither?.parentAddress)
    }

    func testEndpointOnlyRowsAreRecognised() {
        XCTAssertEqual(sessions().map(\.isEndpointOnly), [false, false, true, false])
    }

    func testRunningDelegateIsRunningAndNamesWhoStartedIt() {
        let presence = YnhPresence.presence(of: "marr", root: root, in: sessions())
        XCTAssertEqual(presence, SeatPresence(kind: .running, startedBy: "ynw", bead: "ynw-1"))
    }

    func testIdleEndpointDelegateIsAttachedNotRunning() {
        let presence = YnhPresence.presence(of: "page", root: root, in: sessions())
        XCTAssertEqual(presence?.kind, .attached)
        XCTAssertEqual(presence?.startedBy, "ynw")
    }

    func testAnInteractiveSessionStartedOutsideTermQCountsAsRunning() {
        let presence = YnhPresence.presence(of: "ynw", root: root, in: sessions())
        XCTAssertEqual(presence?.kind, .running)
        XCTAssertNil(presence?.startedBy)
    }

    func testOnlySessionsInTheWheelhouseFolderCount() {
        XCTAssertNil(YnhPresence.presence(of: "marr", root: "/Users/me/elsewhere", in: sessions()))
        // The same harness running in another Wheelhouse is not this seat.
        let other = YnhPresence.presence(of: "marr", root: "/Users/me/collectivew", in: sessions())
        XCTAssertNil(other?.startedBy)
        XCTAssertEqual(other?.kind, .running)
    }

    func testRunningBeatsIdleAndUnreachableIsIgnored() {
        let rows = [
            YnhSession(address: "a2a:1", harness: "eno", mode: "delegate", status: "idle", cwd: root),
            YnhSession(address: "ynh:2", harness: "local--eno", mode: "delegate", status: "live", cwd: root),
            YnhSession(address: "a2a:3", harness: "gone", mode: "delegate", status: "unreachable", cwd: root),
        ]
        XCTAssertEqual(YnhPresence.presence(of: "eno", root: root, in: rows)?.kind, .running)
        XCTAssertNil(YnhPresence.presence(of: "gone", root: root, in: rows))
    }

    func testAnOrphanStillHasAProcess() {
        let rows = [YnhSession(address: "ynh:1", harness: "marr", mode: "delegate", status: "orphaned", cwd: root)]
        XCTAssertEqual(YnhPresence.presence(of: "marr", root: root, in: rows)?.kind, .running)
    }

    func testUnknownParentAddressGivesNoStarter() {
        let rows = [
            YnhSession(
                address: "ynh:1", harness: "marr", mode: "delegate", status: "live", cwd: root,
                parentAddress: "ynh:gone")
        ]
        XCTAssertNil(YnhPresence.presence(of: "marr", root: root, in: rows)?.startedBy)
    }

    func testFolderMatchingHandlesSubfoldersAndTrailingSlashes() {
        XCTAssertTrue(YnhPresence.isWithin("/a/b", root: "/a/b"))
        XCTAssertTrue(YnhPresence.isWithin("/a/b/c", root: "/a/b/"))
        XCTAssertFalse(YnhPresence.isWithin("/a/bc", root: "/a/b"))
        XCTAssertFalse(YnhPresence.isWithin("", root: "/a/b"))
        XCTAssertFalse(YnhPresence.isWithin("/a/b", root: ""))
    }

    func testOnlyProcessSessionsCanBeStoppedNewestFirst() {
        let json = """
            [{"address": "ynh:old", "harness": "local--marr", "status": "live", "cwd": "/Users/me/ynw",
              "started_at": "2026-12-21T09:00:00.5Z"},
             {"address": "ynh:new", "harness": "local--marr", "status": "unreachable", "cwd": "/Users/me/ynw",
              "started_at": "2026-12-21T10:00:00Z"},
             {"address": "a2a:http://127.0.0.1:1", "harness": "marr", "status": "idle", "cwd": "/Users/me/ynw",
              "source": "endpoint", "started_at": "0001-01-01T00:00:00Z"},
             {"address": "ynh:other", "harness": "local--eno", "status": "live", "cwd": "/Users/me/ynw"},
             {"address": "ynh:-rf", "harness": "local--marr", "status": "live", "cwd": "/Users/me/ynw"}]
            """
        let all = YnhPresence.parse(Data(json.utf8)) ?? []
        let stoppable = YnhPresence.stoppableSessions(of: "marr", root: root, in: all)
        XCTAssertEqual(stoppable.map(\.address), ["ynh:new", "ynh:old"])
        XCTAssertNotNil(all.first { $0.address == "ynh:old" }?.startedAt)
        XCTAssertNil(all.first { $0.address.hasPrefix("a2a:") }?.startedAt, "the zero time is no start time")
        XCTAssertFalse(all.first { $0.address.hasPrefix("a2a:") }?.isStoppable ?? true)
    }

    func testStopRefusesAnAddressThatIsNotAProcessSession() async {
        let endpoint = await YnhPresence.stop(address: "a2a:http://127.0.0.1:61184")
        XCTAssertNotNil(endpoint)
        let flag = await YnhPresence.stop(address: "--all")
        XCTAssertNotNil(flag)
        let dash = await YnhPresence.stop(address: "ynh:-x")
        XCTAssertNotNil(dash)
    }

    func testFindYnhUsesFirstExecutableCandidate() {
        XCTAssertNil(YnhPresence.findYnh(candidates: ["/nonexistent/ynh"]))
        XCTAssertEqual(YnhPresence.findYnh(candidates: ["/nonexistent/ynh", "/bin/sh"]), "/bin/sh")
    }
}

final class SeatStatusTests: XCTestCase {
    private func resolve(
        needsYou: Bool = false, terminal: Bool = false, kind: SeatPresence.Kind? = nil, bead: Bool = false,
        startedBy: String? = nil
    ) -> SeatStatus {
        SeatStatus.resolve(
            needsYou: needsYou, hasOpenTerminal: terminal,
            presence: kind.map { SeatPresence(kind: $0, startedBy: startedBy, bead: nil) },
            workedOnBeadRecently: bead)
    }

    func testTheBellComesFirstThenTheOwnTerminal() {
        XCTAssertEqual(resolve(needsYou: true, terminal: true, kind: .running, bead: true), .needsYou)
        XCTAssertEqual(resolve(terminal: true, kind: .running, bead: true), .open)
    }

    func testARunningSessionWithNoTerminalIsInTheBackgroundAndKeepsItsStarter() {
        XCTAssertEqual(resolve(kind: .running, bead: true, startedBy: "ynw"), .background(startedBy: "ynw"))
    }

    func testABeadHeartbeatSaysWorkingEvenWhenOnlyConnected() {
        XCTAssertEqual(resolve(kind: .attached, bead: true), .working)
        XCTAssertEqual(resolve(bead: true), .working)
    }

    func testReachableAndIdleIsConnectedAndNothingIsClosed() {
        XCTAssertEqual(resolve(kind: .attached), .connected)
        XCTAssertEqual(resolve(), .closed)
    }
}

final class ToolEnvironmentTests: XCTestCase {
    func testKeepsTheCurrentPathAndAddsTheToolsOwnFolderAndTheUsualOnes() {
        let path = ToolEnvironment.path(
            current: "/usr/bin:/bin", executable: "/opt/homebrew/bin/bd", extra: ["/opt/homebrew/bin", "/usr/bin"])
        XCTAssertEqual(path, "/usr/bin:/bin:/opt/homebrew/bin")
    }

    func testDoesNotRepeatAFolder() {
        let path = ToolEnvironment.path(current: "/a:/b:/a", executable: "/b/tool", extra: ["/a", "/c"])
        XCTAssertEqual(path, "/a:/b:/c")
    }

    func testCopesWithNoCurrentPathAndARelativeExecutable() {
        XCTAssertEqual(ToolEnvironment.path(current: nil, executable: "bd", extra: ["/x"]), "/x")
        XCTAssertEqual(ToolEnvironment.path(current: "", executable: nil, extra: []), "")
    }

    func testAGuiAppPathGainsHomebrewSoBdCanFindDolt() {
        let guiPath = "/usr/bin:/bin:/usr/sbin:/sbin"
        let env = ToolEnvironment.environment(for: "/opt/homebrew/bin/bd", inherited: ["PATH": guiPath])
        XCTAssertEqual(env["NO_COLOR"], "1")
        XCTAssertTrue(env["PATH"]?.split(separator: ":").contains("/opt/homebrew/bin") ?? false)
        XCTAssertTrue(env["PATH"]?.hasPrefix(guiPath) ?? false)
    }
}
