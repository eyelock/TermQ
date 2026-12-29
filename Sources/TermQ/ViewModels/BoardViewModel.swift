import Combine
import Foundation
import SwiftUI
import TermQCore

// MARK: - Board View Model

@MainActor
class BoardViewModel: ObservableObject {
    /// Shared instance for app-wide access (e.g., from Settings window)
    static let shared = BoardViewModel()

    @Published var board: Board
    @Published var selectedCard: TerminalCard? {
        didSet { recordActivation(of: selectedCard?.id, previous: oldValue?.id) }
    }
    /// Card ids in most-recently-activated order (most recent first), capped.
    /// Drives the Window menu's MRU jump list; transient, not persisted.
    @Published private(set) var recentlyActiveCardIds: [UUID] = []
    @Published var isEditingCard: TerminalCard?
    @Published var isEditingNewCard: Bool = false
    @Published var isEditingColumn: Column?
    @Published var isEditingNewColumn: Bool = false
    @Published var draftColumn: Column?
    @Published var showDeleteConfirmation: Bool = false

    /// Terminals currently processing (have recent output activity)
    @Published private(set) var processingCards: Set<UUID> = []

    /// Terminals with active background sessions
    @Published private(set) var activeSessionCards: Set<UUID> = []

    /// Recovered tmux sessions that can be reattached
    @Published var recoverableSessions: [TmuxSessionInfo] = []

    /// Whether to show the session recovery sheet
    @Published var showSessionRecovery: Bool = false

    /// Timer for updating processing status
    private var processingTimer: Timer?

    // MARK: - Extracted Managers

    private let persistence: BoardPersistence
    let tabManager: TabManager

    /// Combine subscriptions (workspace-switch observation).
    private var cancellables = Set<AnyCancellable>()

    /// Source of the active workspace id for board display + new-card stamping.
    /// Defaults to the shared store; tests inject a fixed value so the filter and
    /// stamp paths can be exercised without mutating the singleton.
    var activeWorkspaceProvider: () -> UUID? = { WorkspaceStore.shared.activeWorkspaceId }

    // MARK: - Published Proxies (for backwards compatibility)

    /// Session tabs - proxied from TabManager
    var sessionTabs: [UUID] { tabManager.sessionTabs }

    /// Tabs that need attention - proxied from TabManager
    var needsAttention: Set<UUID> { tabManager.needsAttention }

    convenience init() {
        self.init(persistence: BoardPersistence())
    }

    init(persistence: BoardPersistence) {
        self.persistence = persistence
        self.tabManager = TabManager()
        self.board = persistence.loadBoard()

        // Materialise the active board file if it doesn't exist yet (see the
        // Workspace Board Switching extension below).
        materialiseBoardFileIfNeeded()

        // Configure TabManager callbacks after all properties initialized
        tabManager.configure(
            board: { [weak self] in self?.board ?? Board() },
            onSave: { [weak self] in self?.save() }
        )

        // Initialize tabs from favourites
        tabManager.initializeFromFavourites()

        // Purge expired cards from bin on startup
        purgeExpiredCards()

        // Start timer to periodically update processing status
        startProcessingTimer()

        // Set up centralized bell handler for reliable notification across all sessions
        TerminalSessionManager.shared.onBellForCard = { [weak self] cardId in
            self?.markNeedsAttention(cardId)
        }

        // Start monitoring file for external changes
        persistence.startFileMonitoring { [weak self] in
            self?.handleFileChange()
        }

        // Swap the displayed board when the active workspace changes (see the
        // Workspace Board Switching extension below).
        observeWorkspaceSwitch()

        // Check for recoverable tmux sessions (async)
        Task {
            await checkForRecoverableSessions()
        }
    }

    // MARK: - Private Helpers

    private func startProcessingTimer() {
        processingTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshProcessingStatus()
            }
        }
    }

    func save() {
        do {
            try persistence.save(board)
            // Trigger automatic backup if configured
            BackupManager.backupIfNeeded()
        } catch {
            print("BoardViewModel: Failed to save board: \(error)")
        }
    }

    /// Reload board from disk (used after restore)
    func reloadFromDisk() {
        guard let loaded = persistence.reloadForExternalChanges() else {
            #if DEBUG
                print("[BoardViewModel] Failed to reload board from disk")
            #endif
            return
        }

        self.board = loaded

        // Re-initialize tabs from restored favourites
        tabManager.reinitializeFromBoard(board)

        objectWillChange.send()

        #if DEBUG
            print("[BoardViewModel] Reloaded board from disk with \(board.cards.count) cards")
        #endif
    }

    // MARK: - Card Operations

    /// Open the new-terminal editor with `workingDirectory` pre-filled.
    /// Uses the same column-selection logic as `newTerminal(at:)`.
    func addTerminal(workingDirectory: String, branch: String? = nil, repoName: String? = nil) {
        let column: Column
        if let current = selectedCard,
            let currentColumn = board.columns.first(where: { $0.id == current.columnId })
        {
            column = currentColumn
        } else if let firstColumn = board.columns.first {
            column = firstColumn
        } else {
            return
        }

        let defaults = newTerminalDefaults()

        let card = board.addCard(
            to: column,
            title: branch ?? "New Terminal",
            workingDirectory: workingDirectory,
            safePasteEnabled: nil,
            allowAutorun: defaults.allowAutorun,
            allowOscClipboard: defaults.allowOscClipboard,
            confirmExternalModifications: defaults.confirmExternalModifications,
            backend: nil
        )
        let userBackend = SettingsStore.shared.backend
        card.tags = autoTags(source: "card", backend: userBackend, branch: branch, repoName: repoName)
        card.workspaceId = newCardWorkspaceId

        objectWillChange.send()
        save()

        isEditingNewCard = true
        isEditingCard = card
    }

    func addTerminal(to column: Column) {
        let defaults = newTerminalDefaults()

        let card = board.addCard(
            to: column,
            workingDirectory: defaults.workingDirectory,
            safePasteEnabled: nil,
            allowAutorun: defaults.allowAutorun,
            allowOscClipboard: defaults.allowOscClipboard,
            confirmExternalModifications: defaults.confirmExternalModifications,
            backend: nil
        )
        card.workspaceId = newCardWorkspaceId
        objectWillChange.send()
        save()

        isEditingNewCard = true
        isEditingCard = card
    }

    func duplicateTerminal(_ source: TerminalCard) {
        // Find the target column
        guard let column = board.columns.first(where: { $0.id == source.columnId }) else {
            return
        }

        // Create a new card with copied properties
        let maxIndex = board.cards(for: column).map(\.orderIndex).max() ?? -1
        let newCard = TerminalCard(
            title: "",  // Will be set by user in editor
            description: source.description,
            tags: source.tags,
            columnId: source.columnId,
            orderIndex: maxIndex + 1,
            shellPath: source.shellPath,
            workingDirectory: source.workingDirectory,
            isFavourite: false,  // Start unfavourited
            initCommand: source.initCommand,
            llmPrompt: source.llmPrompt,
            llmNextAction: "",  // Don't copy one-time action
            badge: source.badge,
            fontName: source.fontName,
            fontSize: source.fontSize,
            safePasteEnabled: source.safePasteEnabled,
            themeId: source.themeId,
            allowAutorun: source.allowAutorun,
            allowOscClipboard: source.allowOscClipboard,
            confirmExternalModifications: source.confirmExternalModifications,
            autoResumeSession: source.autoResumeSession,
            backend: source.backend,
            environmentVariables: source.environmentVariables,
            workspaceId: source.workspaceId
        )

        // A duplicate must never resume the original's session on first open.
        // Only set when there is a command to launch, or the override would sit
        // pending until one is added and wrongly force that later reopen cold.
        if !source.initCommand.isEmpty {
            newCard.resumeOverrideForNextLaunch = false
        }

        board.cards.append(newCard)
        objectWillChange.send()
        save()

        // Open the editor for the new card
        isEditingNewCard = true
        isEditingCard = newCard
    }

    func deleteCard(_ card: TerminalCard) {
        tabManager.removeTab(card.id)

        if selectedCard?.id == card.id {
            selectedCard = nil
        }
        // Preserve tmux sessions on soft delete - they become recoverable orphaned sessions
        TerminalSessionManager.shared.removeSession(for: card.id, killTmuxSession: false)

        card.deletedAt = Date()

        objectWillChange.send()
        save()
    }

    func deleteTabCard(_ card: TerminalCard) {
        let nextCardId = tabManager.adjacentTabId(to: card.id)

        tabManager.removeTab(card.id)
        // Preserve tmux sessions on soft delete - they become recoverable orphaned sessions
        TerminalSessionManager.shared.removeSession(for: card.id, killTmuxSession: false)

        if card.isTransient {
            tabManager.removeTransientCard(card.id)
        } else {
            card.deletedAt = Date()
            save()
        }

        objectWillChange.send()

        if let nextId = nextCardId, let next = tabManager.card(for: nextId) {
            selectedCard = next
        } else if let first = tabManager.tabCards.first {
            selectedCard = first
        } else {
            selectedCard = nil
        }
    }

    func closeTab(_ card: TerminalCard) {
        let nextCardId = tabManager.adjacentTabId(to: card.id)

        tabManager.removeTab(card.id)

        if card.isTransient {
            tabManager.removeTransientCard(card.id)
            TerminalSessionManager.shared.removeSession(for: card.id)
        }

        objectWillChange.send()

        if let nextId = nextCardId, let next = tabManager.card(for: nextId) {
            selectedCard = next
        } else if let first = tabManager.tabCards.first {
            selectedCard = first
        } else {
            selectedCard = nil
        }
    }

    func closeUnfavouritedTabs() {
        let removedIds = tabManager.closeUnfavouritedTabs()
        for id in removedIds {
            TerminalSessionManager.shared.removeSession(for: id)
        }

        if let current = selectedCard, !tabManager.hasTab(current.id) {
            if let first = tabManager.tabCards.first {
                selectedCard = first
            } else {
                selectedCard = nil
            }
        }
        objectWillChange.send()
    }

    /// Forcefully kill a terminal session (for stuck/unresponsive terminals)
    /// After killing, the terminal can be re-opened fresh
    func killTerminal(for card: TerminalCard) {
        TerminalSessionManager.shared.killSession(for: card.id)
        objectWillChange.send()
    }

    func moveCard(_ card: TerminalCard, to column: Column) {
        let targetCards = board.cards(for: column)
        board.moveCard(card, to: column, at: targetCards.count)
        objectWillChange.send()
        save()
    }

    func moveCard(_ card: TerminalCard, to column: Column, at index: Int) {
        board.moveCard(card, to: column, at: index)
        objectWillChange.send()
        save()
    }

    func selectCard(_ card: TerminalCard) {
        selectedCard = card
        tabManager.addTab(card.id)
        tabManager.clearAttention(card.id)
    }

    func markNeedsAttention(_ cardId: UUID) {
        tabManager.markNeedsAttention(cardId, currentSelection: selectedCard?.id)
    }

    func deselectCard() {
        selectedCard = nil
    }

    func updateCard(_ card: TerminalCard) {
        if card.isTransient {
            promoteTransientCard(card)
        }

        // Sync metadata to tmux session if using tmux backend
        TerminalSessionManager.shared.syncMetadataToTmuxSession(card: card)

        objectWillChange.send()
        save()
    }

    // MARK: - Column Operations

    func addColumn() {
        let maxIndex = board.columns.map(\.orderIndex).max() ?? -1
        let column = Column(name: "New Column", orderIndex: maxIndex + 1)
        draftColumn = column
        isEditingNewColumn = true
        isEditingColumn = column
    }

    func commitDraftColumn() {
        guard let column = draftColumn else { return }
        board.columns.append(column)
        draftColumn = nil
        objectWillChange.send()
        save()
    }

    func discardDraftColumn() {
        draftColumn = nil
    }

    func canDeleteColumn(_ column: Column) -> Bool {
        return board.cards(for: column).isEmpty
    }

    func deleteColumn(_ column: Column) {
        guard canDeleteColumn(column) else { return }
        board.removeColumn(column)
        objectWillChange.send()
        save()
    }

    func updateColumn(_ column: Column) {
        objectWillChange.send()
        save()
    }

    func moveColumn(_ column: Column, toIndex: Int) {
        board.moveColumn(column, to: toIndex)
        objectWillChange.send()
        save()
    }

    // MARK: - Favourites

    var favouriteCards: [TerminalCard] {
        board.activeCards.filter { $0.isFavourite }
    }

    func toggleFavourite(_ card: TerminalCard) {
        card.isFavourite.toggle()

        if card.isFavourite && card.isTransient {
            promoteTransientCard(card)
        }

        if card.isFavourite {
            tabManager.addTab(card.id)
        }

        tabManager.updateFavouriteOrder()
        objectWillChange.send()
        save()
    }

    // MARK: - Tab Proxies (for backwards compatibility)

    var tabCards: [TerminalCard] {
        tabManager.tabCards
    }

    var allTerminals: [TerminalCard] {
        var terminals = board.activeCards
        for (_, card) in tabManager.transientCards where !terminals.contains(where: { $0.id == card.id }) {
            terminals.append(card)
        }
        return terminals.sorted { lhs, rhs in
            if lhs.isFavourite != rhs.isFavourite {
                return lhs.isFavourite
            }
            return lhs.title.localizedCompare(rhs.title) == .orderedAscending
        }
    }

    func card(for id: UUID) -> TerminalCard? {
        tabManager.card(for: id)
    }

    func moveTab(fromIndex: Int, toIndex: Int) {
        tabManager.moveTab(fromIndex: fromIndex, toIndex: toIndex)
        objectWillChange.send()
    }

    func moveTab(_ cardId: UUID, toIndex: Int) {
        tabManager.moveTab(cardId, toIndex: toIndex)
        objectWillChange.send()
    }

    // MARK: - Quick Actions

    func quickNewTerminal() {
        let column: Column
        let workingDirectory: String

        if let current = selectedCard,
            let currentColumn = board.columns.first(where: { $0.id == current.columnId })
        {
            column = currentColumn
            workingDirectory =
                TerminalSessionManager.shared.getCurrentDirectory(for: current.id)
                ?? current.workingDirectory
        } else if let firstColumn = board.columns.first {
            column = firstColumn
            workingDirectory = NSHomeDirectory()
        } else {
            return
        }

        let existingTitles = Set(board.cards.map { $0.title } + tabManager.transientCards.values.map { $0.title })
        let defaults = newTerminalDefaults()

        let card = TerminalCard(
            title: nextTransientTitle(base: nil, existing: existingTitles),
            tags: autoTags(source: "quick", backend: SettingsStore.shared.backend),
            columnId: column.id,
            workingDirectory: workingDirectory,
            safePasteEnabled: nil,
            allowAutorun: defaults.allowAutorun,
            allowOscClipboard: defaults.allowOscClipboard,
            confirmExternalModifications: defaults.confirmExternalModifications,
            backend: nil,
            workspaceId: newCardWorkspaceId
        )
        card.isTransient = true
        tabManager.addTransientCard(card)

        if let current = selectedCard {
            tabManager.insertTab(card.id, after: current.id)
        } else {
            tabManager.addTab(card.id)
        }

        objectWillChange.send()
        selectedCard = card
    }

    private func promoteTransientCard(_ card: TerminalCard) {
        guard card.isTransient else { return }
        if let promoted = tabManager.promoteTransientCard(card.id) {
            board.cards.append(promoted)
            objectWillChange.send()
            save()
        }
    }

    func nextTab() {
        if let nextId = tabManager.nextTabId(from: selectedCard?.id),
            let next = tabManager.card(for: nextId)
        {
            selectedCard = next
        }
    }

    func previousTab() {
        if let prevId = tabManager.previousTabId(from: selectedCard?.id),
            let prev = tabManager.card(for: prevId)
        {
            selectedCard = prev
        }
    }

    // MARK: - Session Management

    /// Close an active terminal session (detaches tmux sessions)
    func closeSession(for card: TerminalCard) {
        TerminalSessionManager.shared.closeSession(for: card.id)
        objectWillChange.send()
    }

    /// Kill a terminal session (fully terminates tmux sessions)
    func killSession(for card: TerminalCard) {
        TerminalSessionManager.shared.killSession(for: card.id)
        objectWillChange.send()
    }

    /// Restart a terminal session (close and reopen)
    func restartSession(for card: TerminalCard) {
        TerminalSessionManager.shared.restartSession(for: card.id)
        objectWillChange.send()
    }

    // MARK: - Bin (Soft Delete)

    var binCards: [TerminalCard] {
        board.deletedCards
    }

    func permanentlyDeleteCard(_ card: TerminalCard) {
        board.removeCard(card)
        objectWillChange.send()
        save()
    }

    func restoreCard(_ card: TerminalCard) {
        card.deletedAt = nil

        if !board.columns.contains(where: { $0.id == card.columnId }) {
            if let firstColumn = board.columns.first {
                card.columnId = firstColumn.id
            }
        }

        objectWillChange.send()
        save()
    }

    func emptyBin() {
        let deletedCards = board.deletedCards
        for card in deletedCards {
            board.removeCard(card)
        }
        objectWillChange.send()
        save()
    }

    private func purgeExpiredCards() {
        let retentionDays = SettingsStore.shared.binRetentionDays
        let cutoffDate = Calendar.current.date(byAdding: .day, value: -retentionDays, to: Date()) ?? Date()

        var purged = false
        for card in board.deletedCards {
            if let deletedAt = card.deletedAt, deletedAt < cutoffDate {
                board.removeCard(card)
                purged = true
            }
        }

        if purged {
            save()
        }
    }

    // MARK: - Environment Variables

    /// Deletes all secret environment variables from all terminals (called after encryption key reset)
    func deleteAllTerminalSecrets() {
        var changed = false
        for card in board.cards {
            let hadSecrets = card.environmentVariables.contains { $0.isSecret }
            card.environmentVariables.removeAll { $0.isSecret }
            if hadSecrets {
                changed = true
            }
        }

        if changed {
            objectWillChange.send()
            save()
        }
    }
}

// MARK: - BoardViewModelProtocol Conformance

extension BoardViewModel: BoardViewModelProtocol {}

// MARK: - New Terminal Defaults

private struct NewTerminalDefaults {
    let workingDirectory: String
    let allowAutorun: Bool
    let allowOscClipboard: Bool
    let confirmExternalModifications: Bool
}

extension BoardViewModel {
    fileprivate func newTerminalDefaults() -> NewTerminalDefaults {
        let store = SettingsStore.shared
        return NewTerminalDefaults(
            workingDirectory: store.defaultWorkingDirectory,
            allowAutorun: store.enableTerminalAutorun,
            allowOscClipboard: store.allowOscClipboard,
            confirmExternalModifications: store.confirmExternalLLMModifications
        )
    }
}

// MARK: - Font Size

extension BoardViewModel {
    /// Adjust the selected terminal's font size by `delta` points, clamped
    /// to `SettingsStore.fontSizeRange`, persisting it as a per-card override
    /// and applying it to the live terminal. No-op when nothing is selected
    /// or the clamp would leave the size unchanged (already at a bound).
    func adjustSelectedFontSize(by delta: CGFloat) {
        guard let card = selectedCard else { return }
        let current = SettingsStore.shared.effectiveFontSize(card: card.fontSize)
        let newSize = SettingsStore.clampFontSize(current + delta)
        // Compare against the resolved size, not the raw optional override:
        // this also no-ops when an inheriting card is already at a clamp
        // bound, avoiding redundant override writes + saves.
        guard newSize != current else { return }
        card.fontSize = newSize
        objectWillChange.send()
        save()
        TerminalSessionManager.shared.applyFont(to: card)
    }

    /// Clear the selected terminal's font-size override, returning it to the
    /// global default, and apply it to the live terminal. No-op when nothing
    /// is selected or no override is set.
    func resetSelectedFontSize() {
        guard let card = selectedCard, card.fontSize != nil else { return }
        card.fontSize = nil
        objectWillChange.send()
        save()
        TerminalSessionManager.shared.applyFont(to: card)
    }
}

// MARK: - Private helpers

private func nextTransientTitle(base: String?, existing: Set<String>) -> String {
    if let base {
        var candidate = base
        var counter = 2
        while existing.contains(candidate) {
            candidate = "\(base) \(counter)"
            counter += 1
        }
        return candidate
    }
    var counter = 1
    var candidate = "Terminal \(counter)"
    while existing.contains(candidate) {
        counter += 1
        candidate = "Terminal \(counter)"
    }
    return candidate
}

private func autoTags(
    source: String, backend: TerminalBackend, branch: String? = nil, repoName: String? = nil
) -> [Tag] {
    let shell =
        ProcessInfo.processInfo.environment["SHELL"]
        .map { URL(fileURLWithPath: $0).lastPathComponent } ?? "sh"
    var tags: [Tag] = [
        Tag(key: "source", value: source),
        Tag(key: "backend", value: backend.tagValue),
        Tag(key: "shell", value: shell),
    ]
    if let branch { tags.append(Tag(key: "branch", value: branch)) }
    if let repoName { tags.append(Tag(key: "repository", value: repoName)) }
    return tags
}

extension BoardViewModel {
    /// Promote a just-activated card to the front of the MRU list backing the
    /// Window menu jump list. No-op when selection clears or is unchanged.
    fileprivate func recordActivation(of cardId: UUID?, previous: UUID?) {
        guard let cardId, cardId != previous else { return }
        recentlyActiveCardIds.removeAll { $0 == cardId }
        recentlyActiveCardIds.insert(cardId, at: 0)
        let cap = 20
        if recentlyActiveCardIds.count > cap {
            recentlyActiveCardIds.removeLast(recentlyActiveCardIds.count - cap)
        }
    }
}

// MARK: - Processing Status

extension BoardViewModel {
    /// Poll the session manager for which cards are processing / have active
    /// sessions and publish the deltas. Driven by `startProcessingTimer`.
    fileprivate func refreshProcessingStatus() {
        let newProcessing = TerminalSessionManager.shared.processingCardIds()
        if newProcessing != processingCards {
            processingCards = newProcessing
        }

        let newActiveSessions = TerminalSessionManager.shared.activeSessionCardIds()
        if newActiveSessions != activeSessionCards {
            activeSessionCards = newActiveSessions
        }
    }
}

// MARK: - Board File Monitoring & Workspace Filtering

extension BoardViewModel {
    /// Merge externally-written board changes (from the file monitor) into the
    /// in-memory board. Shared by the launch monitor and post-switch monitor.
    fileprivate func handleFileChange() {
        guard let loaded = persistence.reloadForExternalChanges() else { return }
        BoardPersistence.mergeExternalChanges(from: loaded, into: board)
        objectWillChange.send()
    }

    /// Materialise `board.json` if it doesn't exist yet, so file monitoring and any
    /// workspace-pinned agents have a real file to read.
    fileprivate func materialiseBoardFileIfNeeded() {
        if !FileManager.default.fileExists(atPath: persistence.saveURL.path) {
            try? persistence.save(board)
        }
    }

    /// Re-render the board when the active workspace changes. There is a single
    /// `board.json`; switching a workspace is a pure DISPLAY filter change (see
    /// `displayedCards(for:wheelhouseEnabled:)`), never a file swap or session teardown — every
    /// terminal in `TerminalSessionManager` keeps running across switches.
    fileprivate func observeWorkspaceSwitch() {
        WorkspaceStore.shared.$activeWorkspaceId
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] _ in
                Task { @MainActor in self?.objectWillChange.send() }
            }
            .store(in: &cancellables)
    }

    /// Cards to render for `column` under the active workspace filter.
    ///
    /// "All" (active == nil) shows every card; a workspace shows only cards tagged
    /// with it. Unassigned cards (`workspaceId == nil`) appear **only** in "All" —
    /// the same rule the repository list uses for zero-membership repos. Mutations
    /// still operate on the full `board.cards`; this is display only.
    ///
    /// While the Wheelhouses feature is on, seat cards and their Quick
    /// Terminals are left out too: they live on the Wheelhouse stage.
    func displayedCards(for column: Column, wheelhouseEnabled: Bool) -> [TerminalCard] {
        let inWorkspace = BoardViewModel.cardsInWorkspace(
            board.cards(for: column), active: activeWorkspaceProvider())
        return WheelhouseCardMatcher.generalCards(inWorkspace, wheelhouseEnabled: wheelhouseEnabled)
    }

    /// Pure board-display filter. `active == nil` ("All") → every card; otherwise only
    /// cards tagged with `active` (unassigned cards show only in "All").
    /// Turns a drop position in a column's displayed cards into one in the
    /// column's full list. The board can hide cards (another workspace's, or
    /// Wheelhouse terminals), so "before the card at displayed index N" must
    /// land before that same card in the full list, not at full index N.
    static func fullIndex(forDisplayedIndex index: Int, displayed: [TerminalCard], all: [TerminalCard]) -> Int {
        guard displayed.indices.contains(index),
            let full = all.firstIndex(where: { $0.id == displayed[index].id })
        else { return all.count }
        return full
    }

    static func cardsInWorkspace(_ cards: [TerminalCard], active: UUID?) -> [TerminalCard] {
        guard let active else { return cards }
        return cards.filter { $0.workspaceId == active }
    }

    /// Workspace under which newly-created cards are filed: the active workspace, or
    /// `nil` in "All" (unassigned). A card's workspace is fixed at creation;
    /// reassignment is a later feature.
    var newCardWorkspaceId: UUID? { activeWorkspaceProvider() }
}

// MARK: - Quick terminal at a path

extension BoardViewModel {
    /// Create a new transient terminal at a specific directory and select it.
    /// Matches the board column and backend defaults of `quickNewTerminal`.
    /// `title` and `extraTags` let a caller (a Wheelhouse seat's Quick
    /// Terminal) name and mark the card.
    @discardableResult
    func newTerminal(
        at path: String, branch: String? = nil, repoName: String? = nil, title: String? = nil,
        extraTags: [(key: String, value: String)] = [], oneOff command: String? = nil
    ) -> TerminalCard? {
        let column: Column
        if let current = selectedCard,
            let currentColumn = board.columns.first(where: { $0.id == current.columnId })
        {
            column = currentColumn
        } else if let firstColumn = board.columns.first {
            column = firstColumn
        } else {
            return nil
        }

        let existingTitles = Set(
            board.cards.map { $0.title } + tabManager.transientCards.values.map { $0.title })
        let defaults = newTerminalDefaults()

        let card = TerminalCard(
            title: title ?? nextTransientTitle(base: branch, existing: existingTitles),
            tags: autoTags(
                source: "worktree", backend: SettingsStore.shared.backend, branch: branch, repoName: repoName)
                + extraTags.map { Tag(key: $0.key, value: $0.value) },
            columnId: column.id,
            workingDirectory: path,
            initCommand: command ?? "",
            safePasteEnabled: nil,
            allowAutorun: defaults.allowAutorun,
            allowOscClipboard: defaults.allowOscClipboard,
            confirmExternalModifications: defaults.confirmExternalModifications,
            // A one-off command runs directly: every backend doesn't pass the
            // Settings variables on, and closing the tab should stop it.
            backend: command == nil ? nil : .direct,
            workspaceId: newCardWorkspaceId
        )
        card.isTransient = true
        card.runsInitCommandOnce = command != nil
        tabManager.addTransientCard(card)

        if let current = selectedCard {
            tabManager.insertTab(card.id, after: current.id)
        } else {
            tabManager.addTab(card.id)
        }

        objectWillChange.send()
        selectedCard = card
        return card
    }
}
