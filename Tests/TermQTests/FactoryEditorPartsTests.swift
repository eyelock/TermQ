import XCTest

@testable import TermQ

final class FactoryEditorPartsTests: XCTestCase {
    func testARepositoryOnAnotherServerKeepsItOutOfTheSearch() throws {
        let other = FactoryRepositoryName("git.corp.example.com/team/app")
        XCTAssertEqual(other.host, "git.corp.example.com")
        XCTAssertEqual(other.name, "team/app")
        let page = try XCTUnwrap(other.searchPage(#"repo:team/app label:"a b""#, pullRequests: false))
        XCTAssertEqual(page.host, "git.corp.example.com")
        XCTAssertEqual(page.path, "/search")
        XCTAssertTrue(page.absoluteString.contains("type=issues"))
        XCTAssertEqual(FactoryRepositoryName("team/app").host, "github.com")
    }

    func testTheYamlShowsTheDefaultsAndOnlyThatLane() {
        let text = """
            # a factory
            defaults:
              attempts: 3

            lanes:
              tidy:
                kind: originate  # from issues
                when:
                  converged: open_pr

              other:
                kind: adopt
            """
        XCTAssertEqual(
            FactoryLaneYaml.excerpt(lane: "tidy", of: text),
            """
            defaults:
              attempts: 3
            lanes:
              tidy:
                kind: originate  # from issues
                when:
                  converged: open_pr

            """)
    }

    func testAFileWithoutTheLaneIsShownWhole() {
        XCTAssertEqual(FactoryLaneYaml.excerpt(lane: "x", of: "lanes: {}\n"), "lanes: {}\n")
    }
}

final class FactoryLaneCheckTests: XCTestCase {
    func testChangesKeepSlashesBareForYnfsYaml() throws {
        let change = FactoryChange.set(["lanes", "tidy", "intake"], .string(#"repo:a/b label:"c""#))
        let body = String(decoding: try FactoryYnfReader.body(of: [change]), as: UTF8.self)
        XCTAssertFalse(body.contains(#"\/"#))
        XCTAssertTrue(body.contains("repo:a/b"))
    }

    func testARuleIsCheckedForPairsAndFactsItCanRead() {
        XCTAssertEqual(
            FactoryLaneCheck.rule(#"!facts.ticket.labels.exists(l, l == "a)b")"#, adopts: false), [])
        XCTAssertEqual(FactoryLaneCheck.rule("facts.pr.draft == false", adopts: true), [])
        XCTAssertEqual(FactoryLaneCheck.rule("facts.ticket.(", adopts: false).count, 1)
        XCTAssertEqual(FactoryLaneCheck.rule("facts.ticket.title == 'x'", adopts: false).count, 1)
        XCTAssertEqual(FactoryLaneCheck.rule("facts.pr.draft", adopts: false).count, 1)
    }
}
