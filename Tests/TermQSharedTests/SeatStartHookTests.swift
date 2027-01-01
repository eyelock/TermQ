import Foundation
import XCTest

@testable import TermQShared

/// What a seat loads at start, asked as its own hook asks.
final class SeatStartHookTests: XCTestCase {
    private let named = "ynm hook session-start --namespace seat/rook --namespace common=15%"

    private func manifest(_ commands: [String]) throws -> Data {
        let hooks = commands.map { ["command": $0] }
        return try JSONSerialization.data(withJSONObject: ["hooks": ["on_session_start": hooks]])
    }

    func testReadsTheHooksNamespacesAndSize() throws {
        let wake = #"for d in "$PLUGIN_ROOT" .codex; do bash "$d/wake.sh" --seat rook || true; done"#
        let hooks = try XCTUnwrap(SeatStartHook.parse(manifest: manifest([wake, named + " --memory=small"])))
        XCTAssertEqual(
            hooks, [SeatStartHook(namespaces: ["seat/rook", "common=15%"], memory: .small)])
        XCTAssertEqual(hooks.first?.places, ["seat/rook", "common"])
    }

    func testReadsAQuotedValueAndStopsAtTheEndOfTheCommand() {
        let hooks = SeatStartHook.parse(
            command: "/opt/bin/ynm hook session-start --namespace='seat/rook' --memory medium || true")
        XCTAssertEqual(hooks, [SeatStartHook(namespaces: ["seat/rook"], memory: .medium)])
    }

    func testAValueForAShellIsNotGuessedAt() {
        let hooks = SeatStartHook.parse(command: #"ynm hook session-start --namespace "user/$(id -un)=10%""#)
        XCTAssertEqual(hooks.map(\.needsShell), [true])
    }

    func testOtherCommandsAreNotStartHooks() throws {
        XCTAssertEqual(SeatStartHook.parse(command: "ynm hook prompt; echo ynm hook"), [])
        XCTAssertEqual(SeatStartHook.parse(manifest: try manifest([])), [])
        XCTAssertNil(SeatStartHook.parse(manifest: Data("[]".utf8)))
    }

    func testTheSizeInUseIsTheHooksThenTheEnvironmentsThenTheProjects() throws {
        let root = try folder()
        let hook = SeatStartHook(namespaces: [])
        func size(_ hook: SeatStartHook, _ environment: [String: String] = [:]) -> SeatMemorySize {
            SeatMemoryReader.sizeInUse(hook: hook, environment: environment, root: root.path, home: root.path + "/home")
        }
        XCTAssertEqual(size(hook), .large)
        let global = root.appendingPathComponent("home/.ynm")
        try FileManager.default.createDirectory(at: global, withIntermediateDirectories: true)
        try Data(#"{"context": {"size": "small"}}"#.utf8).write(to: global.appendingPathComponent("config.json"))
        XCTAssertEqual(size(hook), .small)
        let config = root.appendingPathComponent(".ynm")
        try FileManager.default.createDirectory(at: config, withIntermediateDirectories: true)
        try Data(#"{"context": {"size": "medium"}}"#.utf8).write(to: config.appendingPathComponent("config.json"))
        XCTAssertEqual(size(hook), .medium)
        XCTAssertEqual(size(hook, ["AGENT_MEMORY_SIZE": "small"]), .small)
        try Data(#"{"context": {"size": "large"}}"#.utf8)
            .write(to: config.appendingPathComponent("config.local.json"))
        XCTAssertEqual(size(hook), .large)
        XCTAssertEqual(size(SeatStartHook(namespaces: [], memory: .large), ["AGENT_MEMORY_SIZE": "small"]), .large)
        // A higher file's `context` replaces the lower one's, size or not.
        try Data(#"{"context": {}}"#.utf8).write(to: config.appendingPathComponent("config.local.json"))
        XCTAssertEqual(size(hook), .large)
    }

    func testABriefCountsAsInTheBlock() {
        let output =
            #"{"included": ["a"], "reasons": [{"id": "b", "reason": "brief"}, {"id": "a", "reason": "pinned"}]}"#
        XCTAssertEqual(SeatMemoryReader.parseStart(Data(output.utf8))?.included, ["a", "b"])
    }

    func testTheWheelhousesNameComesFromItsHooksWithoutALabel() {
        let hook = SeatStartHook(namespaces: ["wheelhouse/w1/seat/rook"])
        let harness = WheelhouseSeatHarness(launchFocus: nil, focuses: [], startHooks: [hook])
        let seat = WheelhouseSeat(name: "Rook", group: .crew, command: "rook")
        let house = Wheelhouse(
            root: "/h", roster: WheelhouseRoster(seats: [seat]), harnesses: ["rook": harness])
        XCTAssertEqual(house.memoryName, "w1")
    }

    func testAShellValueDoesNotHideANameWrittenOut() {
        let hooks = SeatStartHook.parse(
            command: #"ynm hook session-start --namespace wheelhouse/w1/seat/rook --namespace "user/$(id -un)""#)
        XCTAssertEqual(hooks.flatMap(\.literalPlaces), ["wheelhouse/w1/seat/rook"])
    }

    // MARK: The whole read, with a stand-in ynm

    func testAsksForEverySizeWithTheHooksNamespaces() async throws {
        let snapshot = try await read(hooks: [named])
        XCTAssertEqual(snapshot.memories.map(\.id), ["own", "new-own"])
        XCTAssertEqual(
            SeatMemorySize.allCases.map { snapshot.loaded(at: $0).map(\.id) },
            [["own"], ["own", "shared"], ["new-own", "own", "shared"]])
        XCTAssertEqual(snapshot.knownStart?.blocks[.medium]?.leftOut, 4)
        XCTAssertEqual(snapshot.knownStart?.sizeInUse, .large)
        XCTAssertEqual(snapshot.faults(at: .large), [])
    }

    func testAHookWithNoNamespaceLoadsEverySeatsNotesAndSaysSo() async throws {
        let snapshot = try await read(hooks: ["ynm hook session-start"])
        XCTAssertEqual(snapshot.loaded(at: .large).map(\.id), ["other"])
        XCTAssertEqual(snapshot.faults(at: .large), [.noNamespace, .noneOfOwn, .otherSeats])
    }

    func testEveryHooksBlockIsLoaded() async throws {
        let snapshot = try await read(hooks: [named, "ynm hook session-start"])
        XCTAssertEqual(snapshot.faults(at: .large), [.noNamespace, .severalHooks, .otherSeats])
        XCTAssertEqual(snapshot.loaded(at: .large).map(\.id), ["new-own", "own", "shared", "other"])
        XCTAssertNil(snapshot.knownStart?.blocks[.large]?.leftOut)
        XCTAssertEqual(snapshot.knownStart?.blocks[.large]?.parts, 2)
    }

    func testASizeSetInFrontOfTheHookCounts() {
        let hooks = SeatStartHook.parse(command: "AGENT_MEMORY_SIZE=small ynm hook session-start")
        XCTAssertEqual(hooks.map(\.memory), [.small])
    }

    func testWithoutAHookOnlyItsOwnNotesAreShown() async throws {
        let snapshot = try await read(hooks: [])
        XCTAssertEqual(snapshot.start, .noHook)
        XCTAssertEqual(snapshot.memories.map(\.id), ["own", "new-own"])
    }

    func testAYnmWithoutSizesIsSaidToBeTooOld() async throws {
        let snapshot = try await read(hooks: [named], contextFailure: "Nonexistent flag: --memory")
        XCTAssertEqual(snapshot.start, .needsNewerYnm)
    }

    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("seat-start-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func read(hooks commands: [String], contextFailure: String? = nil) async throws -> SeatMemorySnapshot {
        let root = try folder()
        func row(_ id: String, _ namespace: String, _ day: Int) -> String {
            """
            {"memoryId": "\(id)", "type": "semantic", "namespace": "\(namespace)", \
            "updatedAt": "2026-12-0\(day)T00:00:00Z", "current": {"content": "\(id)"}}
            """
        }
        let own = row("own", "seat/rook", 5)
        let newName = row("new-own", "wheelhouse/w1/seat/rook", 4)
        let shared = row("shared", "common", 3)
        let other = row("other", "seat/finch", 2)
        func block(_ ids: [String]) -> String {
            let included = ids.map { "\"\($0)\"" }.joined(separator: ",")
            return "echo '{\"markdown\": \"x\", \"leftOut\": 4, \"included\": [\(included)]}'"
        }
        let failure = contextFailure.map { "echo '\($0)' >&2; exit 2" } ?? ":"
        let script = """
            #!/bin/sh
            case "$*" in
              context*) \(failure) ;;
            esac
            case "$*" in
              "context --json --memory small --namespace"*) \(block(["own"])) ;;
              "context --json --memory medium --namespace"*) \(block(["own", "shared"])) ;;
              "context --json --memory large --namespace"*) \(block(["shared", "new-own", "own"])) ;;
              context*) \(block(["other"])) ;;
              "list --json --namespace seat/rook") echo '[\(own)]' ;;
              "list --json --namespace wheelhouse/w1/seat/rook") echo '[\(newName)]' ;;
              "list --json --namespace common") echo '[\(shared)]' ;;
              "list --json") echo '[\(own),\(newName),\(shared),\(other)]' ;;
              *) exit 9 ;;
            esac
            """
        let ynm = root.appendingPathComponent("ynm")
        try Data(script.utf8).write(to: ynm)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: ynm.path)
        let outcome = await SeatMemoryReader.read(
            ynm.path, seat: "rook", root: root.path, wheelhouse: "w1",
            hooks: commands.flatMap(SeatStartHook.parse(command:)))
        guard case .loaded(let snapshot) = outcome else {
            XCTFail("not read: \(outcome)")
            return SeatMemorySnapshot(seat: "rook", memories: [])
        }
        return snapshot
    }
}
