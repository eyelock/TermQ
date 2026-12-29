import Foundation
import TermQCore
import TermQShared
import XCTest

@testable import TermQ

/// The tickets `ynf items ls` reports, and which lane each belongs to.
final class FactoryRunTests: XCTestCase {
    /// Trimmed from what ynf reported for a real run.
    private static let listed = """
        {"items": [
          {"key": "item/github.com/o/r/issues/2", "kind": "originate", "lane": "docs",
           "ticket": {"host": "github.com", "key": "o/r#2"}, "forge": "github.com", "repo": "o/r", "number": 2,
           "state": "in_review", "reason": "#4: CI green", "pr": 4, "attempts": 0,
           "last_run": {"id": "x", "outcome": "converged", "finished": "2026-12-22T20:29:11.671935Z"},
           "updated": "2026-12-22T20:29:58.499352Z"},
          {"key": "item/github.com/o/r/issues/3", "lane": "docs",
           "ticket": {"host": "github.com", "key": "o/r#3"}, "forge": "github.com", "repo": "o/r", "number": 3,
           "state": "escalated", "reason": "outcome.error",
           "last_run": {"outcome": "error", "detail": "worker error"}, "updated": "2026-12-22T21:00:00Z"}
        ]}
        """

    private struct StubRunner: YNHCommandRunner {
        // swiftlint:disable:next function_parameter_count
        func run(
            executable: String, arguments: [String], environment: [String: String]?, currentDirectory: String?,
            onStdoutLine: (@Sendable (String) -> Void)?, onStderrLine: (@Sendable (String) -> Void)?
        ) async throws -> CommandRunner.Result {
            arguments.contains("retry")
                ? CommandRunner.Result(exitCode: 1, stdout: "", stderr: "not escalated", duration: 0)
                : CommandRunner.Result(exitCode: 0, stdout: FactoryRunTests.listed, stderr: "", duration: 0)
        }
    }

    private let ynf = FactoryYnf(path: "ynf", runner: StubRunner())

    func test_readsRuns_andGivesEachItsLinks() async throws {
        let runs = try await FactoryYnfReader.runs(with: ynf)
        XCTAssertEqual(runs.map(\.state), ["in_review", "escalated"])
        XCTAssertEqual(runs.map(\.account), ["#4: CI green", "worker error"])
        XCTAssertEqual(runs.map(\.canRetry), [false, true])
        XCTAssertEqual(runs[0].ticketURL?.absoluteString, "https://github.com/o/r/issues/2")
        XCTAssertEqual(runs[0].pullRequestURL?.absoluteString, "https://github.com/o/r/pull/4")
        XCTAssertNil(runs[1].pullRequestURL)
        XCTAssertNotNil(runs[0].updatedDate)
        XCTAssertNotNil(runs[1].updatedDate)
    }

    func test_aRunBelongsToTheFactoryThatWorksOnItsRepository() async throws {
        let runs = try await FactoryYnfReader.runs(with: ynf)
        var factory = Factory(name: "f", path: "/f", relativePath: ".", configPath: "/f/c")
        let lane = FactoryLane(name: "docs", lane: LaneSettings(), defaults: nil)
        XCTAssertEqual(factory.runs(of: lane, in: runs), [])
        factory.repos = ["github.com/o/r"]
        XCTAssertEqual(factory.runs(of: lane, in: runs).map(\.ticket.key), ["o/r#3", "o/r#2"], "newest first")
        XCTAssertEqual(factory.runs(of: FactoryLane(name: "other", lane: LaneSettings(), defaults: nil), in: runs), [])
    }

    func test_eachFactory_isRunByTheConfigThatNamesIt() {
        var factory = Factory(name: "f", path: "/r/factories/x", relativePath: "factories/x", configPath: "/r/c")
        factory.branch = "pilot"
        let other = FactoryYnfConfig(factory: .init(repo: "o/r", path: "factories/y"))
        let onMain = FactoryYnfConfig(file: "/a.yaml", factory: .init(repo: "o/r", path: "factories/x"))
        let onBranch = FactoryYnfConfig(
            file: "/b.yaml", factory: .init(repo: "o/r", path: "factories/x", ref: "pilot"))
        func running(_ configs: [FactoryYnfConfig]) -> FactoryYnfConfig? {
            FactoryYnfConfig.running(factory, in: "/r", of: configs)
        }
        XCTAssertEqual(running([other, onMain, onBranch]), onBranch)
        XCTAssertEqual(running([other, onMain]), onMain)
        XCTAssertNil(running([other]))
        XCTAssertEqual(running([FactoryYnfConfig()]), FactoryYnfConfig())
        XCTAssertEqual(
            FactoryCommand.sweep(lane: "a", config: "/a b.yaml"), "ynf -v --config '/a b.yaml' sweep --lane 'a'")
    }

    func test_configs_areTheDefaultThenTheOthersThatNameAFactory() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder = home.appendingPathComponent(try XCTUnwrap(FactoryLoader.configFolders.first))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        for (name, text) in [
            ("config.yaml", "factory: { repo: o/r }"), ("b.yaml", "factory: { repo: o/s, ref: x }"),
            ("secrets.yaml", "token: t"), ("config.yaml.bak", "factory: { repo: o/t }"),
        ] {
            try Data(text.utf8).write(to: folder.appendingPathComponent(name))
        }
        let found = FactoryYnfConfig.all(home: home)
        XCTAssertEqual(found.map { $0.factory?.repo }, ["o/r", "o/s"])
        XCTAssertEqual(found.map { $0.file.map { URL(fileURLWithPath: $0).lastPathComponent } }, [nil, "b.yaml"])
    }

    func test_setUp_writesAConfigThatNamesTheFactory_andNeverOverAnother() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let repo = root.appendingPathComponent("tools")
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        for arguments in [
            ["init", "-q", "-b", "main"], ["remote", "add", "origin", "git@github.com:o/tools.git"],
            [
                "-c", "user.name=t", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false", "commit",
                "-q", "--allow-empty", "-m", "x",
            ],
        ] {
            _ = try await GitServiceShared.runGitCommand(repoPath: repo.path, args: arguments)
        }
        var factory = Factory(name: "f", path: repo.path, relativePath: "factories/a", configPath: "/c")
        factory.branch = "main"
        do {
            _ = try await FactoryConfigWriter.write(factory, repository: repo.path, home: root)
            XCTFail("the branch isn't on origin")
        } catch {
            XCTAssertEqual(error as? FactoryConfigWriter.Failure, .notPushed(branch: "main"))
        }
        _ = try await GitServiceShared.runGitCommand(
            repoPath: repo.path, args: ["update-ref", "refs/remotes/origin/main", "HEAD"])

        let first = try await FactoryConfigWriter.write(factory, repository: repo.path, home: root)
        let second = try await FactoryConfigWriter.write(factory, repository: repo.path, home: root)
        XCTAssertEqual([first, second].map(\.lastPathComponent), ["config-a.yaml", "config-a-2.yaml"])
        let configs = FactoryYnfConfig.all(home: root)
        XCTAssertEqual(
            FactoryYnfConfig.running(factory, in: repo.path, of: configs)?.factory,
            .init(repo: "o/tools", path: "factories/a", ref: "main"))
    }

    func test_takeOver_opensTheBranchInAWorktreeOfItsOwn() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let origin = root.appendingPathComponent("origin").path
        let clone = root.appendingPathComponent("clone").path
        try FileManager.default.createDirectory(atPath: origin, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        for (path, arguments) in [
            (origin, ["init", "-q", "-b", "main"]),
            (
                origin,
                [
                    "-c", "user.name=t", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false",
                    "commit", "-q", "--allow-empty", "-m", "x",
                ]
            ),
            (root.path, ["clone", "-q", origin, clone]),
            (origin, ["branch", "ynf/issue-1"]),
        ] {
            _ = try await GitServiceShared.runGitCommand(repoPath: path, args: arguments)
        }
        let folder = clone + "/.worktrees"

        let made = try await FactoryTakeOver.worktree(of: "ynf/issue-1", repository: clone, folder: folder)
        let branch = try await GitServiceShared.getCurrentBranch(path: made)
        XCTAssertEqual(branch, "ynf/issue-1")
        let again = try await FactoryTakeOver.worktree(of: "ynf/issue-1", repository: clone, folder: folder)
        XCTAssertEqual(
            URL(fileURLWithPath: again).resolvingSymlinksInPath(), URL(fileURLWithPath: made).resolvingSymlinksInPath())
        let main = try await GitServiceShared.getCurrentBranch(path: clone)
        XCTAssertEqual(main, "main", "what was checked out stays")
    }

    @MainActor
    func test_aRefusedRetry_isReported() async throws {
        let runner = ynf
        let store = FactoryStore(ynf: { runner }, configs: { [.init()] })
        let listed = try await FactoryYnfReader.runs(with: runner)
        let run = try XCTUnwrap(listed.last)
        await store.retry(run)
        XCTAssertEqual(store.editFailure?.message, "not escalated")
        XCTAssertEqual(store.editFailure?.isRetry, true)
        XCTAssertEqual(store.runs.count, 2)
        XCTAssertNil(store.runsFailure)
        XCTAssertEqual(store.retrying, [])
    }

    private struct FixedRunner: YNHCommandRunner {
        let exitCode: Int32
        let output: String

        // swiftlint:disable:next function_parameter_count
        func run(
            executable: String, arguments: [String], environment: [String: String]?, currentDirectory: String?,
            onStdoutLine: (@Sendable (String) -> Void)?, onStderrLine: (@Sendable (String) -> Void)?
        ) async throws -> CommandRunner.Result {
            CommandRunner.Result(exitCode: exitCode, stdout: output, stderr: output, duration: 0)
        }
    }

    @MainActor
    func test_noItems_isNotAFailure_butARefusalIs() async throws {
        let none = FactoryStore(ynf: {
            FactoryYnf(path: "ynf", runner: FixedRunner(exitCode: 0, output: #"{"items": null}"#))
        })
        await none.refresh(repositories: [])
        XCTAssertNil(none.runsFailure)

        let refused = FactoryStore(ynf: {
            FactoryYnf(path: "ynf", runner: FixedRunner(exitCode: 20, output: "no token"))
        })
        await refused.refresh(repositories: [])
        XCTAssertEqual(refused.runsFailure, "no token")
    }

    func test_aLaneNeedsItsOwnAndItsVendorsVariables() {
        var lane = FactoryLane(name: "docs", lane: LaneSettings(), defaults: nil)
        lane.env = ["B_TOKEN", "A_KEY"]
        lane.vendorEnv = ["V_KEY"]
        XCTAssertEqual(lane.missingVariables(from: ["B_TOKEN"]), ["A_KEY", "V_KEY"])
        XCTAssertEqual(
            FactoryCommand.sweep(lane: "docs", ynf: "/a b/ynf"), "'/a b/ynf' -v sweep --lane 'docs'")
    }

    /// The name comes from a repository and is typed into a shell holding secrets.
    func test_theRunCommand_isOnlyMadeForAPlainLaneName() {
        XCTAssertEqual(FactoryCommand.sweep(lane: "lint-paydown.v2"), "ynf -v sweep --lane 'lint-paydown.v2'")
        XCTAssertEqual(FactoryCommand.sweep(lane: "docs", now: true), "ynf -v sweep --now --lane 'docs'")
        for name in ["", "-v", "a b", "a'b", "a;b", "a\u{3}rm x\n", "a\nb"] {
            XCTAssertNil(FactoryCommand.sweep(lane: name), name.debugDescription)
        }
    }

    /// Neither saved with the card nor kept once it has run.
    @MainActor
    func test_aOneOffCommand_isNotSaved() throws {
        let card = TerminalCard(columnId: UUID(), initCommand: "x")
        card.runsInitCommandOnce = true
        let saved = try JSONDecoder().decode(TerminalCard.self, from: JSONEncoder().encode(card))
        XCTAssertFalse(saved.runsInitCommandOnce)
    }

    func test_aFactory_opensAtWhatWasAskedFor_elseWhatIsWaiting() {
        XCTAssertEqual(FactoryDetailTab.opening(lane: nil, waiting: 2), .needsYou)
        XCTAssertEqual(FactoryDetailTab.opening(lane: nil, waiting: 0), .lanes)
        XCTAssertEqual(FactoryDetailTab.opening(lane: "docs", waiting: 2), .lanes)
    }
}
