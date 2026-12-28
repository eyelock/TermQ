import TermQCore
import XCTest

@testable import TermQ

final class SeatSessionNameTests: XCTestCase {
    private let injector = SeatSessionNameInjector()

    func test_inject_appendsNameAfterSessionName() {
        XCTAssertEqual(
            injector.inject(name: "ynw-desk", into: "ynh run local/desk --session-name termq-abc"),
            "ynh run local/desk --session-name termq-abc --name=ynw-desk")
    }

    func test_inject_goesBeforeThePrompt() {
        XCTAssertEqual(
            injector.inject(name: "ynw-desk", into: "ynh run local/desk --resume -- 'use -n here'"),
            "ynh run local/desk --resume --name=ynw-desk -- 'use -n here'")
    }

    func test_inject_keepsANameAlreadyGiven() {
        for command in [
            "ynh run local/desk --name mine",
            "ynh run local/desk --name=mine",
            "ynh run local/desk -n mine",
        ] {
            XCTAssertEqual(injector.inject(name: "ynw-desk", into: command), command)
        }
    }

    func test_inject_leavesOtherCommandsAlone() {
        XCTAssertEqual(injector.inject(name: "ynw-desk", into: "./start.sh"), "./start.sh")
    }

    func test_name_replacesCharactersTheShellWouldRead() {
        XCTAssertEqual(SeatSessionNameInjector.name(wheelhouse: "my house;x", seat: "desk"), "my-house-x-desk")
    }

    @MainActor
    func test_seatCard_isNamedForItsWheelhouseAndSeat() {
        let result = TerminalSessionManager.shared.nameSeatSession(
            "ynh run local/desk", for: card(vendor: "claude"))

        XCTAssertEqual(result, "ynh run local/desk --name=ynw-desk")
    }

    @MainActor
    func test_otherVendorsAndPlainCardsAreUnchanged() {
        let cards = ["codex", "cursor", "opencode"].map { card(vendor: $0) }
        for card in cards + [TerminalCard(columnId: UUID())] {
            XCTAssertEqual(
                TerminalSessionManager.shared.nameSeatSession("ynh run local/desk", for: card),
                "ynh run local/desk")
        }
    }

    @MainActor
    func test_copilotSeatIsNamedOnlyWhenNotResuming() {
        let manager = TerminalSessionManager.shared
        let seat = card(vendor: "copilot")

        XCTAssertEqual(
            manager.nameSeatSession("ynh run local/desk", for: seat),
            "ynh run local/desk --name=ynw-desk")
        XCTAssertEqual(
            manager.nameSeatSession("ynh run local/desk --resume", for: seat),
            "ynh run local/desk --resume")
    }

    private func card(vendor: String) -> TerminalCard {
        var tags = [Tag(key: "vendor", value: vendor)]
        tags += WheelhouseCardMatcher.tags(wheelhouseRoot: "/work/ynw", seatCommand: "desk").map {
            Tag(key: $0.key, value: $0.value)
        }
        return TerminalCard(tags: tags, columnId: UUID())
    }
}
