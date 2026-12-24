import SwiftUI
import TermQCore

// MARK: - Factories

extension ContentView {
    /// The factory shown in the main panel: the one picked on the Factories tab.
    var shownFactory: Factory? {
        guard factoryTabEnabled, sidebarState.selectedTab == .factories else { return nil }
        return factoryStore.selected
    }

    /// Runs a lane where it can be watched and stopped. The terminal has the
    /// variables from Settings, the model's key among them.
    func runFactoryLane(_ factory: Factory, lane: String, command: String) {
        viewModel.newTerminal(at: factory.path, title: "ynf · \(lane)", oneOff: command)
    }
}

/// Keeps a factory's details, a harness's and the terminals from being open at
/// once: opening a factory sets the terminal aside, and closing it brings the
/// terminal back. Leaving the tab closes it too, until the tab is shown again.
struct FactorySelectionModifier: ViewModifier {
    @ObservedObject var store: FactoryStore
    @ObservedObject var board: BoardViewModel
    let selectedTab: SidebarTab
    /// Closes an open harness, and returns the terminal it had set aside.
    let closeHarness: () -> UUID?

    private var editFailed: Binding<Bool> {
        Binding(get: { store.editFailure != nil }, set: { if !$0 { store.editFailure = nil } })
    }

    private var editTitle: String {
        store.editFailure?.isRetry == true ? Strings.Factories.retryFailed : Strings.Factories.editFailed
    }

    func body(content: Content) -> some View {
        content
            // Here, not on the details, which may be closed by the time ynf answers.
            .alert(editTitle, isPresented: editFailed, presenting: store.editFailure) { _ in
                Button(Strings.Common.ok) {}
            } message: { failure in
                Text(
                    verbatim: [failure.subject, FactoryText.editFailure(failure)].compactMap { $0 }
                        .joined(separator: "\n"))
            }
            .onChange(of: store.selection) { old, selected in
                if selected != nil {
                    let beforeHarness = closeHarness()
                    if let card = board.selectedCard {
                        store.cardBeforeFactory = card.id
                        board.deselectCard()
                    } else if old == nil {
                        store.cardBeforeFactory = beforeHarness
                    }
                } else {
                    if board.selectedCard == nil, let id = store.cardBeforeFactory,
                        let card = board.allTerminals.first(where: { $0.id == id && $0.deletedAt == nil })
                    {
                        board.selectCard(card)
                    }
                    store.cardBeforeFactory = nil
                }
            }
            .onChange(of: board.selectedCard?.id) {
                // The live value: opening a factory may just have closed it.
                if board.selectedCard != nil { store.selection = nil }
            }
            .onChange(of: selectedTab) { old, tab in
                if tab == .factories {
                    Task { await store.tabShown() }
                } else if old == .factories {
                    store.tabLeft()
                }
            }
    }
}
