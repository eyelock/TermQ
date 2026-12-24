import AppKit
import SwiftUI
import TermQCore
import TermQShared

/// Sidebar content for the Wheelhouses tab: every seat of every Wheelhouse,
/// grouped by role group, with a role label on each seat.
///
/// The desk and crew are conversations: clicking one opens it on the stage.
/// Standing roles and workers run unattended, reached through the desk and the
/// dispatcher, so they show as status lines: the bead each one is on.
struct WheelhouseSidebarTab: View {
    @ObservedObject var worktreeViewModel: WorktreeSidebarViewModel
    var onSeatAction: ((Wheelhouse, WheelhouseSeat, WheelhouseSeatAction) -> Void)?

    @ObservedObject private var store: WheelhouseStore = .shared
    @ObservedObject private var stage: WheelhouseStage = .shared
    @ObservedObject private var boardVM: BoardViewModel = .shared
    @ObservedObject private var tabManager: TabManager = BoardViewModel.shared.tabManager
    @ObservedObject private var harnessRepo: HarnessRepository = .shared
    @State private var collapsed: Set<String> = []
    @State private var showingAdd = false
    /// The seat whose "action required" fix panel is open.
    @State private var fixing: WheelhouseSeatFixRequest?
    /// A session the human asked to stop, until they confirm.
    @State private var stopRequest: WheelhouseStopRequest?
    @State private var stopFailure: String?

    private var roots: [String] { worktreeViewModel.repositories.map(\.path) }

    private var visibleWheelhouses: [Wheelhouse] {
        guard !stage.selectedRoot.isEmpty else {
            return stage.focusMode ? Array(store.wheelhouses.prefix(1)) : store.wheelhouses
        }
        let match = store.wheelhouses.filter { $0.root == stage.selectedRoot }
        return match.isEmpty ? store.wheelhouses : match
    }

    private var selectedTitle: String {
        if let match = store.wheelhouses.first(where: { $0.root == stage.selectedRoot }) { return match.title }
        if stage.focusMode, let first = store.wheelhouses.first { return first.title }
        return Strings.Wheelhouse.allWheelhouses
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if !store.wheelhouses.isEmpty {
                WheelhousePanelPicker()
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
            }
            Divider()
            if store.wheelhouses.isEmpty && !store.isLoading {
                emptyState
            } else {
                // Its own host, apart from the Add sheet on the tab.
                list.sheet(item: $fixing) { request in
                    WheelhouseSeatFixSheet(request: request) { wheelhouse, seat, action in
                        onSeatAction?(wheelhouse, seat, action)
                    }
                }
            }
        }
        .onAppear {
            store.refresh(roots: roots)
            // Seat health needs to know which harnesses ynh has.
            if !harnessRepo.listState.isLoaded, case .ready = YNHDetector.shared.status {
                Task { await harnessRepo.refresh() }
            }
        }
        .onChange(of: roots) { _, newRoots in store.refresh(roots: newRoots) }
        .onReceive(
            NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
        ) { _ in
            store.refresh(roots: roots)
        }
        // An install or uninstall changes what a seat needs.
        .onChange(of: harnessRepo.harnesses.map(\.name)) { store.refreshDelegateIssues() }
        .task {
            // Notice a seat whose harness has exited with an error, and one
            // that has recovered, sooner than the work refresh.
            while !Task.isCancelled {
                await store.checkLaunches(cards: boardVM.allTerminals, probe: TerminalSessionManager.shared)
                try? await Task.sleep(for: .seconds(15))
            }
        }
        .confirmationDialog(
            stopRequest.map { Strings.Wheelhouse.stopConfirmTitle($0.seatName) } ?? "",
            isPresented: Binding(get: { stopRequest != nil }, set: { if !$0 { stopRequest = nil } }),
            titleVisibility: .visible, presenting: stopRequest
        ) { request in
            Button(Strings.Wheelhouse.stopConfirmButton, role: .destructive) {
                Task { stopFailure = await store.stop(request.session) }
            }
        } message: { _ in
            Text(Strings.Wheelhouse.stopConfirmMessage(YnhPresence.stopGraceSeconds))
        }
        .alert(
            stopFailure.map { Strings.Wheelhouse.stopFailed($0) } ?? "",
            isPresented: Binding(get: { stopFailure != nil }, set: { if !$0 { stopFailure = nil } })
        ) {
            Button(Strings.Common.ok, role: .cancel) {}
        }
        .sheet(isPresented: $showingAdd) {
            WheelhouseAddSheet { root in await addWheelhouse(root: root) }
        }
        .task {
            while !Task.isCancelled {
                // Longer while bd is slow: every read waits on the seats' lock.
                try? await Task.sleep(for: .seconds(store.workPollInterval))
                guard !Task.isCancelled else { return }
                store.refreshWork(force: true)
                // Commits made in a terminal show up without leaving the app.
                store.refreshDelegateIssues()
            }
        }
        // A delegate that starts or ends is seen within seconds.
        .task { await store.keepReadingPresence() }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 6) {
            Menu {
                Group {
                    if !stage.focusMode {
                        Button {
                            stage.selectedRoot = ""
                            if stage.panel.tab == .activity { stage.showActivity() }
                        } label: {
                            Label(Strings.Wheelhouse.allWheelhouses, systemImage: WheelhouseMenuIcon.allWheelhouses)
                        }
                        if !store.wheelhouses.isEmpty { Divider() }
                    }
                    ForEach(store.wheelhouses) { wheelhouse in
                        Button {
                            stage.selectedRoot = wheelhouse.root
                        } label: {
                            Label(wheelhouse.title, systemImage: WheelhouseMenuIcon.wheelhouse)
                        }
                    }
                    Divider()
                    Button {
                        showingAdd = true
                    } label: {
                        Label(Strings.Wheelhouse.addWheelhouse, systemImage: WheelhouseMenuIcon.add)
                    }
                }
                .labelStyle(.titleAndIcon)
            } label: {
                Text(selectedTitle)
                    .font(.headline)
                    .foregroundColor(.primary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Spacer()

            if store.isLoading {
                ProgressView().controlSize(.small)
            }
            Button {
                showingAdd = true
            } label: {
                Image(systemName: "plus")
            }
            .buttonStyle(.plain)
            .foregroundColor(.secondary)
            .help(Strings.Wheelhouse.addWheelhouse)
            Button {
                store.refresh(roots: roots, forceWork: true)
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.plain)
            .foregroundColor(.secondary)
            .help(Strings.Wheelhouse.refreshHelp)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: - Adding a Wheelhouse

    /// Checks `root` holds a roster and registers it as a repository, which
    /// is where TermQ looks for Wheelhouses. Nil on success, else why not.
    private func addWheelhouse(root: String) async -> String? {
        guard WheelhouseLoader.isWheelhouse(root: root) else {
            return Strings.Wheelhouse.notAWheelhouse(URL(fileURLWithPath: root).lastPathComponent)
        }
        stage.selectedRoot = root
        guard !roots.contains(where: { URL(fileURLWithPath: $0).standardizedFileURL.path == root }) else {
            store.refresh(roots: roots)
            return nil
        }
        do {
            try await worktreeViewModel.addRepository(path: root)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    // MARK: - Empty state

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "steeringwheel")
                .font(.system(size: 28))
                .foregroundColor(.secondary)
            Text(Strings.Wheelhouse.emptyTitle)
                .font(.headline)
            Text(Strings.Wheelhouse.emptyMessage)
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            Button(Strings.Wheelhouse.addWheelhouse) { showingAdd = true }
                .controlSize(.small)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - List

    private var list: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(visibleWheelhouses) { wheelhouse in
                    wheelhouseSection(wheelhouse)
                }
                ForEach(store.failures, id: \.root) { failure in
                    Label(
                        Strings.Wheelhouse.loadFailed(URL(fileURLWithPath: failure.root).lastPathComponent),
                        systemImage: "exclamationmark.triangle"
                    )
                    .font(.caption)
                    .foregroundColor(.orange)
                    .help(failure.reason)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                }
            }
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder
    private func wheelhouseSection(_ wheelhouse: Wheelhouse) -> some View {
        let isCollapsed = collapsed.contains(wheelhouse.root)
        let waiting = attentionCount(in: wheelhouse)
        HStack(spacing: 6) {
            Button {
                toggleCollapsed(wheelhouse)
            } label: {
                Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(.secondary)
                    .frame(width: 10, height: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(wheelhouse.title)
            // On Terminals the name collapses too; elsewhere it opens the
            // Wheelhouse's page.
            Button {
                if let tab = stage.panel.tab {
                    stage.showWheelhouse(wheelhouse.root, tab: tab)
                } else {
                    toggleCollapsed(wheelhouse)
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "steeringwheel")
                        .foregroundColor(.accentColor)
                    Text(wheelhouse.title)
                        .font(.system(size: 13, weight: .semibold))
                    Text(Strings.Wheelhouse.seatCount(wheelhouse.seats.count))
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                    if waiting > 0 {
                        Text("\(waiting)")
                            .font(.caption2.weight(.bold))
                            .foregroundColor(.black)
                            .padding(.horizontal, 5)
                            .background(Capsule().fill(Color.orange))
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isPageShown(wheelhouse) ? .isSelected : [])
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(selection(isPageShown(wheelhouse)))
        .help(wheelhouse.root)
        .contextMenu {
            WheelhousePathMenuItems(path: wheelhouse.root).labelStyle(.titleAndIcon)
        }

        if !isCollapsed {
            if store.workUnavailable.contains(wheelhouse.root) {
                Text(Strings.Wheelhouse.workUnavailable)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .padding(.leading, 28)
                    .padding(.bottom, 2)
            }
            ForEach(wheelhouse.seatsByGroup, id: \.group) { entry in
                groupHeader(entry.group)
                ForEach(entry.seats) { seat in
                    if entry.group.isConversational {
                        conversationRow(seat, in: wheelhouse)
                    } else {
                        statusRow(seat, in: wheelhouse)
                    }
                }
            }
        }
    }

    private func groupHeader(_ group: WheelhouseGroup) -> some View {
        HStack(spacing: 4) {
            Text(Strings.Wheelhouse.groupLabel(group).uppercased())
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(.secondary)
            if let hint = Strings.Wheelhouse.groupHint(group) {
                Text("· \(hint)")
                    .font(.system(size: 10))
                    .foregroundColor(.secondary.opacity(0.8))
                    .lineLimit(1)
            }
        }
        .padding(.leading, 28)
        .padding(.trailing, 10)
        .padding(.top, 8)
        .padding(.bottom, 2)
    }

    // MARK: - Seat state

    private func seatCard(_ seat: WheelhouseSeat, in wheelhouse: Wheelhouse) -> TerminalCard? {
        WheelhouseCardMatcher.card(
            in: boardVM.allTerminals, wheelhouseRoot: wheelhouse.root, seatCommand: seat.command)
    }

    /// What stops the seat from running, if anything. A seat's command is its
    /// ynh harness name, so that is what "installed" looks for.
    private func seatIssues(_ seat: WheelhouseSeat, in wheelhouse: Wheelhouse) -> [WheelhouseSeatIssue] {
        store.issues(for: seat, in: wheelhouse, installed: harnessRepo.isInstalled(name: seat.command))
    }

    private func needsYou(_ card: TerminalCard?) -> Bool {
        guard let card else { return false }
        return tabManager.needsAttention.contains(card.id)
    }

    /// The dot means the same for every seat: orange when it needs you,
    /// filled when its terminal's session is running, green when it has no
    /// running terminal but checked in on a bead recently (a dispatcher may
    /// be running it), hollow otherwise.
    private func dotKind(
        _ card: TerminalCard?, seat: WheelhouseSeat, in wheelhouse: Wheelhouse
    ) -> WheelhouseSeatDot.Kind {
        let presence = store.presence(for: seat, in: wheelhouse)
        let status = SeatStatus.resolve(
            needsYou: needsYou(card),
            hasOpenTerminal: card.map { boardVM.activeSessionCards.contains($0.id) } ?? false,
            presence: presence, workedOnBeadRecently: store.isWorking(seat, in: wheelhouse))
        switch status {
        case .needsYou: return .needsYou
        case .open: return .open
        case .background(let starter):
            return .background(startedBy: starter.flatMap { store.seatName(forCommand: $0, in: wheelhouse) })
        case .working: return .working
        case .connected: return .connected
        case .closed: return .closed
        }
    }

    private func attentionCount(in wheelhouse: Wheelhouse) -> Int {
        wheelhouse.seats.filter { needsYou(seatCard($0, in: wheelhouse)) }.count
    }

    // MARK: - Conversation rows (desk, crew)

    private func conversationRow(_ seat: WheelhouseSeat, in wheelhouse: Wheelhouse) -> some View {
        let card = seatCard(seat, in: wheelhouse)
        let dot = dotKind(card, seat: seat, in: wheelhouse)
        let shown = isShown(seat, in: wheelhouse, card: card)
        let bead = store.currentBead(for: seat, in: wheelhouse)
        let issues = seatIssues(seat, in: wheelhouse)
        return Button {
            openOrFix(seat, in: wheelhouse, issues: issues)
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 8) {
                    WheelhouseSeatDot(kind: dot)
                    Text(seat.name)
                        .font(.system(size: 13, weight: shown ? .semibold : .regular))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    actionRequiredIcon(issues, seat: seat)
                    if store.isUnborn(seat, in: wheelhouse) && card == nil {
                        Image(systemName: "sparkles")
                            .font(.system(size: 9))
                            .foregroundColor(.yellow)
                            .help(Strings.Wheelhouse.unbornHelp)
                    }
                    if let card, stage.isPinned(card.id) {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 8))
                            .foregroundColor(.accentColor)
                    }
                    WheelhouseQuickTerminalBadges(wheelhouse: wheelhouse, seat: seat)
                    Spacer(minLength: 4)
                    WheelhouseRolePill(seat: seat)
                }
                // Same line as every other seat: its bead, or idle.
                statusLine(
                    bead: bead, extra: max(0, store.beadCount(for: seat, in: wheelhouse) - 1),
                    actionRequired: !issues.isEmpty
                )
                .padding(.leading, 16)
            }
            .padding(.leading, 28)
            .padding(.trailing, 10)
            .padding(.vertical, 4)
            .background(selection(shown))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(WheelhouseRowTooltip(row: seat.mandate ?? seat.name, dot: dot.help))
        .contextMenu { seatMenu(seat, in: wheelhouse, card: card) }
    }

    // MARK: - Status rows (standing, workers)

    private func statusRow(_ seat: WheelhouseSeat, in wheelhouse: Wheelhouse) -> some View {
        let card = seatCard(seat, in: wheelhouse)
        let bead = store.currentBead(for: seat, in: wheelhouse)
        let extra = max(0, store.beadCount(for: seat, in: wheelhouse) - 1)
        let issues = seatIssues(seat, in: wheelhouse)
        // The dot means the same everywhere: does this seat have a terminal?
        // What it is working on is the line underneath.
        let dot = dotKind(card, seat: seat, in: wheelhouse)
        return VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 8) {
                WheelhouseSeatDot(kind: dot)
                Text(seat.name)
                    .font(.system(size: 12))
                    .foregroundColor(bead == nil ? .secondary : .primary)
                    .lineLimit(1)
                actionRequiredIcon(issues, seat: seat)
                WheelhouseQuickTerminalBadges(wheelhouse: wheelhouse, seat: seat)
                Spacer(minLength: 4)
                WheelhouseRolePill(seat: seat)
            }
            statusLine(bead: bead, extra: extra, actionRequired: !issues.isEmpty)
                .padding(.leading, 16)
        }
        .padding(.leading, 28)
        .padding(.trailing, 10)
        .padding(.vertical, 3)
        .background(selection(isShown(seat, in: wheelhouse, card: card)))
        .contentShape(Rectangle())
        .onTapGesture {
            // One rule for every seat: a click opens it, or shows what it
            // needs first.
            openOrFix(seat, in: wheelhouse, issues: issues)
        }
        .overlay(WheelhouseRowTooltip(row: seat.mandate ?? seat.name, dot: dot.help))
        .contextMenu { seatMenu(seat, in: wheelhouse, card: card) }
    }

    /// A click on a seat. On Activity and Memories it picks whose page is
    /// shown, and never launches anything. On Terminals: open it, or, while something stops it from running,
    /// show the fix panel instead of a launch that would fail.
    private func openOrFix(_ seat: WheelhouseSeat, in wheelhouse: Wheelhouse, issues: [WheelhouseSeatIssue]) {
        if let tab = stage.panel.tab {
            // The open page stays, with the session picked on it.
            if case .seat(let page) = stage.panel, page.root == wheelhouse.root, page.command == seat.command {
                return
            }
            stage.showSeat(WheelhouseSeatPage(root: wheelhouse.root, command: seat.command, tab: tab))
        } else if issues.isEmpty {
            onSeatAction?(wheelhouse, seat, .open)
        } else {
            fixing = WheelhouseSeatFixRequest(wheelhouse: wheelhouse, seat: seat)
        }
    }

    @ViewBuilder
    private func actionRequiredIcon(_ issues: [WheelhouseSeatIssue], seat: WheelhouseSeat) -> some View {
        if !issues.isEmpty {
            Image(systemName: WheelhouseMenuIcon.actionRequired)
                .font(.system(size: 9.5))
                .foregroundColor(.orange)
                .help(WheelhouseSeatFixSheet.tooltip(for: issues, seat: seat))
        }
    }

    @ViewBuilder
    private func statusLine(bead: WheelhouseBead?, extra: Int, actionRequired: Bool = false) -> some View {
        if actionRequired {
            Text(Strings.Wheelhouse.actionRequired)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundColor(.orange)
        } else if let bead {
            // One line that truncates as a whole, so a narrow sidebar never
            // splits the bead id across lines.
            (Text(bead.id).font(.system(size: 10, design: .monospaced))
                + Text(" " + bead.title).font(.system(size: 10.5))
                + Text(extra > 0 ? "  +\(extra)" : "").font(.system(size: 10)))
                .foregroundColor(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
            if let pr = bead.pullRequestShortName {
                Text(Strings.Wheelhouse.waitingOn(pr))
                    .font(.system(size: 10))
                    .foregroundColor(.purple)
            }
        } else {
            Text(Strings.Wheelhouse.statusIdle)
                .font(.system(size: 10.5))
                .foregroundColor(.secondary.opacity(0.7))
        }
    }

    private func seatMenu(_ seat: WheelhouseSeat, in wheelhouse: Wheelhouse, card: TerminalCard?) -> some View {
        seatMenuItems(seat, in: wheelhouse, card: card).labelStyle(.titleAndIcon)
    }

    /// One "Stop Session…" per session ynh has running for the seat, told
    /// apart by when it started. Asks before anything is stopped.
    @ViewBuilder
    private func stopItems(_ seat: WheelhouseSeat, in wheelhouse: Wheelhouse) -> some View {
        let sessions = store.stoppableSessions(for: seat, in: wheelhouse)
        ForEach(sessions) { session in
            Button(role: .destructive) {
                stopRequest = WheelhouseStopRequest(seatName: seat.name, session: session)
            } label: {
                let started = session.startedAt.map { $0.formatted(date: .omitted, time: .shortened) }
                Label(
                    sessions.count > 1
                        ? started.map { Strings.Wheelhouse.stopSessionStarted($0) }
                            ?? Strings.Wheelhouse.stopSession : Strings.Wheelhouse.stopSession,
                    systemImage: WheelhouseMenuIcon.stopSession)
            }
        }
        if !sessions.isEmpty { Divider() }
    }

    @ViewBuilder
    private func seatMenuItems(_ seat: WheelhouseSeat, in wheelhouse: Wheelhouse, card: TerminalCard?) -> some View {
        // Same shape for every seat, and the same launch group as every other
        // launch menu.
        if let onSeatAction {
            let issues = seatIssues(seat, in: wheelhouse)
            WheelhouseSeatActionItems(
                wheelhouse: wheelhouse, seat: seat, cardId: card?.id, showsOpen: true,
                unborn: store.isUnborn(seat, in: wheelhouse), installed: harnessRepo.isInstalled(name: seat.command),
                blockedBy: WheelhouseSeatHealth.blockingDelegates(in: issues), onSeatAction: onSeatAction)
            Divider()
        }
        if let card {
            WheelhouseKeepOnStageToggle(cardId: card.id)
        }
        stopItems(seat, in: wheelhouse)
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(seat.command, forType: .string)
        } label: {
            Label(Strings.Wheelhouse.copyCommand, systemImage: WheelhouseMenuIcon.copy)
        }
        let folder = WheelhouseSeatHealth.harnessDirectory(root: wheelhouse.root, seat: seat)
        if FileManager.default.fileExists(atPath: folder) {
            Divider()
            WheelhousePathMenuItems(path: folder)
        }
    }
}

// MARK: - What the main panel is showing

extension WheelhouseSidebarTab {
    private func toggleCollapsed(_ wheelhouse: Wheelhouse) {
        if collapsed.remove(wheelhouse.root) == nil { collapsed.insert(wheelhouse.root) }
    }

    /// Whether the main panel shows this Wheelhouse's own page. With one
    /// Wheelhouse in view, the page about all of them is its page too.
    private func isPageShown(_ wheelhouse: Wheelhouse) -> Bool {
        switch stage.panel {
        case .wheelhouse(let root, _): return root == wheelhouse.root
        case .activity: return visibleWheelhouses.count == 1
        case .terminals, .seat: return false
        }
    }

    /// Whether a seat's row is the one the main panel is about: on stage on
    /// Terminals, else the seat whose page is open.
    private func isShown(_ seat: WheelhouseSeat, in wheelhouse: Wheelhouse, card: TerminalCard?) -> Bool {
        switch stage.panel {
        case .terminals: return card.map { stage.isOnStage($0.id) } ?? false
        case .seat(let page): return page.root == wheelhouse.root && page.command == seat.command
        case .activity, .wheelhouse: return false
        }
    }

    private func selection(_ selected: Bool) -> some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(selected ? Color.accentColor.opacity(0.16) : Color.clear)
            .padding(.horizontal, 4)
    }
}

/// A session the human asked to stop, awaiting their confirmation.
struct WheelhouseStopRequest: Identifiable {
    let seatName: String
    let session: YnhSession
    var id: String { session.address }
}

// MARK: - Shared pieces

/// A seat's status dot.
struct WheelhouseSeatDot: View {
    enum Kind: Equatable {
        /// Rang the bell: the human is next.
        case needsYou
        /// Its terminal's session is running.
        case open
        /// A session ynh has open with no terminal of TermQ's, and who started
        /// it. ynh cannot say whether it is busy, so this does not claim work.
        case background(startedBy: String?)
        /// Reachable by its A2A endpoint, with nothing running.
        case connected
        /// No running terminal of its own, but it checked in on a bead recently.
        case working
        /// No running session.
        case closed
    }

    let kind: Kind

    var body: some View {
        // No tooltip of its own: the seat's row carries one tooltip that
        // says what the dot means while the pointer is over it (see
        // `WheelhouseRowTooltip`). Two tooltips over one area flicker.
        shape.frame(width: 8, height: 8)
    }

    @ViewBuilder
    private var shape: some View {
        switch kind {
        case .needsYou:
            Circle()
                .fill(Color.orange)
                .frame(width: 8, height: 8)
                .overlay(Circle().stroke(Color.orange.opacity(0.35), lineWidth: 3))
        case .open:
            Circle()
                .fill(Color.accentColor)
                .frame(width: 8, height: 8)
        case .background:
            // A ring with a core: unlike the solid dots it is a different
            // shape, so it reads at a glance as "open, but not here".
            Circle()
                .stroke(Color.green, lineWidth: 1.75)
                .frame(width: 10, height: 10)
                .overlay(Circle().fill(Color.green).frame(width: 4, height: 4))
        case .connected:
            Circle()
                .stroke(Color.green, lineWidth: 1.75)
                .frame(width: 8, height: 8)
        case .working:
            Circle()
                .fill(Color.green)
                .frame(width: 8, height: 8)
        case .closed:
            Circle()
                .stroke(Color.secondary.opacity(0.7), lineWidth: 1.5)
                .frame(width: 8, height: 8)
        }
    }
}

/// One tooltip for a whole seat row, with text that depends on where the
/// pointer is: what the dot means over the strip the dot sits in, the seat's
/// description everywhere else. It passes every click through.
struct WheelhouseRowTooltip: NSViewRepresentable {
    /// The seat's description.
    let row: String
    /// What the dot means; nil when the colour says it all.
    let dot: String?

    /// Width of the leading strip that counts as "over the dot": the row's
    /// leading padding, the dot, and a little margin.
    static let dotStrip: CGFloat = 40

    /// Two tooltip rects that never overlap, each with its own text. One rect
    /// with text chosen by position does not work: AppKit asks for the text
    /// when the pointer enters a rect, not as it moves within it.
    final class Region: NSView, NSViewToolTipOwner {
        var rowText = ""
        var dotText: String?
        private var stripTag: NSView.ToolTipTag = 0

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            removeAllToolTips()
            let edge = min(WheelhouseRowTooltip.dotStrip, bounds.width)
            let rtl = userInterfaceLayoutDirection == .rightToLeft
            let strip = NSRect(
                x: rtl ? bounds.width - edge : 0, y: 0, width: edge, height: bounds.height)
            let rest = NSRect(
                x: rtl ? 0 : edge, y: 0, width: max(0, bounds.width - edge), height: bounds.height)
            stripTag = addToolTip(strip, owner: self, userData: nil)
            if rest.width > 0 { addToolTip(rest, owner: self, userData: nil) }
        }

        func view(
            _ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint,
            userData data: UnsafeMutableRawPointer?
        ) -> String {
            tag == stripTag ? (dotText ?? rowText) : rowText
        }
    }

    func makeNSView(context: Context) -> Region {
        let view = Region()
        view.rowText = row
        view.dotText = dot
        return view
    }

    func updateNSView(_ view: Region, context: Context) {
        view.rowText = row
        view.dotText = dot
    }
}

extension WheelhouseSeatDot.Kind {
    /// What the dot says, for a tooltip. Nil where the colour says it all.
    var help: String? {
        switch self {
        case .needsYou, .open, .closed: return nil
        case .connected: return Strings.Wheelhouse.connectedHelp
        case .working: return Strings.Wheelhouse.workingHelp
        case .background(let startedBy):
            return startedBy.map { Strings.Wheelhouse.backgroundStartedByHelp($0) }
                ?? Strings.Wheelhouse.backgroundHelp
        }
    }
}

/// One numbered badge per Quick Terminal a seat has, in the sidebar and in
/// the seat's pane header: click one to show it where Quick Terminals go (its
/// own place on stage, or the panel beneath its seat), right-click to close it.
struct WheelhouseQuickTerminalBadges: View {
    let wheelhouse: Wheelhouse
    let seat: WheelhouseSeat

    @ObservedObject private var stage: WheelhouseStage = .shared
    @ObservedObject private var boardVM: BoardViewModel = .shared

    var body: some View {
        let terminals = WheelhouseCardMatcher.quickTerminals(
            in: boardVM.allTerminals, wheelhouseRoot: wheelhouse.root, seatCommand: seat.command)
        let seatCard = WheelhouseCardMatcher.card(
            in: boardVM.allTerminals, wheelhouseRoot: wheelhouse.root, seatCommand: seat.command)
        // In Split, the one a seat's panel shows counts as on stage.
        let shownInPanel =
            stage.quickTerminalPlacement == .split
            ? seatCard.flatMap { seatCard in
                stage.isOnStage(seatCard.id)
                    ? stage.splitQuickTerminal(for: seatCard.id, among: terminals.map(\.id)) : nil
            } : nil
        HStack(spacing: 3) {
            ForEach(terminals, id: \.id) { card in
                let number = WheelhouseCardMatcher.quickTerminalNumber(card) ?? 0
                WheelhouseQuickTerminalBadge(
                    number: number, running: boardVM.activeSessionCards.contains(card.id),
                    onStage: stage.isOnStage(card.id) || shownInPanel == card.id
                )
                .help(Strings.Wheelhouse.quickTerminalHelp(number, seat.name))
                .highPriorityGesture(
                    TapGesture().onEnded {
                        stage.showQuickTerminal(card.id, seatCard: seatCard?.id)
                        if stage.quickTerminalPlacement == .split, let seatCard {
                            boardVM.selectCard(seatCard)
                        } else {
                            boardVM.selectCard(card)
                        }
                    }
                )
                .contextMenu {
                    Button(role: .destructive) {
                        stage.closeQuickTerminal(card)
                    } label: {
                        Label(Strings.Wheelhouse.closeTerminal, systemImage: WheelhouseMenuIcon.closeTerminal)
                            .labelStyle(.titleAndIcon)
                    }
                }
            }
        }
    }
}

/// A seat's Quick Terminal: its number in a small accent circle, solid
/// while its shell runs, outlined once it has ended, ringed while on stage.
struct WheelhouseQuickTerminalBadge: View {
    let number: Int
    let running: Bool
    let onStage: Bool

    var body: some View {
        Text("\(number)")
            .font(.system(size: 9, weight: .bold, design: .rounded))
            .foregroundColor(running ? .white : .accentColor)
            .frame(width: 15, height: 15)
            .background(Circle().fill(running ? Color.accentColor : Color.clear))
            .overlay(Circle().stroke(Color.accentColor, lineWidth: running ? 0 : 1))
            .overlay(Circle().stroke(Color.accentColor.opacity(onStage ? 0.45 : 0), lineWidth: 2).padding(-2.5))
            .contentShape(Circle())
    }
}

/// A seat's role: symbol plus label, such as "Builder · ynh".
struct WheelhouseRolePill: View {
    let seat: WheelhouseSeat

    var body: some View {
        if let role = seat.effectiveRole, let label = Strings.Wheelhouse.roleLabel(for: seat) {
            HStack(spacing: 3) {
                Image(systemName: role.symbolName)
                    .font(.system(size: 9))
                Text(label)
                    .font(.system(size: 10.5))
                    .lineLimit(1)
            }
            .foregroundColor(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.07)))
        }
    }
}

/// Settings' Wheelhouses section. More Wheelhouse settings go here.
struct WheelhouseSettingsSection: View {
    @ObservedObject private var stage: WheelhouseStage = .shared

    var body: some View {
        Section {
            WheelhouseTabSettingToggle()
            Picker(Strings.Settings.Wheelhouse.quickTerminalPlacement, selection: $stage.quickTerminalPlacement) {
                Text(Strings.Settings.Wheelhouse.placementStaged).tag(WheelhouseQuickTerminalPlacement.staged)
                Text(Strings.Settings.Wheelhouse.placementSplit).tag(WheelhouseQuickTerminalPlacement.split)
            }
            .help(Strings.Settings.Wheelhouse.quickTerminalPlacementHelp)
        } header: {
            Text(Strings.Wheelhouse.title)
        }
    }
}

/// Settings toggle for the Wheelhouses sidebar tab (`feature.wheelhouseTab`),
/// and, while it is on, the names whose beads make up the human's inbox.
struct WheelhouseTabSettingToggle: View {
    @AppStorage("feature.wheelhouseTab") private var enabled = false
    @AppStorage(WheelhouseStore.inboxHumanNameKey) private var humanName = WheelhouseInbox.defaultHumanName
    @AppStorage(WheelhouseStore.inboxOwnNameKey) private var ownName = ""

    var body: some View {
        Toggle(Strings.Settings.Wheelhouse.enableTab, isOn: $enabled)
            .help(Strings.Settings.Wheelhouse.enableTabHelp)
        if enabled {
            TextField(
                Strings.Settings.Wheelhouse.inboxHumanName, text: $humanName,
                prompt: Text(WheelhouseInbox.defaultHumanName)
            )
            .help(Strings.Settings.Wheelhouse.inboxHumanNameHelp)
            .onSubmit { WheelhouseStore.shared.refreshWork(force: true) }
            TextField(Strings.Settings.Wheelhouse.inboxOwnName, text: $ownName)
                .help(Strings.Settings.Wheelhouse.inboxOwnNameHelp)
                .onSubmit { WheelhouseStore.shared.refreshWork(force: true) }
        }
    }
}
