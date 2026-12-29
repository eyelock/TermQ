import SwiftUI
import TermQCore
import XCTest

@testable import TermQ

/// Opening and leaving a factory's details, run through real view updates, as
/// the order of the hand-overs is what can go wrong.
@MainActor
final class FactorySelectionTests: XCTestCase {
    private final class Shown: ObservableObject {
        @Published var tab = SidebarTab.factories
        var harnessCard: UUID?
    }

    /// The content view's hand-overs: the Wheelhouse stage takes the terminal
    /// and puts it back, beside the factory's own.
    private struct Host: View {
        @ObservedObject var shown: Shown
        @ObservedObject var store: FactoryStore
        @ObservedObject var board: BoardViewModel
        @State private var beforeStage: UUID?

        var body: some View {
            Color.clear
                .onChange(of: shown.tab == .wheelhouses) { _, showing in
                    if showing {
                        beforeStage = board.selectedCard?.id ?? store.cardBeforeFactory
                        board.deselectCard()
                    } else if let card = board.allTerminals.first(where: { $0.id == beforeStage }) {
                        board.selectCard(card)
                    }
                }
                .modifier(
                    FactorySelectionModifier(
                        store: store, board: board, selectedTab: shown.tab,
                        closeHarness: {
                            defer { shown.harnessCard = nil }
                            return shown.harnessCard
                        }))
        }
    }

    private var folder: URL!
    private var window: NSWindow!
    private var board: BoardViewModel!
    private var card: TerminalCard!
    private let shown = Shown()
    private let store = FactoryStore(ynf: { nil })

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("FactorySelection-\(UUID().uuidString)")
        let config = folder.appendingPathComponent("repo/.agents/factory")
        try FileManager.default.createDirectory(at: config, withIntermediateDirectories: true)
        try "repos: [a/b]".write(to: config.appendingPathComponent("factory.yaml"), atomically: true, encoding: .utf8)
        await store.refresh(repositories: [.init(name: "r", path: folder.appendingPathComponent("repo").path)])

        board = BoardViewModel(persistence: BoardPersistence(saveURL: folder.appendingPathComponent("board.json")))
        card = board.board.addCard(to: try XCTUnwrap(board.board.columns.first), title: "t")
        board.selectCard(card)

        window = NSWindow(
            contentRect: NSRect(x: -5000, y: 0, width: 50, height: 50), styleMask: [.borderless], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Host(shown: shown, store: store, board: board))
        window.orderBack(nil)
        try await settle()
    }

    override func tearDown() async throws {
        window.close()
        try FileManager.default.removeItem(at: folder)
    }

    private func settle() async throws { try await Task.sleep(for: .milliseconds(150)) }

    private func openFactory() async throws -> FactoryStore.Selection {
        let factory = try XCTUnwrap(store.groups.first?.factories.first)
        let selection = FactoryStore.Selection(factory: factory.id)
        store.selection = selection
        try await settle()
        XCTAssertEqual(store.selection, selection)
        XCTAssertNil(board.selectedCard)
        return selection
    }

    func test_closing_bringsTheTerminalBack() async throws {
        _ = try await openFactory()
        store.selection = nil
        try await settle()
        XCTAssertEqual(board.selectedCard?.id, card.id)
    }

    func test_backToBoard_showsNeither_evenAfterTheTabIsShownAgain() async throws {
        _ = try await openFactory()
        store.closeToBoard()
        try await settle()
        XCTAssertNil(board.selectedCard)
        shown.tab = .repositories
        try await settle()
        shown.tab = .factories
        try await settle()
        XCTAssertNil(store.selection)
        XCTAssertNil(board.selectedCard)
    }

    func test_otherTabs_showTheTerminal_andReturningOpensTheFactoryAgain() async throws {
        let selection = try await openFactory()
        for tab in [SidebarTab.repositories, .wheelhouses, .harnesses, .wheelhouses] {
            shown.tab = tab
            try await settle()
            XCTAssertNil(store.selection, "\(tab)")
            shown.tab = .factories
            try await settle()
            XCTAssertEqual(store.selection, selection, "\(tab)")
            XCTAssertNil(board.selectedCard, "\(tab)")
        }
        store.selection = nil
        try await settle()
        XCTAssertEqual(board.selectedCard?.id, card.id)
    }

    func test_pickingATerminal_closesTheFactoryForGood() async throws {
        _ = try await openFactory()
        board.selectCard(card)
        try await settle()
        XCTAssertNil(store.selection)
        shown.tab = .repositories
        try await settle()
        shown.tab = .factories
        try await settle()
        XCTAssertNil(store.selection)
        XCTAssertEqual(board.selectedCard?.id, card.id)
    }

    func test_openingOverAHarness_keepsTheTerminalTheHarnessSetAside() async throws {
        board.deselectCard()
        shown.harnessCard = card.id
        try await settle()
        _ = try await openFactory()
        XCTAssertNil(shown.harnessCard)
        store.selection = nil
        try await settle()
        XCTAssertEqual(board.selectedCard?.id, card.id)
    }
}
