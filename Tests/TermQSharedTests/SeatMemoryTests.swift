import Foundation
import XCTest

@testable import TermQShared

final class SeatMemoryTests: XCTestCase {
    /// Shaped like real `ynm list --json`, newest first.
    private let json = """
        [
          {"memoryId": "M1", "type": "procedural", "namespace": "seat/rook", "tags": ["deploy", "lesson"],
           "importance": 0.8, "pinned": true, "tombstoned": false, "versions": 2, "recency": 1,
           "createdAt": "2026-12-01T09:00:00.000Z", "updatedAt": "2026-12-20T10:30:00.250Z",
           "current": {"content": "Drain the queue first\\nThen run the delivery tests.", "summary": "Drain the queue first"}},
          {"memoryId": "M2", "type": "episodic", "namespace": "seat/rook/notes", "tags": [], "importance": 0.5,
           "pinned": false, "tombstoned": false, "versions": 1, "recency": 0.5, "updatedAt": "2026-12-06T00:00:00Z",
           "current": {"content": "# The release failed twice"}},
          {"memoryId": "M3", "type": "semantic", "namespace": "seat/rookery", "current": {"content": "Another seat's"}},
          {"memoryId": "M4", "type": "semantic", "namespace": "seat/rook", "tombstoned": true,
           "current": {"content": "Forgotten"}},
          {"memoryId": "M5", "type": "dream", "namespace": "seat/rook", "current": {"content": "A new kind"}},
          {"type": "semantic", "namespace": "seat/rook"}
        ]
        """

    private func memories() -> [SeatMemory] {
        SeatMemoryReader.parseList(Data(json.utf8)) ?? []
    }

    private func snapshot(
        start: [String] = ["M1"], own: [SeatMemory]? = nil, faults: [SeatStartFault] = []
    ) -> SeatMemorySnapshot {
        let all = memories()
        return SeatMemorySnapshot(
            seat: "rook",
            memories: own ?? all.filter { SeatMemoryNames.isPlace($0.namespace, ofSeat: "rook", wheelhouse: nil) },
            start: .known(
                SeatStart(sizeInUse: .medium, blocks: [.medium: SeatStartBlock(included: start)], notes: all)),
            hookFaults: faults)
    }

    func testForgottenAndUnnamedMemoriesAreDropped() {
        XCTAssertEqual(memories().map(\.id), ["M1", "M2", "M3", "M5"])
        // `seat/rookery` starts with `seat/rook`, and is another seat's.
        XCTAssertEqual(snapshot().memories.map(\.id), ["M1", "M2", "M5"])
    }

    func testReadsAMemorysFields() throws {
        let memory = try XCTUnwrap(memories().first)
        XCTAssertEqual(memory.kind, .procedural)
        XCTAssertEqual(memory.title, "Drain the queue first")
        XCTAssertEqual(memory.content, "Drain the queue first\nThen run the delivery tests.")
        XCTAssertEqual(memory.tags, ["deploy", "lesson"])
        XCTAssertEqual(memory.importance, 0.8)
        XCTAssertTrue(memory.isPinned)
        XCTAssertEqual(memory.versions, 2)
        XCTAssertEqual(memory.recency, 1)
        XCTAssertEqual(memory.updatedAt?.timeIntervalSince1970 ?? 0, 1_797_762_600.25, accuracy: 0.01)
    }

    func testTitleFallsBackToTheContentsFirstLineWithoutItsHeadingMarks() {
        XCTAssertEqual(memories()[1].title, "The release failed twice")
    }

    func testAMissingRecencyIsUnknownNotZero() {
        XCTAssertNil(memories()[3].recency)
        XCTAssertEqual(memories()[3].kind, .other("dream"))
    }

    func testRejectsWhatIsNotAListAndAcceptsAnEmptyOne() {
        XCTAssertNil(SeatMemoryReader.parseList(Data("no memories".utf8)))
        XCTAssertNil(SeatMemoryReader.parseList(Data("{}".utf8)))
        XCTAssertEqual(SeatMemoryReader.parseList(Data("[]".utf8)), [])
    }

    func testParsesABlock() {
        let block = SeatMemoryReader.parseStart(
            Data(#"{"markdown": "a🧠", "included": ["M1", "M9"], "leftOut": 7, "truncated": true}"#.utf8))
        // Counted as ynm counts, in UTF-16.
        XCTAssertEqual(block, SeatStartBlock(included: ["M1", "M9"], characters: 3, leftOut: 7))
        XCTAssertNil(SeatMemoryReader.parseStart(Data(#"{"markdown": ""}"#.utf8)))
    }

    func testCountsKnownKindsFirstAndOnlyWhatIsThere() {
        XCTAssertEqual(snapshot().counts().map(\.kind), [.procedural, .episodic, .other("dream")])
        XCTAssertEqual(snapshot().counts(startSize: .medium).map(\.kind), [.procedural])
    }

    func testFiltersByKindBlockAndWords() {
        let snapshot = snapshot()
        XCTAssertEqual(snapshot.filtered(kind: nil, query: "").count, 3)
        XCTAssertEqual(snapshot.filtered(kind: .episodic, query: "").map(\.id), ["M2"])
        XCTAssertEqual(snapshot.filtered(kind: nil, startSize: .medium, query: "").map(\.id), ["M1"])
        XCTAssertEqual(snapshot.filtered(kind: nil, startSize: .small, query: "").map(\.id), [])
        XCTAssertEqual(snapshot.filtered(kind: nil, query: "QUEUE lesson").map(\.id), ["M1"])
        XCTAssertEqual(snapshot.filtered(kind: nil, query: "queue failed").map(\.id), [])
    }

    func testTheBlockListsOwnThenOtherSeatsAndSaysSo() {
        let snapshot = snapshot(start: ["M3", "M1", "gone"])
        XCTAssertEqual(snapshot.loaded(at: .medium).map(\.id), ["M1", "M3"])
        XCTAssertEqual(snapshot.unread(at: .medium), 1)
        XCTAssertEqual(snapshot.faults(at: .medium), [.otherSeats])
    }

    func testStartingWithNoneOfItsOwnIsAFaultOnlyWhenItHasSome() {
        XCTAssertEqual(
            snapshot(start: ["M3"], faults: [.noNamespace]).faults(at: .medium),
            [.noNamespace, .noneOfOwn, .otherSeats])
        XCTAssertEqual(snapshot(start: [], own: []).faults(at: .medium), [])
    }

    func testBothNameForms() {
        XCTAssertEqual(
            SeatMemoryNames.places(forSeat: "rook", wheelhouse: "w1"), ["seat/rook", "wheelhouse/w1/seat/rook"])
        XCTAssertEqual(SeatMemoryNames.places(forSeat: "rook", wheelhouse: nil), ["seat/rook"])
        func owner(_ namespace: String) -> SeatMemoryNames.Owner {
            SeatMemoryNames.owner(of: namespace, seat: "rook", wheelhouse: "w1")
        }
        XCTAssertEqual(owner("seat/rook"), .ownSeat)
        XCTAssertEqual(owner("wheelhouse/w1/seat/rook/notes"), .ownSeat)
        XCTAssertEqual(owner("seat/rookery"), .otherSeat)
        XCTAssertEqual(owner("wheelhouse/w1/seat/finch"), .otherSeat)
        // The same seat name in another Wheelhouse.
        XCTAssertEqual(owner("wheelhouse/w2/seat/rook"), .otherSeat)
        XCTAssertEqual(owner("user/sam"), .human)
        XCTAssertEqual(owner("wheelhouse/w1/human/sam"), .human)
        XCTAssertEqual(owner("wheelhouse/w1/shared"), .shared)
        XCTAssertEqual(owner("common"), .shared)
    }
}
