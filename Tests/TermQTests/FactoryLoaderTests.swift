import Foundation
import XCTest

@testable import TermQ

/// Finding ynf factories in a checkout, and reading their files the way ynf does.
final class FactoryLoaderTests: XCTestCase {
    private var repo: URL!

    override func setUpWithError() throws {
        repo = FileManager.default.temporaryDirectory.appendingPathComponent("FactoryLoaderTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: repo)
    }

    private func write(_ text: String, to path: String) throws {
        let url = repo.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    private func lane(_ yaml: String) throws -> FactoryLane {
        try write(yaml, to: ".agents/factory/lanes.yaml")
        let factory = try XCTUnwrap(FactoryLoader.discover(repoPath: repo.path).first)
        XCTAssertEqual(factory.problems, [])
        return try XCTUnwrap(factory.lanes.first)
    }

    // MARK: - Discovery

    func test_noFactory_findsNothing() throws {
        try write("name: x", to: "factories/README.md")
        try write("{}", to: "factories/empty/.agents/harness/plugin.json")
        XCTAssertEqual(FactoryLoader.discover(repoPath: repo.path), [])
        XCTAssertEqual(FactoryLoader.discover(repoPath: "/nowhere"), [])
    }

    func test_findsTheRootThenEachFactoryByName() throws {
        for folder in ["", "factories/b/", "factories/a/", "factories/.hidden/"] {
            try write("version: 1", to: "\(folder).agents/factory/lanes.yaml")
        }
        let found = FactoryLoader.discover(repoPath: repo.path)
        XCTAssertEqual(found.map(\.relativePath), [".", "factories/a", "factories/b"])
        XCTAssertEqual(found.map(\.name), [repo.lastPathComponent, "a", "b"])
    }

    func test_readsEveryFolderYnfReads_firstOneWins() throws {
        for folder in FactoryLoader.configFolders.reversed() {
            try write("version: 1\nrepos: ['o/\(folder.count)']", to: "\(folder)/factory.yaml")
            let factory = try XCTUnwrap(FactoryLoader.discover(repoPath: repo.path).first)
            XCTAssertTrue(factory.configPath.hasSuffix(folder), factory.configPath)
            XCTAssertEqual(factory.repos, ["o/\(folder.count)"])
        }
    }

    func test_harnessBesideTheFactory_isNamed() throws {
        try write("version: 1", to: "factories/docs/.agents/factory/factory.yaml")
        try write(#"{"name": "docs-worker"}"#, to: "factories/docs/.agents/harness/plugin.json")
        let factory = try XCTUnwrap(FactoryLoader.discover(repoPath: repo.path).first)
        XCTAssertEqual(factory.harnessNames, ["docs-worker"])
    }

    // MARK: - Lanes

    func test_readsALane() throws {
        let lane = try lane(
            """
            version: 1
            lanes:
              docs:
                enabled: false
                intake:
                  - github.search: 'repo:o/r is:issue label:"needs docs"'
                    every: 15m
                run:
                  image: worker:1
                  env: [SOME_KEY]
                  ynh: { vendor: codex, model: m1, focus: docs, budgets: { max_turns: 40 } }
                when:
                  outcome.stuck: escalate
                  converged: open_pr
                  ci_failed: { retry: 1, then: escalate }
                  changes_requested: { resume_with: review_comments, max: 2 }
                pr: { draft: false, allowed_paths: ['Docs/**'] }
                stop: { max_open_proposals: 2 }
                labels:
                  on_done: { remove: [working] }
                  on_claim: { add: [working], remove: [ready] }
            """)
        XCTAssertFalse(lane.enabled)
        XCTAssertEqual(lane.intake.first?.source, .github)
        XCTAssertEqual(lane.intake.first?.every, "15m")
        XCTAssertEqual(lane.intake.first?.shortQuery, #"label:"needs docs""#)
        XCTAssertEqual(lane.vendor, "codex")
        XCTAssertEqual(lane.model, "m1")
        XCTAssertEqual(lane.env, ["SOME_KEY"])
        XCTAssertEqual(lane.budgets, ["max_turns 40"])
        XCTAssertFalse(lane.draft)
        XCTAssertEqual(lane.allowedPaths, ["Docs/**"])
        XCTAssertEqual(lane.maxOpenProposals, 2)
        XCTAssertEqual(
            lane.outcomes.map { "\($0.name) \($0.reaction)" },
            [
                "converged open_pr", "changes_requested resume_with: review_comments, max: 2",
                "ci_failed retry: 1, then: escalate", "outcome.stuck escalate",
            ])
        XCTAssertEqual(lane.labels.map(\.event), ["on_claim", "on_done"])
    }

    /// ynf's own values where neither the lane nor `defaults` says.
    func test_bareLane_getsYnfsDefaults() throws {
        let lane = try lane("version: 1\nlanes:\n  bare: { kind: originate }")
        XCTAssertTrue(lane.enabled)
        XCTAssertEqual(lane.executor, "docker")
        XCTAssertEqual(lane.attempts, 3)
        XCTAssertTrue(lane.draft)
        XCTAssertNil(lane.vendor, "a vendor the lane doesn't name is never guessed")
    }

    func test_fileDefaults_applyUnlessTheLaneSaysOtherwise() throws {
        let lane = try lane(
            """
            version: 1
            defaults:
              executor: process
              attempts: 5
              egress: { allow: [a.example] }
              stop: { max_open_proposals: 9 }
              pr: { draft: false, protected_paths: [secret/**], allowed_paths: [x] }
              labels: { on_claim: { add: [default] }, on_done: { add: [done] } }
            lanes:
              one:
                attempts: 2
                pr: { allowed_paths: [y] }
                stop: { yield_floor: 0.5 }
                labels: { on_claim: { add: [own] } }
            """)
        XCTAssertEqual(lane.executor, "process")
        XCTAssertEqual(lane.attempts, 2)
        XCTAssertEqual(lane.allowedHosts, ["a.example"])
        XCTAssertNil(lane.maxOpenProposals, "stop is taken whole from the lane")
        XCTAssertFalse(lane.draft)
        XCTAssertEqual(lane.allowedPaths, ["y"])
        XCTAssertEqual(lane.protectedPaths, ["secret/**"])
        XCTAssertEqual(lane.labels.map(\.add), [["own"], ["done"]])
    }

    func test_jiraSearch_andAQueryOfOnlyCommonTerms() throws {
        let lane = try lane(
            "version: 1\nlanes:\n  j:\n    intake: [{ jira.search: 'project = X' }, { github.search: 'repo:o/r is:open' }]"
        )
        XCTAssertEqual(lane.intake.map(\.source), [.jira, .github])
        XCTAssertEqual(lane.intake.last?.shortQuery, "repo:o/r is:open")
    }

    func test_webhooksAndTopics_areShownToo() throws {
        let lane = try lane(
            """
            lanes:
              hooks:
                intake:
                  - github.webhook: { repos: [o/r], labels: [ready] }
                  - github.webhook: {}
                  - jira.webhook: { jql: 'project = X' }
                  - topic: { url: 'nats://q' }
                  - something.new: { x: 1 }
            """)
        XCTAssertEqual(lane.intake.map(\.source), [.githubWebhook, .githubWebhook, .jiraWebhook, .topic])
        XCTAssertEqual(
            lane.intake.map(\.shortQuery), [#"label:"ready""#, "GitHub webhook", "project = X", "nats://q"])
    }

    /// ynf runs a lane's command when it names that runner, or has no ynh block.
    func test_commandLane_usesTheCommandsImage_andNoVendor() throws {
        for run in [
            "{ image: a, command: { argv: [x], image: b } }",
            "{ runner: command, image: a, command: { argv: [x], image: b }, ynh: { vendor: codex } }",
        ] {
            let lane = try lane("lanes:\n  c:\n    run: \(run)")
            XCTAssertEqual(lane.image, "b")
            XCTAssertFalse(lane.usesYnh)
            XCTAssertNil(lane.vendor)
        }
        let both = try lane(
            "lanes:\n  c:\n    run: { image: a, command: { argv: [x], image: b }, ynh: { vendor: codex } }")
        XCTAssertEqual(both.image, "a")
        XCTAssertEqual(both.vendor, "codex")
    }

    // MARK: - Broken files

    func test_brokenFile_isReportedAndTheRestStillLoads() throws {
        try write("repos: [o/r]", to: ".agents/factory/factory.yaml")
        try write("lanes:\n  a: [unclosed", to: ".agents/factory/lanes.yaml")
        let factory = try XCTUnwrap(FactoryLoader.discover(repoPath: repo.path).first)
        XCTAssertEqual(factory.repos, ["o/r"])
        XCTAssertEqual(factory.problems.map(\.file), ["lanes.yaml"])
        XCTAssertTrue(try XCTUnwrap(factory.problems.first).reason.contains("line 2"), factory.problems[0].reason)
    }

    func test_wrongType_saysWhere() throws {
        try write("lanes:\n  a: { attempts: many }", to: ".agents/factory/lanes.yaml")
        let problem = try XCTUnwrap(FactoryLoader.discover(repoPath: repo.path).first?.problems.first)
        XCTAssertTrue(problem.reason.contains("lanes.a.attempts"), problem.reason)
    }

    // MARK: - Store

    /// Back to board must not bring back the terminal set aside for a factory.
    @MainActor
    func test_closeToBoard_forgetsTheTerminalSetAside() {
        let store = FactoryStore()
        store.cardBeforeFactory = UUID()
        store.selectedId = "x"
        store.closeToBoard()
        XCTAssertNil(store.selectedId)
        XCTAssertNil(store.cardBeforeFactory)
    }

    @MainActor
    func test_store_groupsByRepository_andDropsAVanishedSelection() async throws {
        try write("version: 1", to: "factories/a/.agents/factory/lanes.yaml")
        let store = FactoryStore()
        let added = [
            FactoryStore.Repository(name: "One", path: repo.path),
            FactoryStore.Repository(name: "Same", path: repo.path + "/"),
            FactoryStore.Repository(name: "None", path: "/nowhere"),
        ]
        await store.refresh(repositories: added)
        XCTAssertEqual(store.groups.map(\.repository.name), ["One"])
        store.selectedId = store.groups.first?.factories.first?.id
        XCTAssertEqual(store.selected?.name, "a")

        await store.refresh(repositories: added)
        XCTAssertNotNil(store.selectedId)
        try FileManager.default.removeItem(at: repo.appendingPathComponent("factories"))
        await store.refresh(repositories: added)
        XCTAssertNil(store.selectedId)
        XCTAssertEqual(store.groups, [])
    }
}
