import Foundation
import XCTest

@testable import TermQ

/// Reading a factory through `ynf lanes show` and `ynf factory show`.
final class FactoryYnfReaderTests: XCTestCase {
    private var repo: URL!

    /// Records what `lanes set` is given, and refuses it with `refusal`.
    private final class EditRunner: YNHCommandRunner, @unchecked Sendable {
        var edits: [[String]] = []
        var refusal: String?

        // swiftlint:disable:next function_parameter_count
        func run(
            executable: String, arguments: [String], environment: [String: String]?, currentDirectory: String?,
            onStdoutLine: (@Sendable (String) -> Void)?, onStderrLine: (@Sendable (String) -> Void)?
        ) async throws -> CommandRunner.Result {
            var exitCode: Int32 = 0
            var output = #"{"fingerprint": "sha256:a", "lanes": {"docs": {"effective": {}}}}"#
            if arguments[3] == "set" {
                edits.append(Array(arguments.dropFirst(2)))
                if let refusal { (exitCode, output) = (34, refusal) }
            } else if arguments[2] == "factory" {
                output = "{}"
            }
            return CommandRunner.Result(exitCode: exitCode, stdout: output, stderr: "", duration: 0)
        }
    }

    @MainActor
    func test_setEnabled_asksYnfWithWhatItRead() async throws {
        let runner = EditRunner()
        let store = FactoryStore(ynf: { FactoryYnf(path: "ynf", runner: runner, canEdit: true) })
        await store.refresh(repositories: [.init(name: "r", path: repo.path)])
        let factory = try XCTUnwrap(store.groups.first?.factories.first)

        await store.setEnabled(false, lane: "docs", in: factory)

        let file = factory.configPath + "/lanes.yaml"
        XCTAssertEqual(
            runner.edits, [["lanes", "set", "docs", "enabled=false", "--file", file, "--expect", "sha256:a"]])
        XCTAssertNil(store.editFailure)
        XCTAssertNil(store.saving)

        runner.refusal = #"{"error": {"code": 34, "reason": "stale_file", "message": "changed"}}"#
        await store.setEnabled(true, lane: "docs", in: factory)
        XCTAssertEqual(store.editFailure?.reason, "stale_file")
        XCTAssertEqual(store.editFailure?.subject, "\(factory.displayName) · docs")
    }

    @MainActor
    func test_ynfThatCannotEdit_offersNoSwitch() async throws {
        let runner = EditRunner()
        let store = FactoryStore(ynf: { FactoryYnf(path: "ynf", runner: runner) })
        await store.refresh(repositories: [.init(name: "r", path: repo.path)])
        let factory = try XCTUnwrap(store.groups.first?.factories.first)

        XCTAssertNil(factory.lanesFingerprint)
        await store.setEnabled(false, lane: "docs", in: factory)
        XCTAssertEqual(runner.edits, [])
        XCTAssertEqual(store.editFailure?.reason, "no_ynf")
    }

    /// Answers each `show` with the output given for its noun.
    private struct StubRunner: YNHCommandRunner {
        var outputs: [String: String]

        // swiftlint:disable:next function_parameter_count
        func run(
            executable: String, arguments: [String], environment: [String: String]?, currentDirectory: String?,
            onStdoutLine: (@Sendable (String) -> Void)?, onStderrLine: (@Sendable (String) -> Void)?
        ) async throws -> CommandRunner.Result {
            let output = outputs[arguments[2]]
            return CommandRunner.Result(
                exitCode: output == nil ? 30 : 0, stdout: output ?? "", stderr: "", duration: 0)
        }
    }

    override func setUpWithError() throws {
        repo = FileManager.default.temporaryDirectory.appendingPathComponent("FactoryYnfTests-\(UUID().uuidString)")
        let config = repo.appendingPathComponent(".agents/factory")
        try FileManager.default.createDirectory(at: config, withIntermediateDirectories: true)
        try "repos: [file/repo]".write(
            to: config.appendingPathComponent("factory.yaml"), atomically: true, encoding: .utf8)
        try "lanes:\n  from-file: {}".write(
            to: config.appendingPathComponent("lanes.yaml"), atomically: true, encoding: .utf8)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: repo)
    }

    private func read(_ outputs: [String: String]) async throws -> Factory {
        let found = try XCTUnwrap(FactoryLoader.discover(repoPath: repo.path).first)
        return await FactoryYnfReader.read(found, with: FactoryYnf(path: "ynf", runner: StubRunner(outputs: outputs)))
    }

    func test_takesWhatYnfShows() async throws {
        let factory = try await read([
            "factory": #"{"set": {"title": "Docs", "description": "Fixes docs", "repos": ["a/b"]}, "problems": []}"#,
            "lanes": """
            {"lanes": {"docs": {"effective": {
              "enabled": false, "kind": "originate", "attempts": 4,
              "intake": [{"github.search": "label:x", "every": "5m"}],
              "run": {"image": "i", "ynh": {"vendor": "codex", "model": "deep", "effort": "low",
                      "vendors": {"codex": {"env": ["K"]}, "claude": {}}}},
              "when": {"converged": "open_pr", "ci_failed": {"retry": 1, "then": "escalate"}},
              "stop": {"max_open_proposals": 2, "min_sample": 20}}}},
             "problems": [], "not_checked": []}
            """,
        ])
        XCTAssertEqual(factory.displayName, "Docs")
        XCTAssertEqual(factory.summary, "Fixes docs")
        XCTAssertEqual(factory.repos, ["a/b"])
        let lane = try XCTUnwrap(factory.lanes.first)
        XCTAssertEqual(factory.lanes.count, 1)
        XCTAssertEqual([lane.name, lane.vendor, lane.model, lane.effort], ["docs", "codex", "deep", "low"])
        XCTAssertEqual(lane.allowedVendors, ["claude", "codex"])
        XCTAssertEqual(lane.attempts, 4)
        XCTAssertFalse(lane.enabled)
        XCTAssertEqual(lane.outcomes.map(\.reaction), ["open_pr", "retry: 1, then: escalate"])
        XCTAssertEqual(factory.issues, [])
    }

    /// A lane with neither kind nor outcomes may only override one in the
    /// configuration repository; anything else ynf finds is a mistake.
    func test_problems_exceptWhatAnOverrideLacks() async throws {
        let found = [
            ("missing", "/lanes/over/kind"), ("missing", "/lanes/over/when"),
            ("missing", "/lanes/a~1b/kind"), ("missing", "/lanes/a~1b/when"),
            ("missing", "/lanes/partial/when"), ("wrong_type", "/lanes/over2/attempts"),
        ]
        .map { #"{"code": "\#($0.0)", "path": "\#($0.1)", "message": "m"}"# }
        .joined(separator: ",")
        let factory = try await read([
            "lanes": """
            {"lanes": {"over": {"effective": {"enabled": false}}, "a/b": {"effective": {}}, "none": {},
              "partial": {"effective": {"kind": "originate"}}},
             "problems": [\(found)],
             "not_checked": [{"code": "incomplete_lane", "path": "", "message": "m"}]}
            """
        ])
        XCTAssertEqual(factory.lanes.map(\.name), ["a/b", "none", "over", "partial"])
        XCTAssertEqual(factory.lanes.map(\.isOverride), [true, false, true, false])
        XCTAssertNil(factory.vendor(of: factory.lanes[2]), "the overridden lane decides")
        XCTAssertEqual(factory.problems.map(\.reason), ["/lanes/partial/when: m\n/lanes/over2/attempts: m"])
        XCTAssertEqual(factory.issues, [.invalid(file: "lanes.yaml")])
    }

    func test_aValueTermQCannotRead_stillShowsTheProblem() async throws {
        let problem = #""problems": [{"code": "wrong_type", "path": "/x", "message": "m"}]"#
        let factory = try await read([
            "factory": "{\"set\": {\"title\": 2026}, \(problem)}",
            "lanes": "{\"lanes\": {\"from-file\": {\"effective\": {\"attempts\": \"many\"}}}, \(problem)}",
        ])
        XCTAssertEqual(factory.lanes.map(\.name), ["from-file"])
        XCTAssertEqual(factory.repos, ["file/repo"])
        XCTAssertEqual(factory.problems.map(\.file), ["factory.yaml", "lanes.yaml"])
    }

    func test_fileDefaults_giveTheVendorWithoutYnf() throws {
        let lanes = "defaults: { ynh: { vendor: codex, model: deep } }\nlanes:\n  a: { run: { ynh: { focus: x } } }"
        try lanes.write(
            to: repo.appendingPathComponent(".agents/factory/lanes.yaml"), atomically: true, encoding: .utf8)
        let lane = try XCTUnwrap(FactoryLoader.discover(repoPath: repo.path).first?.lanes.first)
        XCTAssertEqual([lane.vendor, lane.model], ["codex", "deep"])
    }

    func test_whatYnfCannotShow_keepsWhatTermQRead() async throws {
        let factory = try await read(["lanes": "not json"])
        XCTAssertEqual(factory.lanes.map(\.name), ["from-file"])
        XCTAssertEqual(factory.repos, ["file/repo"])
        XCTAssertEqual(factory.problems, [])
    }
}
