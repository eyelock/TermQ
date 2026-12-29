import XCTest

@testable import TermQ

final class FactoryLaneFormTests: XCTestCase {
    private func value(_ json: String) throws -> FactoryValue {
        try JSONDecoder().decode(FactoryValue.self, from: Data(json.utf8))
    }

    private func form() throws -> FactoryLaneForm {
        let set = try value(
            #"{"intake":[{"github.search":"q","every":"15m"}],"run":{"env":["A"],"ynh":{"vendor":"claude"}},"#
                + #""when":{"converged":"open_pr","outcome.stuck":"escalate"}}"#)
        let effective = try value(#"{"attempts":3,"pr":{"draft":true}}"#)
        return FactoryLaneForm(lane: "a/b", fingerprint: "f", set: set, effective: effective)
    }

    private func field(_ name: String) throws -> FactoryLaneField {
        try XCTUnwrap(FactoryLaneField.all.first { $0.name == name })
    }

    func test_anUntouchedForm_changesNothing() throws {
        XCTAssertEqual(try form().changes, [])
        XCTAssertEqual(try form().inherited(field("attempts")), "3")
        XCTAssertEqual(try form().inherited(field("run.ynh.vendor")), "", "it is set")
    }

    func test_onlyWhatChanged_isSent() throws {
        var form = try form()
        form.texts[try field("attempts").id] = "2"
        form.texts[try field("run.env").id] = " B \n\nC\n"
        form.texts[try field("run.ynh.vendor").id] = ""
        form.texts[try field("when.outcome.stuck").id] = "{retry: 1, then: escalate}"
        XCTAssertEqual(
            form.changes,
            [
                .init(op: "unset", path: "/lanes/a~1b/run/ynh/vendor"),
                .init(op: "set", path: "/lanes/a~1b/run/env", value: .array([.string("B"), .string("C")])),
                .init(op: "set", path: "/lanes/a~1b/attempts", value: .int(2)),
                .init(
                    op: "set", path: "/lanes/a~1b/when/outcome.stuck",
                    value: .object(["retry": .int(1), "then": .string("escalate")])),
            ])
    }

    func test_searches_areReplacedWhole() throws {
        var form = try form()
        form.searches[0].query = "label:\"x\""
        XCTAssertEqual(
            form.changes,
            [
                .set(
                    ["lanes", "a/b", "intake"],
                    .array([.object(["github.search": .string("label:\"x\""), "every": .string("15m")])]))
            ])
    }

    func test_aTrackerIntake_savesHowOftenItSearches() throws {
        let set = try value(#"{"intake":[{"tracker":"scanning","every":"1h"}]}"#)
        var form = FactoryLaneForm(lane: "a", fingerprint: "f", set: set, effective: set)
        XCTAssertEqual(form.searches.map(\.key), ["tracker"])
        XCTAssertEqual(form.searches.map(\.query), ["scanning"])
        form.searches[0].every = "6h"
        XCTAssertEqual(
            form.changes,
            [
                .set(
                    ["lanes", "a", "intake"],
                    .array([.object(["tracker": .string("scanning"), "every": .string("6h")])]))
            ])
    }

    /// A script or an empty argument would be mangled as lines.
    func test_listsThatLinesCannotHold_areLeftAlone() throws {
        let set = try value(#"{"run":{"command":{"argv":["sh","-c","set -e\nmake\n"]},"env":["A"]}}"#)
        var form = FactoryLaneForm(lane: "a", fingerprint: "f", set: set, effective: .object([:]))
        XCTAssertTrue(form.isLocked(try field("run.command.argv")))
        XCTAssertFalse(form.isLocked(try field("run.env")))
        form.texts[try field("run.command.argv").id] = "bash"
        XCTAssertEqual(form.changes, [])
    }

    func test_mappings_readBackAsTheyWere() throws {
        let sensors = try value(
            #"{"unit":"go test -tags a,b ./...","lint":"make x, y: z","n":"3","c":"a #b","t":"{label.pkg}"}"#)
        XCTAssertEqual(FactoryValue.typed(sensors.inline), sensors)
        XCTAssertEqual(try value(#"{"retry":1,"then":"escalate"}"#).inline, "{retry: 1, then: escalate}")
    }

    func test_aLaneWithItsOwnRunExecutor_isEditedThere() throws {
        let set = try value(#"{"run":{"executor":"process"}}"#)
        var form = FactoryLaneForm(lane: "a", fingerprint: "f", set: set, effective: set)
        let executor = try XCTUnwrap(form.fields.first { $0.name == "run.executor" })
        XCTAssertFalse(form.fields.contains { $0.name == "executor" })
        form.texts[executor.id] = "docker"
        XCTAssertEqual(form.changes, [.set(["lanes", "a", "run", "executor"], .string("docker"))])
    }

    /// Read from the source file, as tests can't load the app's strings.
    func test_everySetting_hasAPlainName() throws {
        let strings = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Sources/TermQ/Resources/en.lproj/Localizable.strings").standardizedFileURL
        let named = try XCTUnwrap(NSDictionary(contentsOf: strings) as? [String: String])
        // `run.executor` is named as `executor` is.
        for key in FactoryLaneField.all.map(\.name) + ["github.search", "jira.search", "every"] {
            XCTAssertNotNil(named["factories.field.\(key)"], key)
        }
    }

    /// The changes reach ynf on standard input.
    func test_theCommandRunner_passesInput() async throws {
        let result = try await CommandRunner.run(executable: "/bin/cat", arguments: [], input: Data("hi".utf8))
        XCTAssertEqual(result.stdout, "hi")
        let unread = try await CommandRunner.run(
            executable: "/usr/bin/true", arguments: [], input: Data(count: 1 << 20))
        XCTAssertTrue(unread.didSucceed, "a child that reads nothing")
    }

    /// Against a stub: what is asked of ynf, and its refusal.
    func test_edit_sendsTheChangesAndReportsARefusal() async throws {
        var ynf = FactoryYnf(path: "/x/ynf")
        ynf.send = { _, arguments, input in
            let ok = arguments.contains("f") && String(data: input, encoding: .utf8)?.contains("unset") == true
            return CommandRunner.Result(
                exitCode: ok ? 34 : 0,
                stdout: #"{"error":{"reason":"stale_file","message":"changed"}}"#, stderr: "", duration: 0)
        }
        let factory = Factory(name: "a", path: "/a", relativePath: ".", configPath: "/a/.ynf")
        do {
            _ = try await FactoryYnfReader.edit([.unset(["lanes", "x"])], fingerprint: "f", in: factory, with: ynf)
            XCTFail("it was refused")
        } catch let failure as FactoryYnfReader.EditFailure {
            XCTAssertEqual(failure.reason, "stale_file")
        }
    }
}
