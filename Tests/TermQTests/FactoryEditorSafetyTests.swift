import XCTest

@testable import TermQ

final class FactoryEditorSafetyTests: XCTestCase {
    func testARemoteNamesItsRepository() throws {
        let wanted = FactoryRepositoryName("acme/api")
        for remote in ["git@github.com:acme/api.git", "https://github.com/Acme/api", "ssh://git@github.com/acme/api/"] {
            XCTAssertTrue(try XCTUnwrap(FactoryRepositoryName(remote: remote)).isSame(as: wanted), remote)
        }
        XCTAssertFalse(try XCTUnwrap(FactoryRepositoryName(remote: "git@github.com:other/api")).isSame(as: wanted))
        XCTAssertNil(FactoryRepositoryName(remote: "/srv/git/api.git"))
    }

    func testAConditionDoesNotChangeWhatTheRuleMeant() {
        XCTAssertEqual(FactoryLaneCheck.adding("c", to: ""), "c")
        XCTAssertEqual(FactoryLaneCheck.adding("c", to: "a"), "a && c")
        XCTAssertEqual(FactoryLaneCheck.adding("c", to: "a || b"), "(a || b) && c")
    }

    func testAnEitherLabelTermAndATypeTermAreUnderstood() {
        var query = FactorySearchQuery("type:issue label:bug,docs")
        XCTAssertEqual(query.labels, [])
        query.labels = ["new"]
        XCTAssertEqual(query.text, #"type:issue label:bug,docs label:"new""#)
        query.type = "pr"
        XCTAssertEqual(query.text, #"is:pr label:bug,docs label:"new""#)
    }

    func testACopyStaysInTheRepository() throws {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let root = folder.appendingPathComponent("repo")
        let outside = folder.appendingPathComponent("outside")
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        try files.createDirectory(at: outside, withIntermediateDirectories: true)
        try files.createSymbolicLink(at: root.appendingPathComponent("away"), withDestinationURL: outside)
        defer { try? files.removeItem(at: folder) }
        XCTAssertTrue(FactoryHarnessChoice.isInside("harnesses/x", of: root))
        for path in ["away/x", "../x", "/x", "", "."] {
            XCTAssertFalse(FactoryHarnessChoice.isInside(path, of: root), path)
        }
    }

    func testRemovingEveryEntryOfAnInheritedListWritesAnEmptyOne() throws {
        let inherited = FactoryValue.typed("{run: {env: [A]}}")
        var form = FactoryLaneForm(lane: "tidy", fingerprint: "f", set: .object([:]), effective: inherited)
        XCTAssertEqual(form.changes, [])
        let field = try XCTUnwrap(form.fields.first { $0.name == "run.env" })
        form.emptied.insert(field.id)
        XCTAssertEqual(form.changes, [.set(["lanes", "tidy", "run", "env"], .array([]))])
    }
}
