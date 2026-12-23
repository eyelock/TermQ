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
        SeatMemoryReader.parseList(Data(json.utf8), namespace: SeatMemoryReader.namespace(forSeat: "rook")) ?? []
    }

    private func snapshot(start: Set<String> = ["M1"]) -> SeatMemorySnapshot {
        SeatMemorySnapshot(memories: memories(), loadedAtStart: start)
    }

    func testOnlyThisSeatsLiveMemoriesAreKept() {
        // `seat/rookery` starts with `seat/rook`, and ynm returns it too.
        XCTAssertEqual(memories().map(\.id), ["M1", "M2", "M5"])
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
        XCTAssertNil(memories()[2].recency)
        XCTAssertEqual(memories()[2].kind, .other("dream"))
    }

    func testRejectsWhatIsNotAListAndAcceptsAnEmptyOne() {
        XCTAssertNil(SeatMemoryReader.parseList(Data("no memories".utf8), namespace: "seat/rook"))
        XCTAssertNil(SeatMemoryReader.parseList(Data("{}".utf8), namespace: "seat/rook"))
        XCTAssertEqual(SeatMemoryReader.parseList(Data("[]".utf8), namespace: "seat/rook"), [])
    }

    func testParsesWhatItStartsWith() {
        let start = SeatMemoryReader.parseStart(
            Data(#"{"markdown": "x", "included": ["M1", "M9"], "tokens": 1487, "truncated": false}"#.utf8))
        XCTAssertEqual(start, ["M1", "M9"])
        XCTAssertNil(SeatMemoryReader.parseStart(Data(#"{"markdown": ""}"#.utf8)))
    }

    func testCountsKnownKindsFirstAndOnlyWhatIsThere() {
        XCTAssertEqual(snapshot().counts().map(\.kind), [.procedural, .episodic, .other("dream")])
        XCTAssertEqual(snapshot().counts(startOnly: true).map(\.kind), [.procedural])
    }

    func testFiltersByKindStartAndWords() {
        let snapshot = snapshot()
        XCTAssertEqual(snapshot.filtered(kind: nil, startOnly: false, query: "").count, 3)
        XCTAssertEqual(snapshot.filtered(kind: .episodic, startOnly: false, query: "").map(\.id), ["M2"])
        XCTAssertEqual(snapshot.filtered(kind: nil, startOnly: true, query: "").map(\.id), ["M1"])
        XCTAssertEqual(snapshot.filtered(kind: nil, startOnly: false, query: "QUEUE lesson").map(\.id), ["M1"])
        XCTAssertEqual(snapshot.filtered(kind: nil, startOnly: false, query: "queue failed").map(\.id), [])
    }

    func testNothingIsLoadedAtStartWhenYnmCannotSay() {
        let snapshot = SeatMemorySnapshot(memories: memories(), loadedAtStart: nil)
        XCTAssertFalse(snapshot.memories.contains(where: snapshot.isLoadedAtStart))
    }
}
