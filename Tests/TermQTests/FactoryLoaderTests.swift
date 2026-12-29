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
        try write(
            #"{"name": "docs-worker", "description": "Fixes docs", "default_vendor": "codex"}"#,
            to: "factories/docs/.agents/harness/plugin.json")
        let factory = try XCTUnwrap(FactoryLoader.discover(repoPath: repo.path).first)
        XCTAssertEqual(factory.harnessNames, ["docs-worker"])
        XCTAssertEqual(factory.harness?.description, "Fixes docs")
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

    func test_aTrackerIntake_isShownByItsName() throws {
        let lane = try lane("lanes:\n  t:\n    intake: [{ tracker: scanning, every: 1h }]")
        XCTAssertEqual(lane.intake, [.init(source: .tracker, query: "scanning", every: "1h")])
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

    /// The lane's own vendor, else the one ynf starts without one, whatever
    /// the harness says.
    func test_vendorsAndSources_areGatheredFromTheLanes() throws {
        try write(#"{"name": "h", "default_vendor": "codex"}"#, to: ".agents/harness/plugin.json")
        try write(
            """
            lanes:
              a: { intake: [{ github.webhook: {} }], run: { ynh: { focus: x } } }
              b: { kind: adopt, intake: [{ github.search: q }], run: { ynh: { vendor: claude } } }
              c: { intake: [{ jira.search: q }], run: { ynh: { harness: local/other } } }
              d: { run: { command: { argv: [x] } } }
            """, to: ".agents/factory/lanes.yaml")
        let factory = try XCTUnwrap(FactoryLoader.discover(repoPath: repo.path).first)
        XCTAssertEqual(factory.vendors, ["claude"])
        XCTAssertEqual(factory.sources, ["GitHub", "JIRA"])
        XCTAssertEqual(factory.lanes.map(factory.vendor(of:)), ["claude", "claude", "claude", nil])
        XCTAssertEqual(factory.lanes.map(\.adopts), [false, true, false, false])
    }

    /// `.` is the harness at the top of the repository a lane works on.
    func test_dotHarness_isTheOneBesideOnlyForARootFactory() throws {
        for folder in ["", "factories/a/"] {
            try write(#"{"name": "h", "default_vendor": "codex"}"#, to: "\(folder).agents/harness/plugin.json")
            try write(
                "lanes:\n  a: { run: { ynh: { harness: . } } }", to: "\(folder).agents/factory/lanes.yaml")
        }
        let found = FactoryLoader.discover(repoPath: repo.path)
        XCTAssertEqual(found.map { $0.harnessName(of: $0.lanes[0]) }, ["h", "."])
        XCTAssertEqual(found.map(\.vendors), [["claude"], ["claude"]])
        XCTAssertEqual(found.map(\.harnessNames), [["h"], ["h", "."]])
    }

    // MARK: - Issues

    func test_keyWithoutAVendor_isAnIssue() throws {
        try write(
            """
            lanes:
              bad: { run: { env: [SOME_API_KEY], ynh: { focus: x } } }
              named: { run: { env: [SOME_API_KEY], ynh: { vendor: codex } } }
              plain: { run: { env: [HTTPS_PROXY, GITHUB_TOKEN], ynh: { focus: x } } }
              command: { run: { env: [SOME_API_KEY], command: { argv: [x] } } }
            """, to: ".agents/factory/lanes.yaml")
        let factory = try XCTUnwrap(FactoryLoader.discover(repoPath: repo.path).first)
        XCTAssertEqual(factory.issues, [.keyWithoutVendor(lane: "bad")])
    }

    /// Only lanes that are on, and take the same kind of work, get in each
    /// other's way.
    func test_sameSearch_isAnIssueBetweenLanesThatAreOn() throws {
        try write(
            """
            lanes:
              a: { intake: [{ github.search: q }] }
              b: { intake: [{ github.search: q }] }
              off: { enabled: false, intake: [{ github.search: q }] }
              adopts: { kind: adopt, intake: [{ github.search: q }] }
              other: { intake: [{ github.search: z }] }
            """, to: ".agents/factory/lanes.yaml")
        let factory = try XCTUnwrap(FactoryLoader.discover(repoPath: repo.path).first)
        XCTAssertEqual(factory.issues, [.sameSearch(lanes: ["a", "b"])])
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

    func test_brokenHarness_isReported() throws {
        try write("repos: [o/r]", to: ".agents/factory/factory.yaml")
        try write("{", to: ".agents/harness/plugin.json")
        let factory = try XCTUnwrap(FactoryLoader.discover(repoPath: repo.path).first)
        XCTAssertNil(factory.harness)
        XCTAssertEqual(factory.issues, [.unreadable(file: "plugin.json")])
    }

    func test_wrongType_saysWhere() throws {
        try write("lanes:\n  a: { attempts: many }", to: ".agents/factory/lanes.yaml")
        let problem = try XCTUnwrap(FactoryLoader.discover(repoPath: repo.path).first?.problems.first)
        XCTAssertTrue(problem.reason.contains("lanes.a.attempts"), problem.reason)
    }

    // MARK: - Worktrees

    func test_worktrees_addOnlyWhatTheCheckoutLacks() throws {
        for folder in ["main/factories/a", "tree/factories/a", "tree/factories/b"] {
            try write("version: 1", to: "\(folder)/.agents/factory/lanes.yaml")
        }
        let found = FactoryLoader.discover(
            repoPath: repo.appendingPathComponent("main").path,
            worktrees: [.init(path: repo.appendingPathComponent("tree").path, branch: "feat/b")])
        let listed = Factory.distinct(found, preferring: [])
        XCTAssertEqual(listed.map(\.relativePath), ["factories/a", "factories/b"])
        XCTAssertEqual(listed.map(\.branch), [nil, "feat/b"])
    }

    func test_worktrees_sameContentsAreListedOnce_andARootOneIsNamedAfterTheRepository() throws {
        for (tree, repos) in [("one", "a/b"), ("two", "a/b"), ("three", "a/c")] {
            try write("repos: [\(repos)]", to: "\(tree)/.agents/factory/factory.yaml")
        }
        let found = FactoryLoader.discover(
            repoPath: repo.appendingPathComponent("main").path,
            worktrees: ["one", "two", "three"].map {
                .init(path: repo.appendingPathComponent($0).path, branch: $0)
            })
        XCTAssertEqual(Factory.distinct(found, preferring: []).map(\.branch), ["one", "three"])
        XCTAssertEqual(
            Factory.distinct(found, preferring: [{ $0.branch == "two" }]).map(\.branch), ["two", "three"])
        XCTAssertEqual(found.map(\.name), ["main", "main", "main"])
    }

    func test_lanesOfTheSameName_areDifferentRows() throws {
        for folder in ["factories/a/", "factories/b/"] {
            try write("lanes:\n  docs: {}", to: "\(folder).agents/factory/lanes.yaml")
        }
        let rows = FactoryLoader.discover(repoPath: repo.path).flatMap(\.laneRows)
        XCTAssertEqual(rows.map(\.lane.name), ["docs", "docs"])
        XCTAssertEqual(Set(rows.map(\.selection)).count, 2)
    }

    /// The person's own copy is kept over a scratch one that says the same.
    func test_scratchWorktrees_comeLast() throws {
        for (tree, repos) in [("scratch", "a/b"), ("other", "a/c"), ("mine", "a/b")] {
            try write("repos: [\(repos)]", to: "\(tree)/.agents/factory/factory.yaml")
        }
        let found = FactoryLoader.discover(
            repoPath: repo.appendingPathComponent("main").path,
            worktrees: ["scratch", "other", "mine"].map {
                .init(path: repo.appendingPathComponent($0).path, branch: $0, isScratch: $0 != "mine")
            })
        let listed = Factory.distinct(found, preferring: [])
        XCTAssertEqual(listed.map(\.branch), ["mine", "other"])
        XCTAssertEqual(listed.map(\.isScratch), [false, true])
    }

    /// A worktree added as a repository is another version under its main
    /// checkout, not a repository of its own.
    @MainActor
    func test_store_readsWorktrees_unlessAddedThemselves() async throws {
        let main = repo.appendingPathComponent("main").path
        let tree = repo.appendingPathComponent("tree").path
        let own = repo.appendingPathComponent("main/.worktrees/own").path
        let agent = repo.appendingPathComponent("main/.agent/worktrees/one").path
        for arguments in [
            ["init", "-q", main],
            [
                "-C", main, "-c", "user.name=t", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false",
                "commit", "-q", "--allow-empty", "-m", "x",
            ],
            ["-C", main, "worktree", "add", "-q", "-b", "feat/x", tree],
            ["-C", main, "worktree", "add", "-q", "-b", "agent", agent],
            ["-C", main, "worktree", "add", "-q", "-b", "own", own],
        ] {
            let git = Process()
            git.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            git.arguments = arguments
            try git.run()
            git.waitUntilExit()
            XCTAssertEqual(git.terminationStatus, 0)
        }
        try write("version: 1", to: "tree/factories/a/.agents/factory/lanes.yaml")

        let store = FactoryStore(ynf: { nil }, configs: { [] })
        await store.refresh(repositories: [.init(name: "Main", path: main)])
        XCTAssertEqual(store.groups.map(\.repository.name), ["Main"])
        XCTAssertEqual(store.groups.first?.factories.map(\.branch), ["feat/x"])
        XCTAssertEqual(store.groups.first?.factories.map(\.isScratch), [true])
        await store.refresh(repositories: [.init(name: "Main", path: main, worktreeFolder: repo.path)])
        XCTAssertEqual(store.groups.first?.factories.map(\.isScratch), [false], "in its worktree folder")

        for copy in ["main/.worktrees/own", "main/.agent/worktrees/one"] {
            try write("version: 1", to: "\(copy)/factories/b/.agents/factory/lanes.yaml")
        }
        await store.refresh(repositories: [.init(name: "Main", path: main)])
        XCTAssertEqual(
            store.groups.first?.factories.map(\.branch), ["own", "feat/x"], "own copy kept over the agent's")
        XCTAssertEqual(store.groups.first?.factories.map(\.isScratch), [false, true])
        for copy in [own, agent] { try FileManager.default.removeItem(atPath: copy + "/factories") }

        await store.refresh(repositories: [.init(name: "Main", path: main), .init(name: "Tree", path: tree)])
        XCTAssertEqual(store.groups.map(\.repository.name), ["Main"])
        XCTAssertEqual(store.groups.first?.factories.map(\.branch), ["feat/x"])
        XCTAssertEqual(store.groups.first?.factories.map(\.isScratch), [false], "added, so theirs")
    }

    // MARK: - Store

    /// One entry, showing the version ynf runs until another is picked.
    @MainActor
    func test_store_listsAFactoryOnce_andSwitchesBetweenItsVersions() async throws {
        let main = repo.appendingPathComponent("main").path
        let tree = repo.appendingPathComponent("tree").path
        try FileManager.default.createDirectory(atPath: main, withIntermediateDirectories: true)
        try write("repos: [a/b]", to: "main/factories/a/.agents/factory/factory.yaml")
        for arguments in [
            ["init", "-q", "-b", "main", main],
            [
                "-C", main, "-c", "user.name=t", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false",
                "commit", "-q", "--allow-empty", "-m", "x",
            ],
            ["-C", main, "worktree", "add", "-q", "-b", "feat/x", tree],
        ] {
            let git = Process()
            git.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            git.arguments = arguments
            try git.run()
            git.waitUntilExit()
            XCTAssertEqual(git.terminationStatus, 0)
        }
        try write("repos: [a/c]", to: "tree/factories/a/.agents/factory/factory.yaml")

        let target = FactoryYnfTarget(repo: "owner/main", path: "factories/a", ref: "feat/x")
        let store = FactoryStore(ynf: { nil }, configs: { [.init(factory: target)] })
        await store.refresh(repositories: [.init(name: "Main", path: main)])
        let shown = try XCTUnwrap(store.groups.first?.factories)
        XCTAssertEqual(shown.map(\.onBranch), ["feat/x"])
        XCTAssertTrue(store.isRunByYnf(shown[0]))
        let versions = store.versions(of: shown[0])
        XCTAssertEqual(versions.map(\.onBranch), ["main", "feat/x"])

        store.selection = .init(factory: shown[0].id)
        store.show(versions[0])
        XCTAssertEqual(store.selected?.repos, ["a/b"])
        await store.reload()
        XCTAssertEqual(store.selected?.repos, ["a/b"], "the pick is kept")

        // Copies that come to say the same, then differ again, don't move it.
        try write("repos: [a/b]", to: "tree/factories/a/.agents/factory/factory.yaml")
        await store.reload()
        XCTAssertEqual(store.selected?.onBranch, "main")
        XCTAssertEqual(store.versions(of: try XCTUnwrap(store.selected)).count, 1)
        try write("repos: [a/d]", to: "tree/factories/a/.agents/factory/factory.yaml")
        await store.reload()
        XCTAssertEqual(store.selected?.onBranch, "main")
    }

    func test_ynfTarget_isReadFromItsConfig() throws {
        try write("factory:\n  repo: o/n\n  path: factories/a\n  ref: b\n", to: ".ynf/config.yaml")
        XCTAssertEqual(
            FactoryYnfConfig.all(home: repo), [.init(factory: .init(repo: "o/n", path: "factories/a", ref: "b"))])
    }

    /// Back to board must not bring back the terminal set aside for a factory.
    @MainActor
    func test_closeToBoard_forgetsTheTerminalSetAside() {
        let store = FactoryStore(ynf: { nil })
        store.cardBeforeFactory = UUID()
        store.selection = .init(factory: "x")
        store.closeToBoard()
        XCTAssertNil(store.selection)
        XCTAssertNil(store.cardBeforeFactory)
    }

    @MainActor
    func test_store_groupsByRepository_andDropsAVanishedSelection() async throws {
        try write("version: 1", to: "factories/a/.agents/factory/lanes.yaml")
        let store = FactoryStore(ynf: { nil })
        let added = [
            FactoryStore.Repository(name: "One", path: repo.path),
            FactoryStore.Repository(name: "Same", path: repo.path + "/"),
            FactoryStore.Repository(name: "None", path: "/nowhere"),
        ]
        await store.refresh(repositories: added)
        XCTAssertEqual(store.groups.map(\.repository.name), ["One"])
        store.selection = store.groups.first?.factories.first.map { .init(factory: $0.id, lane: "gone") }
        XCTAssertEqual(store.selected?.name, "a")

        await store.refresh(repositories: added)
        XCTAssertNotNil(store.selection)
        XCTAssertNil(store.selection?.lane, "a lane that is gone is no longer picked")
        try FileManager.default.removeItem(at: repo.appendingPathComponent("factories"))
        await store.refresh(repositories: added)
        XCTAssertNil(store.selection)
        XCTAssertEqual(store.groups, [])
    }
}
