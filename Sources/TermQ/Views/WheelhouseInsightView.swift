import SwiftUI
import TermQShared

/// Terminals, Activity or Memories: what fills the Wheelhouse's main panel.
struct WheelhousePanelPicker: View {
    /// Small, for the stage's top bar.
    var compact = false

    @ObservedObject private var stage: WheelhouseStage = .shared
    @ObservedObject private var store: WheelhouseStore = .shared

    private enum Choice {
        case terminals
        case activity
        case memories
    }

    var body: some View {
        Picker(Strings.Wheelhouse.stageTitle, selection: choice) {
            Text(Strings.WheelhouseInsight.terminals).tag(Choice.terminals)
            Text(Strings.WheelhouseInsight.activity).tag(Choice.activity)
            Text(Strings.WheelhouseInsight.memories).tag(Choice.memories)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(compact ? .small : .regular)
        .fixedSize()
    }

    private var choice: Binding<Choice> {
        Binding(
            get: {
                switch stage.panel.tab {
                case nil: return .terminals
                case .activity: return .activity
                case .memory: return .memories
                }
            },
            set: {
                stage.forgetRemovedPages()
                switch $0 {
                case .terminals: stage.showTerminals()
                case .activity: stage.showActivityTab()
                case .memories: stage.showMemoriesTab(fallback: firstWheelhouse)
                }
            })
    }

    /// The first Wheelhouse in view.
    private var firstWheelhouse: WheelhousePanel? {
        store.wheelhouses.first { stage.selectedRoot.isEmpty || $0.root == stage.selectedRoot }
            .map { .wheelhouse(root: $0.root, tab: .memory) }
    }
}

/// The picker sits in the sidebar; with that hidden, the stage's top bar has
/// it, so the other tabs stay in reach.
struct WheelhouseTopBarPicker: View {
    @AppStorage(SidebarState.sidebarCollapsedKey) private var isSidebarCollapsed = false

    var body: some View {
        if isSidebarCollapsed { WheelhousePanelPicker(compact: true) }
    }
}

extension WheelhouseStage {
    /// Forgets the pages of seats and Wheelhouses that have since gone.
    func forgetRemovedPages() {
        let wheelhouses = WheelhouseStore.shared.wheelhouses
        forgetPages(
            where: { page in
                wheelhouses.contains { wheelhouse in
                    wheelhouse.root == page.root && wheelhouse.seats.contains { $0.command == page.command }
                }
            },
            wheelhouseExists: { root in wheelhouses.contains { $0.root == root } })
    }
}

/// The page behind the terminals: every seat's activity, or one seat's
/// activity or memory.
struct WheelhouseInsightView: View {
    let wheelhouses: [Wheelhouse]
    let onSeatAction: (Wheelhouse, WheelhouseSeat, WheelhouseSeatAction) -> Void

    @ObservedObject private var stage: WheelhouseStage = .shared
    @ObservedObject private var insight: WheelhouseInsightStore = .shared
    @ObservedObject private var store: WheelhouseStore = .shared
    @AppStorage(SidebarState.sidebarCollapsedKey) private var isSidebarCollapsed = false
    /// Bumped to read again now. Reads belong to the page's task, so one asked
    /// for by hand ends with the page too.
    @State private var readsAsked = 0

    private struct ReadKey: Equatable {
        let window: YnrWindow
        let asked: Int
    }

    private struct OpenSeat {
        let page: WheelhouseSeatPage
        let wheelhouse: Wheelhouse
        let seat: WheelhouseSeat
    }

    /// The seat whose page is open. It may be of a Wheelhouse other than the
    /// one in view: its menu can be opened from an all-Wheelhouses list.
    private var seatPage: OpenSeat? {
        guard case .seat(let page) = stage.panel,
            let wheelhouse = store.wheelhouses.first(where: { $0.root == page.root }),
            let seat = wheelhouse.seats.first(where: { $0.command == page.command })
        else { return nil }
        return OpenSeat(page: page, wheelhouse: wheelhouse, seat: seat)
    }

    /// The one Wheelhouse the page is about, if it is about one.
    private var pageWheelhouse: Wheelhouse? {
        guard case .wheelhouse(let root, _) = stage.panel else { return nil }
        return store.wheelhouses.first { $0.root == root }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var content: some View {
        if let found = seatPage, found.page.tab == .memory {
            WheelhouseSeatMemoryView(wheelhouse: found.wheelhouse, seat: found.seat)
                .id(WheelhouseInsightStore.key(found.seat, in: found.wheelhouse))
        } else if let wheelhouse = pageWheelhouse, stage.panel.tab == .memory {
            WheelhouseMemoryOverview(wheelhouse: wheelhouse)
                .id(wheelhouse.root)
        } else {
            activity
                .task(id: ReadKey(window: insight.window, asked: readsAsked)) {
                    await insight.keepReadingSessions(insight.window)
                }
                // The sidebar asks too, but it can be hidden.
                .task { await store.keepReadingPresence() }
        }
    }

    @ViewBuilder
    private var activity: some View {
        if let read = insight.current {
            // Each tick moves the open sessions on.
            TimelineView(.periodic(from: .now, by: 30)) { context in
                let shown = pageWheelhouse.map { [$0] } ?? wheelhouses
                let model = WheelhouseActivity(
                    sessions: read.sessions, since: read.since,
                    wheelhouses: seatPage.map { [$0.wheelhouse] } ?? shown, among: store.wheelhouses,
                    running: store.runningSessions, runningAsOf: store.presenceAsOf, read: read.moment,
                    now: context.date)
                if let found = seatPage {
                    WheelhouseSeatActivityView(
                        rows: model.rows.filter { $0.seat.command == found.seat.command }, everySeats: model.rows,
                        page: found.page, now: context.date, ask: ask)
                } else {
                    WheelhouseActivityView(model: model, wheelhouses: shown, window: insight.window)
                }
            }
        } else if let problem = insight.sessionsProblem {
            WheelhouseInsightProblem(problem: problem, subject: .activity) { readsAsked += 1 }
        } else {
            ProgressView(Strings.WheelhouseInsight.reading)
                .controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            historyButtons
            // The sidebar picks the page; with it hidden, this menu does.
            if isSidebarCollapsed {
                seatMenu
            } else {
                Text(pageTitle)
                    .font(.system(size: 13, weight: .bold))
            }
            if let found = seatPage {
                WheelhouseRolePill(seat: found.seat)
                terminalButton(found.seat, in: found.wheelhouse)
            }
            Spacer(minLength: 8)
            if stage.panel.tab != .memory { sessionControls }
        }
        .padding(.horizontal, 14)
        .frame(height: 38)
    }

    private var historyButtons: some View {
        HStack(spacing: 2) {
            historyButton(
                "chevron.left", Strings.WheelhouseInsight.back, enabled: !stage.history.earlier.isEmpty
            ) {
                stage.forgetRemovedPages()
                stage.goBack()
            }
            historyButton(
                "chevron.right", Strings.WheelhouseInsight.forward, enabled: !stage.history.later.isEmpty
            ) {
                stage.forgetRemovedPages()
                stage.goForward()
            }
        }
    }

    private func historyButton(
        _ symbol: String, _ name: String, enabled: Bool, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(!enabled)
        .help(name)
        .accessibilityLabel(name)
    }

    private var pageTitle: String {
        seatPage?.seat.name ?? pageWheelhouse?.title ?? Strings.WheelhouseInsight.allSeats
    }

    /// Whose page this is, on both tabs. Activity can also show every seat.
    private var seatMenu: some View {
        let page = seatPage?.page
        let tab = stage.panel.tab ?? .activity
        return Menu {
            if tab == .activity {
                Button(Strings.WheelhouseInsight.allSeats) { stage.showActivity() }
                Divider()
            }
            ForEach(wheelhouses, id: \.root) { wheelhouse in
                Section(wheelhouses.count > 1 ? wheelhouse.name : "") {
                    Button(wheelhouse.title) { stage.showWheelhouse(wheelhouse.root, tab: tab) }
                    ForEach(wheelhouse.seats, id: \.command) { seat in
                        Button(seat.name) {
                            stage.showSeat(
                                WheelhouseSeatPage(root: wheelhouse.root, command: seat.command, tab: tab))
                        }
                    }
                }
            }
        } label: {
            Text(pageTitle)
                .font(.system(size: 13, weight: .bold))
        }
        .fixedSize()
    }

    /// Opens the seat of a session that didn't finish and tells it which one.
    private func ask(about row: WheelhouseActivity.Row) {
        let question = WheelhouseSessionDetail.question(about: row.session, state: row.state)
        onSeatAction(row.wheelhouse, row.seat, .ask(question))
    }

    @ViewBuilder
    private func terminalButton(_ seat: WheelhouseSeat, in wheelhouse: Wheelhouse) -> some View {
        if hasRunningTerminal(seat, in: wheelhouse) {
            Button(Strings.Wheelhouse.showTerminal) { onSeatAction(wheelhouse, seat, .open) }
                .controlSize(.small)
        }
    }

    /// Only a seat that is running has a terminal to show: this button never
    /// launches one.
    private func hasRunningTerminal(_ seat: WheelhouseSeat, in wheelhouse: Wheelhouse) -> Bool {
        store.seatCards(in: BoardViewModel.shared.allTerminals, root: wheelhouse.root).contains { card in
            store.seat(for: card)?.seat.command == seat.command
                && TerminalSessionManager.shared.hasActiveSession(for: card.id)
        }
    }

    @ViewBuilder
    private var sessionControls: some View {
        if insight.isReadingSessions {
            ProgressView().controlSize(.small)
        } else if insight.current != nil, insight.sessionsProblem != nil {
            Label(Strings.WheelhouseInsight.activityFailed, systemImage: "exclamationmark.triangle")
                .font(.system(size: 11))
                .foregroundColor(.orange)
        }
        if let read = insight.current {
            Text(Strings.WheelhouseInsight.readAt(read.at.formatted(date: .omitted, time: .shortened)))
                .font(.system(size: 11))
                .foregroundColor(.secondary)
        }
        Button {
            readsAsked += 1
        } label: {
            Image(systemName: "arrow.clockwise")
        }
        .buttonStyle(.borderless)
        .disabled(insight.isReadingSessions)
        .help(Strings.WheelhouseInsight.readAgain)
        .accessibilityLabel(Strings.WheelhouseInsight.readAgain)
        Picker(Strings.WheelhouseInsight.sessions, selection: $insight.window) {
            ForEach(YnrWindow.allCases, id: \.self) { window in
                Text(Strings.WheelhouseInsight.window(window)).tag(window)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.small)
        .fixedSize()
    }
}

/// Why a page has nothing to show, and what to do about it.
struct WheelhouseInsightProblem: View {
    enum Subject {
        case activity
        case memory
        case wheelhouseMemory
    }

    let problem: WheelhouseInsightStore.Problem
    let subject: Subject
    let onRetry: () -> Void

    private typealias Wording = Strings.WheelhouseInsight

    private var wording: (title: String, message: String) {
        switch (problem, subject) {
        case (.notInstalled, .activity): return (Wording.installYnr, Wording.installYnrMessage)
        case (.notInstalled, .memory), (.notInstalled, .wheelhouseMemory):
            return (Wording.installYnm, Wording.installYnmMessage)
        case (.needsNewerVersion, _): return (Wording.updateYnr, Wording.updateYnrMessage)
        case (.failed(let reason), .activity): return (Wording.activityFailed, reason)
        case (.failed(let reason), .memory): return (Wording.memoryFailed, reason)
        case (.failed(let reason), .wheelhouseMemory): return (Wording.wheelhouseMemoryFailed, reason)
        }
    }

    var body: some View {
        ContentUnavailableView {
            Label(
                wording.title,
                systemImage: subject == .activity ? WheelhouseMenuIcon.activity : WheelhouseMenuIcon.memory)
        } description: {
            Text(wording.message)
                .textSelection(.enabled)
        } actions: {
            Button(Strings.Wheelhouse.tryAgain, action: onRetry)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Shared pieces

/// Chart colours that stay apart in light and dark, and for colour-blind eyes.
enum WheelhouseInsightColor {
    static let blue = Color(red: 0x2a / 255, green: 0x78 / 255, blue: 0xd6 / 255)
    static let green = Color(red: 0x17 / 255, green: 0xa0 / 255, blue: 0x85 / 255)
    static let orange = Color(red: 0xe0 / 255, green: 0x70 / 255, blue: 0x2a / 255)
}

/// How a session's state looks: always with its name beside it, since colour
/// alone doesn't tell them apart for everyone.
extension YnrSessionState {
    /// The bar on the timeline.
    var color: Color {
        switch self {
        case .open: return WheelhouseInsightColor.blue
        case .ended, .stopped: return WheelhouseInsightColor.blue.opacity(0.45)
        case .failed, .killed, .didNotStart: return WheelhouseInsightColor.orange
        case .noEndRecorded: return .secondary
        }
    }

    /// The small symbol beside its name, which a pale colour would lose.
    var symbolColor: Color {
        switch self {
        case .ended, .stopped: return .secondary
        case .open, .failed, .killed, .didNotStart, .noEndRecorded: return color
        }
    }

    var symbol: String {
        switch self {
        case .open: return "circle.fill"
        case .ended: return "checkmark.circle"
        case .stopped: return "stop.circle"
        case .failed, .killed: return "xmark.circle.fill"
        case .didNotStart: return "exclamationmark.circle.fill"
        case .noEndRecorded: return "questionmark.circle"
        }
    }
}

/// A session's bar: outlined when no end was recorded, since where it ends
/// isn't known.
struct WheelhouseSessionBar: View {
    let state: YnrSessionState

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 3)
        if state == .noEndRecorded {
            shape.strokeBorder(state.color, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
        } else {
            shape.fill(state.color)
                .overlay(shape.strokeBorder(Color(nsColor: .windowBackgroundColor), lineWidth: 0.5))
        }
    }
}

struct WheelhouseSessionStateLabel: View {
    let state: YnrSessionState

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: state.symbol)
                .font(.system(size: 10))
                .foregroundColor(state.symbolColor)
            Text(Strings.WheelhouseInsight.state(state))
        }
    }
}

enum WheelhouseInsightFormat {
    static func length(_ seconds: TimeInterval) -> String {
        let allowed: Set<Duration.UnitsFormatStyle.Unit> =
            seconds < 60 ? [.seconds] : seconds < 3600 ? [.minutes] : [.hours, .minutes]
        return Duration.seconds(seconds.rounded())
            .formatted(.units(allowed: allowed, width: .narrow))
    }

    static func cost(_ usd: Double) -> String { usd.formatted(.currency(code: "USD")) }

    /// A session's own cost, then in brackets the total with the sessions it
    /// started. Nil when neither is known.
    static func cost(_ own: Double?, withStarted total: Double?) -> String? {
        guard let total else { return own.map(cost) }
        return "\(own.map(cost) ?? "–") (\(cost(total)))"
    }

    static func count(_ value: Int) -> String { value.formatted(.number.notation(.compactName)) }

    /// The time alone for today, else with its day.
    static func moment(_ date: Date, now: Date = Date()) -> String {
        Calendar.current.isDate(date, inSameDayAs: now)
            ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(.dateTime.day().month(.abbreviated).hour().minute())
    }
}
