import AppKit
import SwiftUI
import TermQCore
import TermQShared

// MARK: - Wheelhouse

extension ContentView {
    /// While the Wheelhouses tab (or focus mode) is up, the main panel is the
    /// seat stage only: no other terminals, no general tab strip.
    var showsWheelhouseStage: Bool {
        wheelhouseTabEnabled && (sidebarState.selectedTab == .wheelhouses || wheelhouseStage.focusMode)
    }

    var seatAction: (Wheelhouse, WheelhouseSeat, WheelhouseSeatAction) -> Void {
        { performSeatAction($0, $1, $2) }
    }

    func performSeatAction(_ wheelhouse: Wheelhouse, _ seat: WheelhouseSeat, _ action: WheelhouseSeatAction) {
        if action == .install {
            installSeat(seat, in: wheelhouse)
            return
        }
        if action == .activity || action == .memory {
            wheelhouseStage.showSeat(
                WheelhouseSeatPage(
                    root: wheelhouse.root, command: seat.command, tab: action == .memory ? .memory : .activity))
            return
        }
        if action == .launchDialog {
            // The sheet starts a seat; a running one is just shown.
            let running =
                launchCoordinator.seatCard(seat, in: wheelhouse)
                .map { TerminalSessionManager.shared.hasActiveSession(for: $0.id) } ?? false
            if running {
                performSeatAction(wheelhouse, seat, .open)
            } else {
                runWithFocusCardContext = RunWithFocusContext(
                    seat: seat, in: wheelhouse, harnessId: launchCoordinator.seatHarnessId(seat))
            }
            return
        }
        guard let card = launchCoordinator.perform(action, seat: seat, in: wheelhouse) else { return }
        switch action {
        case .closeTerminal: wheelhouseStage.remove(card)
        case .quickTerminal:
            wheelhouseStage.showQuickTerminal(card, seatCard: launchCoordinator.seatCard(seat, in: wheelhouse)?.id)
        // Sent to a running seat, the stage stays as it is. A seat that
        // isn't running only starts once its pane is up, so bring it up.
        case .send where TerminalSessionManager.shared.hasActiveSession(for: card): break
        default: wheelhouseStage.show(card)
        }
    }

    /// Installs a seat's harness from its directory in the Wheelhouse, through
    /// the same progress sheet as any harness install.
    func installSeat(_ seat: WheelhouseSeat, in wheelhouse: Wheelhouse) {
        lifecycleCoordinator.installHarness(
            HarnessInstallConfig(
                displayName: seat.name,
                installArgs: [WheelhouseSeatHealth.harnessDirectory(root: wheelhouse.root, seat: seat)]))
    }

    /// The seat of the stage's focused pane: its own, or a Quick Terminal's
    /// parent. What the stage's shortcuts act on.
    var focusedStageSeat: (wheelhouse: Wheelhouse, seat: WheelhouseSeat)? {
        WheelhouseStore.shared.owningSeat(ofCardId: wheelhouseStage.focused, in: viewModel.allTerminals)
    }

    /// ⌘T: on the stage, a Quick Terminal for the focused seat (nothing when
    /// no seat is focused, such as the inbox: a general terminal would be
    /// hidden by the stage); elsewhere a new terminal.
    func quickNewTerminalOrSeatQuickTerminal() {
        guard showsWheelhouseStage else {
            viewModel.quickNewTerminal()
            return
        }
        if wheelhouseStage.showsTerminals, let found = focusedStageSeat {
            seatAction(found.wheelhouse, found.seat, .quickTerminal)
        } else {
            NSSound.beep()
        }
    }

    /// An activity or memory page is up: the terminals behind it are out of
    /// sight, so shortcuts leave them as they are.
    var pageCoversTerminals: Bool { showsWheelhouseStage && !wheelhouseStage.showsTerminals }

    /// The selected terminal, unless a page has it out of sight.
    var cardInView: TerminalCard? { pageCoversTerminals ? nil : viewModel.selectedCard }

    /// ⌘+ and ⌘−.
    func adjustFontSizeInView(by delta: CGFloat) {
        if !pageCoversTerminals { viewModel.adjustSelectedFontSize(by: delta) }
    }

    /// ⌘⌫: on the stage, close the focused pane the way its ✕ does (a seat
    /// still running only leaves the stage, so no confirmation is needed);
    /// elsewhere the board's Delete Terminal, which asks first.
    func deleteTerminalOrCloseStagePane() {
        if pageCoversTerminals {
            NSSound.beep()
            return
        }
        guard showsWheelhouseStage, let id = wheelhouseStage.focused,
            let card = viewModel.allTerminals.first(where: { $0.id == id && $0.deletedAt == nil })
        else {
            if viewModel.selectedCard != nil { viewModel.showDeleteConfirmation = true }
            return
        }
        if let found = WheelhouseStore.shared.seat(for: card) {
            seatAction(found.wheelhouse, found.seat, .closeTerminal)
        } else {
            wheelhouseStage.smartClose(card)
        }
    }

    /// A stage pane fills the window: the sidebar steps aside too.
    var stageZoomed: Bool {
        showsWheelhouseStage && wheelhouseStage.zoomed.map(wheelhouseStage.isOnStage) == true
    }

    /// ⌥⌘Z: on the stage, zoom the focused pane or come back; elsewhere the
    /// board's zoom.
    func toggleZoomOrStageZoom() {
        withAnimation(.easeInOut(duration: 0.2)) {
            if showsWheelhouseStage {
                guard wheelhouseStage.showsTerminals else { return }
                wheelhouseStage.toggleZoom()
            } else {
                isZoomed.toggle()
            }
        }
    }

    /// Outside the Wheelhouse view, seat terminals stay out of the general
    /// tab strip and the main panel: they live on the stage.
    var nonSeatTabCards: [TerminalCard] {
        WheelhouseCardMatcher.generalCards(viewModel.tabCards, wheelhouseEnabled: wheelhouseTabEnabled)
    }

    var selectedNonSeatCard: TerminalCard? {
        guard let card = viewModel.selectedCard else { return nil }
        guard wheelhouseTabEnabled, WheelhouseCardMatcher.isWheelhouseCard(card) else { return card }
        return nil
    }

    /// The stage selects seat cards, which the general view hides. Entering
    /// the stage remembers the terminal you were in; leaving puts you back in
    /// it, unless you picked another general terminal while on the stage.
    func wheelhouseStageVisibilityChanged(showing: Bool) {
        if showing {
            wheelhouseStage.cardBeforeStage = selectedNonSeatCard?.id ?? factoryStore.cardBeforeFactory
            return
        }
        // Zoom belongs to the stage: coming back shows the whole stage.
        wheelhouseStage.exitZoom()
        defer { wheelhouseStage.cardBeforeStage = nil }
        guard selectedNonSeatCard == nil else { return }
        if let id = wheelhouseStage.cardBeforeStage,
            let card = viewModel.allTerminals.first(where: { $0.id == id && $0.deletedAt == nil })
        {
            viewModel.selectCard(card)
        } else if viewModel.selectedCard != nil {
            viewModel.deselectCard()
        }
    }
}
