import SwiftUI
import TermQCore

// MARK: - Factories

extension ContentView {
    /// The factory shown in the main panel: the one picked on the Factories tab.
    var shownFactory: Factory? {
        guard factoryTabEnabled, sidebarState.selectedTab == .factories else { return nil }
        return factoryStore.selected
    }
}

/// Keeps a factory's details and the terminals from being open at once: opening
/// a factory sets the terminal aside, and closing it brings the terminal back.
struct FactorySelectionModifier: ViewModifier {
    @ObservedObject var store: FactoryStore
    @ObservedObject var board: BoardViewModel
    let selectedTab: SidebarTab

    func body(content: Content) -> some View {
        content
            .onChange(of: store.selectedId) { _, selected in
                if selected != nil {
                    guard let card = board.selectedCard else { return }
                    store.cardBeforeFactory = card.id
                    board.deselectCard()
                } else {
                    if board.selectedCard == nil, let id = store.cardBeforeFactory,
                        let card = board.allTerminals.first(where: { $0.id == id && $0.deletedAt == nil })
                    {
                        board.selectCard(card)
                    }
                    store.cardBeforeFactory = nil
                }
            }
            .onChange(of: board.selectedCard?.id) { _, card in
                if card != nil { store.selectedId = nil }
            }
            .onChange(of: selectedTab) { _, tab in
                if tab != .factories { store.selectedId = nil }
            }
    }
}
