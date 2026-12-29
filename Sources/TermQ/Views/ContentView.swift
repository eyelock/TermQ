import AppKit
import SwiftUI
import TermQCore
import TermQShared
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject var viewModel = BoardViewModel.shared
    @StateObject private var sidebarViewModel = WorktreeSidebarViewModel.shared
    @StateObject var ynhDetector = YNHDetector.shared
    @StateObject var harnessRepo = HarnessRepository.shared
    @StateObject var vendorService = VendorService.shared
    @StateObject var updateAvailabilityService = LiveUpdateAvailabilityService.shared
    @StateObject var migrationCoordinator = HarnessMigrationCoordinator()
    @EnvironmentObject var urlHandler: URLHandler
    @AppStorage(SidebarState.sidebarCollapsedKey) private var isSidebarCollapsed = false
    @State var isZoomed = false
    @State private var isSearching = false
    @State private var showCommandPalette = false
    @State private var showBin = false
    @State private var showColumnPicker = false

    /// Owns harness launch flow: pending request, resolved sheet target,
    /// before-harness card capture/restore. Extracted from ContentView so
    /// the view's body stays focused on layout.
    @State var launchCoordinator = HarnessLaunchCoordinator()

    /// Owns harness install/uninstall/update/export/fork flows via CommandRunnerSheet-backed sheets.
    @State var lifecycleCoordinator = HarnessLifecycleCoordinator()

    /// Run-with-Focus sheet context for a card-menu launch (reuse-in-place).
    /// The launch sheet for a card, a Wheelhouse seat or a harness.
    @State var runWithFocusCardContext: RunWithFocusContext?

    /// Live window width, tracked via a background `GeometryReader` on the
    /// `HSplitView` (below) rather than wrapping `body` in one directly — that would
    /// turn the computed `var body` into something SwiftLint's `function_body_length`
    /// treats as a function, tripping the 200-line limit on a view this size. Drives
    /// the sidebar's max drag width so it can reach at least half the window.
    @State private var windowWidth: CGFloat = 640

    @AppStorage("feature.factoryTab") var factoryTabEnabled = false
    @ObservedObject var factoryStore = FactoryStore.shared
    @AppStorage("feature.wheelhouseTab") var wheelhouseTabEnabled = false
    @ObservedObject var sidebarState = SidebarState.shared
    @ObservedObject var wheelhouseStage = WheelhouseStage.shared
    /// Observed so the stage's ⌘1–9 seats follow Wheelhouse loads and bells.
    @ObservedObject var wheelhouseStore = WheelhouseStore.shared
    @ObservedObject var tabManager = BoardViewModel.shared.tabManager

    var body: some View {
        HSplitView {
            if !isSidebarCollapsed && !stageZoomed {
                SidebarView(
                    worktreeViewModel: sidebarViewModel,
                    detector: ynhDetector,
                    harnessRepository: harnessRepo,
                    onLaunchHarness: { harness in
                        launchCoordinator.requestLaunch(
                            harnessId: harness.id, workingDirectory: nil, branch: nil)
                    },
                    onLaunchHarnessInWorktree: { harnessIdOrName, path, branch in
                        launchCoordinator.requestLaunch(
                            harnessId: harnessIdOrName, workingDirectory: path, branch: branch)
                    },
                    onAutoLaunchHarness: { harnessIdOrName, path, branch in
                        let harness = harnessRepo.harnesses.first {
                            $0.id == harnessIdOrName || $0.name == harnessIdOrName
                        }
                        let config = HarnessLaunchConfig(
                            harnessID: harness?.id ?? harnessIdOrName,
                            vendorID: "",
                            defaultVendor: harness?.defaultVendor ?? "",
                            focus: nil,
                            profile: nil,
                            workingDirectory: path,
                            prompt: nil,
                            instructions: nil,
                            backend: SettingsStore.shared.backend,
                            branch: branch,
                            interactive: false,
                            cardTitle: nil
                        )
                        launchCoordinator.launchHarness(config)
                    },
                    onRunWithFocus: { config in
                        launchCoordinator.launchHarness(config, reuseExisting: false)
                    },
                    onInstall: { lifecycleCoordinator.showInstallSheet = true },
                    onUninstall: { id in lifecycleCoordinator.uninstallHarness(id: id) },
                    onDeleteLocal: nil,
                    onUpdate: { id in lifecycleCoordinator.updateHarness(id: id) },
                    onExport: { id, dir in
                        lifecycleCoordinator.exportHarness(id: id, outputDir: dir)
                    },
                    onFork: { id in lifecycleCoordinator.forkHarness(id: id) },
                    onPublish: { id in lifecycleCoordinator.publishHarness(id: id) },
                    onNewHarness: {},
                    quarantinedEntries: migrationCoordinator.quarantinedEntries,
                    onRestoreQuarantine: { name in restoreQuarantine(name: name) },
                    onDropQuarantine: { name in dropQuarantine(name: name) },
                    onSeatAction: seatAction
                )
                .frame(minWidth: 180, idealWidth: 220, maxWidth: sidebarMaxWidth)
            }

            ZStack {
                if harnessRepo.selectedHarness != nil {
                    harnessDetailView()
                } else if let factory = shownFactory {
                    FactoryDetailView(
                        factory: factory, lane: factoryStore.selection?.lane,
                        onDismiss: { factoryStore.selection = nil },
                        onRun: { lane, command in runFactoryLane(factory, lane: lane, command: command) },
                        openTerminal: { directory, title in viewModel.newTerminal(at: directory, title: title) })
                } else if showsWheelhouseStage {
                    WheelhouseStageView(onSeatAction: seatAction)
                } else if let selectedCard = selectedNonSeatCard {
                    // Expanded terminal view
                    ExpandedTerminalView(
                        card: selectedCard,
                        onSelectTab: { card in
                            viewModel.selectCard(card)
                        },
                        onEditTab: { card in
                            viewModel.isEditingCard = card
                        },
                        onCloseTab: { card in
                            viewModel.closeTab(card)
                        },
                        onDeleteTab: { card in
                            viewModel.deleteTabCard(card)
                        },
                        onDuplicateTab: { card in
                            viewModel.duplicateTerminal(card)
                        },
                        onCloseSession: { card in
                            viewModel.closeSession(for: card)
                        },
                        onKillSession: { card in
                            viewModel.killSession(for: card)
                        },
                        onRestartSession: { card in
                            viewModel.restartSession(for: card)
                        },
                        onMoveTab: { cardId, toIndex in
                            viewModel.moveTab(cardId, toIndex: toIndex)
                        },
                        onNewTab: {
                            viewModel.quickNewTerminal()
                        },
                        onBell: { cardId in
                            viewModel.markNeedsAttention(cardId)
                        },
                        onLaunchHarnessAtPath: { path in
                            guard let harnessIdOrName = YNHPersistence.shared.harness(for: path) else { return }
                            let harness = harnessRepo.harnesses.first {
                                $0.id == harnessIdOrName || $0.name == harnessIdOrName
                            }
                            let config = HarnessLaunchConfig(
                                harnessID: harness?.id ?? harnessIdOrName,
                                vendorID: "",
                                defaultVendor: harness?.defaultVendor ?? "",
                                focus: nil,
                                profile: nil,
                                workingDirectory: path,
                                prompt: nil,
                                instructions: nil,
                                backend: SettingsStore.shared.backend,
                                branch: nil,
                                interactive: false,
                                cardTitle: nil
                            )
                            launchCoordinator.launchHarness(config)
                        },
                        tabCards: nonSeatTabCards,
                        columns: viewModel.board.columns,
                        needsAttention: viewModel.needsAttention,
                        processingCards: viewModel.processingCards,
                        activeSessionCards: viewModel.activeSessionCards,
                        isZoomed: $isZoomed,
                        isSearching: $isSearching
                    )
                } else {
                    // Kanban board view
                    KanbanBoardView(
                        viewModel: viewModel,
                        launchActions: .live(
                            coordinator: launchCoordinator,
                            runWithFocusContext: $runWithFocusCardContext))
                }

                // Command palette overlay
                if showCommandPalette {
                    Color.black.opacity(0.3)
                        .ignoresSafeArea()
                        .onTapGesture {
                            showCommandPalette = false
                        }

                    CommandPaletteView(
                        isPresented: $showCommandPalette,
                        terminals: viewModel.allTerminals,
                        columns: viewModel.board.columns,
                        currentTerminalId: viewModel.selectedCard?.id,
                        onSelectTerminal: { terminal in
                            viewModel.selectCard(terminal)
                        },
                        onAction: { action in
                            handlePaletteAction(action)
                        }
                    )
                }
            }
            .onChange(of: urlHandler.pendingTerminal?.id) { _, _ in
                handlePendingTerminal()
            }
            .onChange(of: showsWheelhouseStage) { wheelhouseStageVisibilityChanged(showing: $1) }
            .onChange(of: viewModel.selectedCard?.id) { _, newValue in
                if newValue != nil {
                    harnessRepo.selectedHarnessId = nil
                }
            }
            .onChange(of: harnessRepo.selectedHarnessId) { _, newValue in
                if let name = newValue {
                    launchCoordinator.captureCardBeforeHarness()
                    viewModel.deselectCard()
                    Task { await harnessRepo.fetchDetail(for: name) }
                }
            }
            .modifier(
                FactorySelectionModifier(
                    store: factoryStore, board: viewModel, selectedTab: sidebarState.selectedTab,
                    closeHarness: launchCoordinator.closeHarnessForFactory)
            )
            .onChange(of: harnessRepo.harnesses.count) { _, count in
                guard count > 0 else { return }
                Task { await updateAvailabilityService.refreshAll() }
            }
            .onChange(of: harnessRepo.lastSchemaVersion) { _, _ in
                runMigrationIfNeeded()
            }
            .onChange(of: ynhDetector.status) { _, _ in
                runMigrationIfNeeded()
            }
            .task {
                // Redundant trigger: cold-launch initial-state changes can
                // miss `onChange` semantics. Wait briefly for the detector
                // to settle, then evaluate. Safe to call repeatedly — the
                // coordinator's `hasApplied` check makes it idempotent.
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                runMigrationIfNeeded()
            }
            .sheet(item: $viewModel.isEditingCard) { card in
                CardEditorView(
                    card: card,
                    columns: viewModel.board.columns,
                    isNewCard: viewModel.isEditingNewCard,
                    onSave: { switchToTerminal in
                        viewModel.updateCard(card)
                        if switchToTerminal {
                            viewModel.selectCard(card)
                        }
                        viewModel.isEditingNewCard = false
                        viewModel.isEditingCard = nil
                    },
                    onCancel: {
                        // If cancelling a new card, delete it
                        if viewModel.isEditingNewCard {
                            viewModel.deleteCard(card)
                        }
                        viewModel.isEditingNewCard = false
                        viewModel.isEditingCard = nil
                    }
                )
            }
            .sheet(item: $viewModel.isEditingColumn) { column in
                ColumnEditorView(
                    column: column,
                    onSave: {
                        if viewModel.isEditingNewColumn {
                            // New column: add the draft to the board
                            viewModel.commitDraftColumn()
                        } else {
                            // Existing column: just update
                            viewModel.updateColumn(column)
                        }
                        viewModel.isEditingNewColumn = false
                        viewModel.isEditingColumn = nil
                    },
                    onCancel: {
                        if viewModel.isEditingNewColumn {
                            // New column: discard the draft (it was never added)
                            viewModel.discardDraftColumn()
                        }
                        viewModel.isEditingNewColumn = false
                        viewModel.isEditingColumn = nil
                    }
                )
            }
            .sheet(isPresented: $showBin) {
                BinView(viewModel: viewModel)
            }
            .sheet(
                item: $launchCoordinator.launchSheetTarget,
                onDismiss: { launchCoordinator.dismissLaunchSheet() },
                content: { target in
                    RunWithFocusSheet(
                        context: RunWithFocusContext(
                            harnessId: target.harness.id, workingDirectory: target.workingDirectory,
                            branch: target.branch, vendorOverride: target.vendorOverride),
                        onLaunch: { config in
                            launchCoordinator.launchHarness(config, reuseExisting: false)
                            launchCoordinator.launchSheetTarget = nil
                        },
                        onCancel: { launchCoordinator.launchSheetTarget = nil }
                    )
                }
            )
            .sheet(item: $runWithFocusCardContext) { ctx in
                RunWithFocusSheet(
                    context: ctx,
                    onLaunch: { config in
                        if let card = ctx.card {
                            launchCoordinator.applyLaunchToCard(card, config: config)
                        } else if let target = ctx.seat,
                            let card = launchCoordinator.launchSeat(target.seat, in: target.wheelhouse, config: config)
                        {
                            wheelhouseStage.show(card)
                        } else if ctx.seat == nil {
                            launchCoordinator.launchHarness(config, reuseExisting: false)
                        }
                        runWithFocusCardContext = nil
                    },
                    onCancel: { runWithFocusCardContext = nil }
                )
            }
            .onChange(of: harnessRepo.listState) { _, _ in
                launchCoordinator.tryResolvePendingLaunch()
            }
            .modifier(
                HarnessLifecycleSheets(
                    lifecycleCoordinator: lifecycleCoordinator,
                    harnessRepo: harnessRepo,
                    ynhDetector: ynhDetector,
                    forkSheet: { AnyView(forkSheet(for: $0)) },
                    updateSheet: { AnyView(updateSheet(for: $0)) },
                    publishSheetContent: { AnyView(publishSheetContent()) }
                )
            )
            .sheet(isPresented: $viewModel.showSessionRecovery) {
                SessionRecoveryView(viewModel: viewModel)
                    .frame(width: 500, height: 400)
            }
            .toolbar(wheelhouseTabEnabled && wheelhouseStage.focusMode ? .hidden : .automatic, for: .windowToolbar)
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    Button {
                        isSidebarCollapsed.toggle()
                    } label: {
                        Image(systemName: "sidebar.left")
                    }
                    .help(Strings.Sidebar.toggleHelp)
                }

                ToolbarItem(placement: .navigation) {
                    if viewModel.selectedCard != nil || harnessRepo.selectedHarness != nil || shownFactory != nil {
                        Button {
                            launchCoordinator.clearAllSelection()
                            factoryStore.closeToBoard()
                            viewModel.deselectCard()
                        } label: {
                            Image(systemName: "rectangle.grid.2x2")
                                .frame(width: 16)
                        }
                        .help(Strings.Toolbar.backHelp)
                    } else {
                        Button {
                            if let first = viewModel.tabCards.first {
                                viewModel.selectCard(first)
                            }
                        } label: {
                            Image(systemName: "terminal")
                                .frame(width: 16)
                        }
                        .help(Strings.Toolbar.openTerminalsHelp)
                        .disabled(viewModel.tabCards.isEmpty)
                    }
                }

                ToolbarItem(placement: .principal) {
                    if let harness = harnessRepo.selectedHarness {
                        HStack(spacing: 8) {
                            Image(systemName: "puzzlepiece.extension")
                            Text(harness.name)
                                .font(.headline)
                            if !harness.defaultVendor.isEmpty {
                                Text(harness.defaultVendor)
                                    .font(.caption)
                                    .fontWeight(.bold)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.purple.opacity(0.3))
                                    .foregroundColor(.purple)
                                    .clipShape(Capsule())
                            }
                        }
                    } else {
                        mcpStatusIndicator
                    }
                }

                // Focused view controls
                ToolbarItemGroup(placement: .primaryAction) {
                    if let selectedCard = cardInView {
                        // Move to column button with popover
                        if let currentColumn = viewModel.board.columns.first(where: { $0.id == selectedCard.columnId })
                        {
                            let columnColor = Color(hex: currentColumn.color) ?? .gray
                            let textColor = columnColor.isLight ? Color.black : Color.white
                            Button {
                                showColumnPicker.toggle()
                            } label: {
                                HStack(spacing: 4) {
                                    Text(currentColumn.name)
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 8, weight: .bold))
                                }
                                .font(.caption)
                                .fontWeight(.medium)
                                .foregroundColor(textColor)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(columnColor, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .padding(.leading, 8)
                            .help(Strings.Toolbar.moveTo)
                            .popover(isPresented: $showColumnPicker, arrowEdge: .bottom) {
                                VStack(alignment: .leading, spacing: 0) {
                                    ForEach(viewModel.board.columns.sorted { $0.orderIndex < $1.orderIndex }) {
                                        column in
                                        Button {
                                            viewModel.moveCard(selectedCard, to: column)
                                            showColumnPicker = false
                                        } label: {
                                            HStack {
                                                if column.id == selectedCard.columnId {
                                                    Image(systemName: "checkmark")
                                                        .frame(width: 16)
                                                } else {
                                                    Color.clear.frame(width: 16)
                                                }
                                                Text(column.name)
                                                Spacer()
                                            }
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .disabled(column.id == selectedCard.columnId)
                                    }
                                }
                                .padding(.vertical, 4)
                                .padding(.leading, 4)
                                .frame(minWidth: 150)
                            }
                        }

                        Button {
                            // Use tracked current directory if available, otherwise fall back to card's starting directory
                            let currentDir =
                                TerminalSessionManager.shared.getCurrentDirectory(for: selectedCard.id)
                                ?? selectedCard.workingDirectory
                            launchNativeTerminal(at: currentDir)
                        } label: {
                            Image(systemName: "apple.terminal")
                        }
                        .help(Strings.Toolbar.openTerminalAppHelp)

                        Button {
                            viewModel.quickNewTerminal()
                        } label: {
                            Image(systemName: LaunchMenuIcon.quickTerminal)
                        }
                        .help(Strings.Toolbar.newQuickHelp)

                        Button {
                            viewModel.isEditingCard = selectedCard
                        } label: {
                            Image(systemName: "pencil")
                        }
                        .help(Strings.Toolbar.editHelp)

                        Button {
                            viewModel.toggleFavourite(selectedCard)
                        } label: {
                            Image(systemName: selectedCard.isFavourite ? "star.fill" : "star")
                        }
                        .foregroundColor(selectedCard.isFavourite ? .yellow : nil)
                        .help(selectedCard.isFavourite ? Strings.Toolbar.unpinHelp : Strings.Toolbar.pinHelp)

                        Button {
                            viewModel.showDeleteConfirmation = true
                        } label: {
                            Image(systemName: "trash")
                        }
                        .foregroundColor(.red)
                        .help(Strings.Toolbar.deleteHelp)
                    } else {
                        // Board view controls
                        Button {
                            showBin = true
                        } label: {
                            ZStack(alignment: .topTrailing) {
                                Image(systemName: "trash")
                                if !viewModel.binCards.isEmpty {
                                    Text("\(viewModel.binCards.count)")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundColor(.white)
                                        .padding(3)
                                        .background(Color.red)
                                        .clipShape(Circle())
                                        .offset(x: 6, y: -6)
                                }
                            }
                        }
                        .help(Strings.Toolbar.binCount(viewModel.binCards.count))

                        Button {
                            launchNativeTerminal()
                        } label: {
                            Image(systemName: "apple.terminal")
                        }
                        .help(Strings.Menu.openInTerminalApp)

                        Menu {
                            if let firstColumn = viewModel.board.columns.first {
                                Button(Strings.Sidebar.createTerminal) {
                                    viewModel.addTerminal(to: firstColumn)
                                }
                            }
                            Button(Strings.Toolbar.newColumn) {
                                viewModel.addColumn()
                            }
                        } label: {
                            Image(systemName: "plus")
                        }
                        .help(Strings.Toolbar.addHelp)
                    }
                }
            }
            .modifier(DeleteCardConfirmationAlert(viewModel: viewModel))
            .navigationTitle(Strings.appName)
            .focusedSceneValue(\.terminalActions, terminalActions)
            .focusedSceneValue(\.windowMenu, windowMenu)
            .background { fontZoomShortcutAliases }
        }
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear { windowWidth = geo.size.width }
                    .onChange(of: geo.size.width) { _, newValue in windowWidth = newValue }
            }
        )
        .onAppear {
            let count = NSApplication.shared.windows.count
            TermQLogger.window.notice("ContentView appeared: \(count) window(s)")
        }
    }

}

// MARK: - Private Helpers

extension ContentView {
    /// The sidebar can be dragged to at least half the window.
    fileprivate var sidebarMaxWidth: CGFloat {
        max(320, windowWidth / 2)
    }

    /// MCP server status indicator
    var mcpStatusIndicator: some View {
        MCPStatusView(isWired: viewModel.selectedCard?.isWired ?? false)
    }

    /// Hidden buttons that register extra font-zoom key equivalents the menu
    /// items can't express. The "Increase Font Size" menu item shows the
    /// conventional ⌘+ (typed as Shift+=), so this also binds the bare ⌘=
    /// that terminal users reach for. Rendered hidden — they exist purely to
    /// carry the shortcut.
    @ViewBuilder
    private var fontZoomShortcutAliases: some View {
        Button("") { adjustFontSizeInView(by: 1) }
            .keyboardShortcut("=", modifiers: .command)
            .disabled(viewModel.selectedCard == nil)
            .hidden()
    }

    var terminalActions: TerminalActions {
        TerminalActions(
            quickNewTerminal: { quickNewTerminalOrSeatQuickTerminal() },
            newTerminalWithDialog: {
                if let firstColumn = viewModel.board.columns.first {
                    viewModel.addTerminal(to: firstColumn)
                }
            },
            newColumn: { viewModel.addColumn() },
            goBack: {
                isZoomed = false
                isSearching = false
                factoryStore.closeToBoard()
                viewModel.deselectCard()
            },
            toggleFavourite: {
                if let card = cardInView {
                    viewModel.toggleFavourite(card)
                }
            },
            nextTab: { if !pageCoversTerminals { viewModel.nextTab() } },
            previousTab: { if !pageCoversTerminals { viewModel.previousTab() } },
            openInTerminalApp: {
                if let selectedCard = cardInView {
                    let currentDir =
                        TerminalSessionManager.shared.getCurrentDirectory(for: selectedCard.id)
                        ?? selectedCard.workingDirectory
                    launchNativeTerminal(at: currentDir)
                }
            },
            closeTab: {
                if let card = cardInView {
                    viewModel.closeTab(card)
                }
            },
            deleteTerminal: { deleteTerminalOrCloseStagePane() },
            toggleZoom: { toggleZoomOrStageZoom() },
            toggleSearch: { toggleSearchInView() },
            exportSession: {
                if let selectedCard = cardInView {
                    exportTerminalSession(for: selectedCard)
                }
            },
            showCommandPalette: {
                showCommandPalette = true
            },
            showBin: {
                showBin = true
            },
            toggleSidebar: {
                isSidebarCollapsed.toggle()
            },
            increaseFontSize: { adjustFontSizeInView(by: 1) },
            decreaseFontSize: { adjustFontSizeInView(by: -1) },
            resetFontSize: { if !pageCoversTerminals { viewModel.resetSelectedFontSize() } }
        )
    }

    /// ⌘F.
    private func toggleSearchInView() {
        guard !pageCoversTerminals else { return }
        withAnimation(.easeInOut(duration: 0.15)) { isSearching.toggle() }
    }

    /// Handle command palette actions
    func handlePaletteAction(_ action: CommandPaletteView.PaletteAction) {
        switch action {
        case .newTerminal:
            // As ⌘T: on the Wheelhouse stage, a Quick Terminal for the focused seat.
            quickNewTerminalOrSeatQuickTerminal()
        case .newColumn:
            viewModel.addColumn()
        case .toggleZoom:
            toggleZoomOrStageZoom()
        case .toggleSearch:
            toggleSearchInView()
        case .exportSession:
            if let selectedCard = cardInView {
                exportTerminalSession(for: selectedCard)
            }
        case .backToBoard:
            isZoomed = false
            isSearching = false
            factoryStore.closeToBoard()
            viewModel.deselectCard()
        case .openInTerminalApp:
            if let selectedCard = cardInView {
                let currentDir =
                    TerminalSessionManager.shared.getCurrentDirectory(for: selectedCard.id)
                    ?? selectedCard.workingDirectory
                launchNativeTerminal(at: currentDir)
            }
        case .toggleFavourite:
            if let card = cardInView {
                viewModel.toggleFavourite(card)
            }
        }
    }

    /// Run the canonical-id migration coordinator at most once per
    /// session. Called from `onChange` of detector status and harness
    /// list state so it fires whenever the relevant inputs settle.
    private func runMigrationIfNeeded() {
        guard case .ready(let ynhPath, _, _) = ynhDetector.status else {
            TermQLogger.session.debug(
                "HarnessMigration: skipped — detector not ready"
            )
            return
        }
        let schema = harnessRepo.lastSchemaVersion
        // Delegate to the coordinator unconditionally. When migration is
        // already applied for the live schema, the coordinator's
        // `runIfNeeded` short-circuits to a quarantine-list refresh —
        // which is exactly the work we'd otherwise skip. Doing the
        // hasApplied check here too means the quarantine surface goes
        // stale on every focus / status transition until a real
        // migration is triggered.
        TermQLogger.session.debug(
            "HarnessMigration: dispatching runIfNeeded(schema: \(schema.map(String.init) ?? "nil"))"
        )
        Task {
            var env = ProcessInfo.processInfo.environment
            if let override = ynhDetector.ynhHomeOverride {
                env["YNH_HOME"] = override
            }
            await migrationCoordinator.runIfNeeded(
                schemaVersion: schema,
                ynhPath: ynhPath,
                environment: env
            )
            // Refresh the harness list after migration so the sidebar
            // picks up renamed/quarantined entries.
            await harnessRepo.refresh()
        }
    }

    private func restoreQuarantine(name: String) {
        guard case .ready(let ynhPath, _, _) = ynhDetector.status else { return }
        Task {
            var env = ProcessInfo.processInfo.environment
            if let override = ynhDetector.ynhHomeOverride { env["YNH_HOME"] = override }
            await migrationCoordinator.restoreQuarantine(
                name: name, ynhPath: ynhPath, environment: env
            )
            await harnessRepo.refresh()
        }
    }

    private func dropQuarantine(name: String) {
        guard case .ready(let ynhPath, _, _) = ynhDetector.status else { return }
        Task {
            var env = ProcessInfo.processInfo.environment
            if let override = ynhDetector.ynhHomeOverride { env["YNH_HOME"] = override }
            await migrationCoordinator.dropQuarantine(
                name: name, ynhPath: ynhPath, environment: env
            )
        }
    }

    /// Launch native Terminal.app at the specified directory
    func launchNativeTerminal(at directory: String? = nil) {
        let path = directory ?? NSHomeDirectory()
        let script = """
            tell application "Terminal"
                activate
                do script "cd '\(path.replacingOccurrences(of: "'", with: "'\\''"))'"
            end tell
            """

        if let appleScript = NSAppleScript(source: script) {
            var error: NSDictionary?
            appleScript.executeAndReturnError(&error)
            if let error = error {
                TermQLogger.session.error("AppleScript error: \(error)")
            }
        }
    }

}

// MARK: - Actions

extension ContentView {
    /// Export terminal session content to a file
    func exportTerminalSession(for card: TerminalCard) {
        guard let terminalView = TerminalSessionManager.shared.getTerminalView(for: card.id) else {
            return
        }

        let bufferData = terminalView.getBufferAsData()

        guard let content = String(data: bufferData, encoding: .utf8) else {
            return
        }

        // Show save panel
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "\(card.title).txt"
        panel.message = "Export terminal session content"

        if panel.runModal() == .OK, let url = panel.url {
            do {
                try content.write(to: url, atomically: true, encoding: .utf8)
            } catch {
                TermQLogger.session.error("exportSession failed: \(error)")
            }
        }
    }

    func handlePendingTerminal() {
        guard let pending = urlHandler.pendingTerminal else { return }

        // Find the target column
        let targetColumn: TermQCore.Column
        if let columnName = pending.column,
            let found = viewModel.board.columns.first(where: {
                $0.name.lowercased() == columnName.lowercased()
            })
        {
            targetColumn = found
        } else {
            // Default to first column
            targetColumn =
                viewModel.board.columns.first ?? TermQCore.Column(name: Constants.Columns.fallbackName, orderIndex: 0)
        }

        // Create the card with optional pre-generated ID (from CLI/MCP).
        // safePaste/backend stay `nil` (inherit on use); the three security
        // flags are snapshotted at create time from SettingsStore.
        let defaultAllowAutorun = SettingsStore.shared.enableTerminalAutorun
        let defaultAllowOscClipboard = SettingsStore.shared.allowOscClipboard
        let defaultConfirmExternalModifications =
            SettingsStore.shared.confirmExternalLLMModifications
        let card = viewModel.board.addCard(
            to: targetColumn,
            title: pending.name ?? "Terminal",
            id: pending.cardId,
            safePasteEnabled: nil,
            allowAutorun: defaultAllowAutorun,
            allowOscClipboard: defaultAllowOscClipboard,
            confirmExternalModifications: defaultConfirmExternalModifications
        )
        card.workingDirectory = pending.path
        if let desc = pending.description {
            card.description = desc
        }
        card.tags = pending.tags

        // Set LLM fields
        if let llmPrompt = pending.llmPrompt {
            card.llmPrompt = llmPrompt
        }
        if let llmNextAction = pending.llmNextAction {
            card.llmNextAction = llmNextAction
        }
        if let initCommand = pending.initCommand {
            card.initCommand = initCommand
        }

        viewModel.objectWillChange.send()
        viewModel.save()

        // Clear the pending terminal
        urlHandler.pendingTerminal = nil

        // Optionally open the terminal immediately
        viewModel.selectCard(card)
    }

}

// MARK: - View Modifiers

/// Extracted from `ContentView.body` to keep the struct body under the
/// `type_body_length` lint threshold.
private struct DeleteCardConfirmationAlert: ViewModifier {
    @ObservedObject var viewModel: BoardViewModel

    func body(content: Content) -> some View {
        content
            .alert(Strings.Delete.title, isPresented: $viewModel.showDeleteConfirmation) {
                Button(Strings.Delete.cancel, role: .cancel) {}
                Button(Strings.Delete.moveToBin, role: .destructive) {
                    if let selectedCard = viewModel.selectedCard {
                        viewModel.deleteTabCard(selectedCard)
                    }
                }
            } message: {
                if let selectedCard = viewModel.selectedCard {
                    Text(Strings.Delete.binMessage(selectedCard.title))
                } else {
                    Text(Strings.Delete.binMessage(""))
                }
            }
    }
}

// MARK: - Harness sub-views

extension ContentView {
    @ViewBuilder
    func harnessDetailView() -> some View {
        if let harness = harnessRepo.selectedHarness {
            let vm = HarnessDetailViewModel(
                harness: harness,
                detail: harnessRepo.selectedDetail,
                isLoadingDetail: harnessRepo.isLoadingDetail,
                detailError: harnessRepo.detailError,
                updateAvailability: updateAvailabilityService,
                capabilities: harnessRepo.lastCapabilities
            )
            let seatContext = launchCoordinator.seatDetailContext.flatMap {
                $0.seat.command == harness.name ? $0 : nil
            }
            VStack(spacing: 0) {
                if let seatContext {
                    WheelhouseSeatHarnessBanner(
                        wheelhouse: seatContext.wheelhouse, seat: seatContext.seat,
                        onHandoff: { launchCoordinator.send(HarnessLaunchCoordinator.handoffRequest, toCard: $0.id) },
                        onRestart: { launchCoordinator.restartFresh($0) })
                }
                HarnessDetailView(
                    viewModel: vm,
                    onDismiss: { launchCoordinator.dismissHarnessDetail() },
                    onLaunch: { path in
                        // Opened from a Wheelhouse seat: launch the seat itself, at
                        // the Wheelhouse root, onto the stage.
                        if let seatContext {
                            launchCoordinator.dismissHarnessDetail()
                            seatAction(seatContext.wheelhouse, seatContext.seat, .launchDialog)
                            return
                        }
                        launchCoordinator.requestLaunch(
                            harnessId: harness.id, workingDirectory: path, branch: nil)
                    },
                    onUpdate: { id in lifecycleCoordinator.updateHarness(id: id) },
                    onUninstall: { id in lifecycleCoordinator.uninstallHarness(id: id) },
                    onFork: { id in lifecycleCoordinator.forkHarness(id: id) },
                    onExport: { id, dir in
                        lifecycleCoordinator.exportHarness(id: id, outputDir: dir)
                    }
                )
            }
        }
    }

    @ViewBuilder
    func updateSheet(for id: String) -> some View {
        UpdateHarnessSheet(
            harnessID: id,
            detector: ynhDetector,
            repository: harnessRepo
        )
    }

    /// Content for the publish sheet. The view model is held by the
    /// lifecycle coordinator so ContentView re-renders don't recreate it.
    @ViewBuilder
    func publishSheetContent() -> some View {
        Group {
            if let publishVM = lifecycleCoordinator.publishViewModel {
                PublishHarnessSheet(
                    viewModel: publishVM,
                    onCompleted: { lifecycleCoordinator.handlePublishCompleted() }
                )
            }
        }
        .frame(width: 560, height: 620)
    }

    @ViewBuilder
    func forkSheet(for id: String) -> some View {
        if let harness = harnessRepo.harnesses.first(where: { $0.id == id }) {
            ForkHarnessSheet(
                harness: harness,
                detector: ynhDetector,
                repository: harnessRepo,
                onForkCompleted: { newID in
                    lifecycleCoordinator.handleForkCompleted(newID: newID)
                }
            )
        }
    }

}
