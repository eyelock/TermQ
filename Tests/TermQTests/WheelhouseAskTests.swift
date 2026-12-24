import TermQShared
import XCTest

@testable import TermQ

@MainActor
final class WheelhouseAskTests: XCTestCase {
    func testOnlyClaudeIsSentAnEffortLevel() {
        XCTAssertEqual(
            HarnessLaunchCoordinator.fastArguments(vendor: "claude", ynhCapabilities: "0.15.0"),
            ["--model=fast", "--effort=high"])
        XCTAssertEqual(
            HarnessLaunchCoordinator.fastArguments(vendor: "codex", ynhCapabilities: "0.16.0"), ["--model=fast"])
    }

    func testAnOlderYnhIsNotAskedForATier() {
        XCTAssertEqual(HarnessLaunchCoordinator.fastArguments(vendor: "claude", ynhCapabilities: "0.11.0"), [])
        XCTAssertEqual(HarnessLaunchCoordinator.fastArguments(vendor: "claude", ynhCapabilities: nil), [])
    }

    func testVendorArgumentsComeBeforeThePrompt() {
        var config = HarnessLaunchConfig(
            harnessID: "local/rook", vendorID: "", defaultVendor: "claude", focus: nil, profile: nil,
            workingDirectory: "/tmp", prompt: "why", instructions: nil, backend: .direct, branch: nil,
            interactive: true, cardTitle: "Rook")
        config.vendorArguments = ["--model=fast"]
        XCTAssertEqual(config.command(), "ynh run local/rook --interactive --model=fast -- 'why'")
    }

    func testTheQuestionNamesTheSessionAndHowItEnded() {
        let session = YnrSession(
            id: "abc-1", seatCommand: "rook", startedAt: Date(timeIntervalSince1970: 0), outcome: "failed",
            exitCode: 143)
        let question = WheelhouseSessionDetail.question(about: session, state: .stopped)
        XCTAssertTrue(question.contains("ynr query session abc-1 --since 1969-12-31T23:59:00Z"))
        XCTAssertTrue(question.contains("stopped by a signal before it finished (exit code 143)"))
    }
}
