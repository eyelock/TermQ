import XCTest

@testable import TermQ

final class FactoryEditorTests: XCTestCase {
    func test_searchPickers_changeOnlyTheirOwnTerms() {
        var query = FactorySearchQuery(#"repo:a/b is:issue sort:created label:"x y""#)
        XCTAssertEqual(query.repository, "a/b")
        XCTAssertEqual(query.labels, ["x y"])
        query.labels = ["x y", "z"]
        query.type = "pr"
        query.openOnly = true
        XCTAssertEqual(query.text, #"repo:a/b is:pr sort:created label:"x y" label:"z" is:open"#)
    }

    func test_howItWorks_decidesTheFocusAndProfile() throws {
        let set = try JSONDecoder().decode(
            FactoryValue.self, from: Data(#"{"run":{"ynh":{"focus":"f","profile":"p"}}}"#.utf8))
        let form = FactoryLaneForm(lane: "a", fingerprint: "x", set: set, effective: set)
        var draft = FactoryAgentDraft()
        draft.mode = .ticket
        XCTAssertEqual(draft.applied(to: form).changes, [.unset(["lanes", "a", "run", "ynh", "focus"])])
        draft.mode = .prompt
        draft.promptName = "new-one"
        draft.prompt = "Do it"
        XCTAssertTrue(draft.isPromptReady)
        XCTAssertEqual(
            draft.applied(to: form).changes,
            [
                .set(["lanes", "a", "run", "ynh", "focus"], .string("new-one")),
                .unset(["lanes", "a", "run", "ynh", "profile"]),
            ])
    }

    /// Only the harness's own parts are copied, never the repository around it.
    func test_copyingAHarness_takesOnlyItsParts() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("source")
        for file in [".agents/harness/plugin.json", "skills/s.md", "src/main.swift"] {
            let url = source.appendingPathComponent(file)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(#"{"name":"h","focuses":{"d":{"prompt":"p"}},"profiles":{"q":{}}}"#.utf8).write(to: url)
        }
        let repository = root.appendingPathComponent("repo")
        try FactoryHarnessChoice.copy(from: source, to: repository.appendingPathComponent("harnesses/h"))
        let found = FactoryHarnessChoice.all(in: repository)
        XCTAssertEqual(found.map(\.path), ["harnesses/h"])
        XCTAssertEqual(found.first?.profiles, ["q"])
        XCTAssertEqual(found.first?.focuses["d"]?.prompt, "p")
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: repository.appendingPathComponent("harnesses/h/src").path))
    }
}
