import SwiftUI
import TermQShared

/// One session: how it went, where its time went, and what happened.
struct WheelhouseSessionDetail: View {
    let row: WheelhouseActivity.Row
    let others: [WheelhouseActivity.Row]
    /// Cost with the sessions started, by session id.
    let totals: [String: Double]
    /// Nil until what happened has been read.
    let entries: [YnrTimelineEntry]?
    /// Whether the last read of what happened failed.
    let failed: Bool
    let now: Date
    let ask: () -> Void

    private typealias Wording = Strings.WheelhouseInsight
    private var session: YnrSession { row.session }
    @ObservedObject private var stage: WheelhouseStage = .shared
    /// The tool lines opened to show each call.
    @State private var openLines: Set<Int> = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                heading
                advice
                breakdown
                happened
                if failed {
                    Label(Wording.activityFailed, systemImage: "exclamationmark.triangle")
                        .font(.system(size: 12))
                        .foregroundColor(.orange)
                }
            }
            .padding(16)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(session.item ?? WheelhouseInsightFormat.moment(session.startedAt, now: now))
                .font(.system(size: 16, weight: .semibold))
                .textSelection(.enabled)
            HStack(spacing: 14) {
                WheelhouseSessionStateLabel(state: row.state)
                    .help(session.exitCode.flatMap { $0 == 0 ? nil : Wording.exitCode($0) } ?? "")
                Text(WheelhouseInsightFormat.length(session.duration(state: row.state, now: now)))
                if session.item != nil {
                    Text(WheelhouseInsightFormat.moment(session.startedAt, now: now))
                }
                if let starter = session.startedBy {
                    Text("\(Wording.startedBy): \(name(ofSeat: starter))")
                }
            }
            .font(.system(size: 12))
            .foregroundColor(.secondary)
        }
    }

    /// What happened to a session that didn't finish, and a way to follow up.
    @ViewBuilder
    private var advice: some View {
        if let text = Wording.advice(row.state) {
            VStack(alignment: .leading, spacing: 8) {
                Text(text)
                    .font(.system(size: 12))
                    .fixedSize(horizontal: false, vertical: true)
                Button(Wording.askSeat(row.seat.name), action: ask)
                    .controlSize(.small)
                    .help(Wording.askSeatHelp)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
        }
    }

    /// What the seat is told. It reads the session for itself, and waits.
    static func question(about session: YnrSession, state: YnrSessionState) -> String {
        var ended: String
        switch state {
        case .stopped: ended = "was stopped by a signal before it finished"
        case .killed: ended = "was forced to quit before it finished"
        default: ended = "ended with an error"
        }
        if let code = session.exitCode, code != 0 { ended += " (exit code \(code))" }
        let dates = ISO8601DateFormatter()
        let started = dates.string(from: session.startedAt)
        // ynr looks back a week unless told; the page goes back further.
        let since = dates.string(from: session.startedAt.addingTimeInterval(-60))
        return "Your session that started at \(started) (ynr session \(session.id)) \(ended). "
            + "Check what it had done, using `ynr query session \(session.id) --since \(since)` and your notes, "
            + "then tell me what happened and what is left. Don't change anything until I reply."
    }

    private func name(ofSeat command: String) -> String {
        row.wheelhouse.seats.first { $0.command == command }?.name ?? command
    }

    // MARK: Where the time went

    private struct Share: Identifiable {
        let name: String
        let seconds: Double
        let color: Color
        var id: String { name }
    }

    /// Tools and requests can overlap, so the parts can add up to more than
    /// the session: then nothing is called idle.
    private var shares: [Share] {
        let model = session.modelSeconds ?? 0
        let tools = session.toolSeconds ?? 0
        let waiting = session.waitingSeconds ?? 0
        let idle = max(0, session.duration(state: row.state, now: now) - model - tools - waiting)
        return [
            Share(name: Wording.model, seconds: model, color: WheelhouseInsightColor.blue),
            Share(name: Wording.tools, seconds: tools, color: WheelhouseInsightColor.green),
            Share(name: Wording.waitingForYou, seconds: waiting, color: WheelhouseInsightColor.orange),
            Share(name: Wording.idle, seconds: idle, color: .secondary.opacity(0.35)),
        ].filter { $0.seconds > 0 }
    }

    @ViewBuilder
    private var breakdown: some View {
        if session.hasBreakdown {
            VStack(alignment: .leading, spacing: 8) {
                Text(Wording.whereTimeWent).font(.system(size: 13, weight: .semibold))
                bar
                HStack(spacing: 16) {
                    ForEach(shares) { share in
                        HStack(spacing: 5) {
                            RoundedRectangle(cornerRadius: 2).fill(share.color).frame(width: 9, height: 9)
                            Text(share.name)
                            Text(WheelhouseInsightFormat.length(share.seconds))
                                .monospacedDigit()
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .font(.system(size: 12))
            }
            figures
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text(Wording.noBreakdown).font(.system(size: 12, weight: .semibold))
                Text(Wording.noBreakdownHelp)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
            if session.costUSD != nil || totals[row.id] != nil { figures }
        }
    }

    private var bar: some View {
        let total = max(1, shares.reduce(0) { $0 + $1.seconds })
        return GeometryReader { geometry in
            let room = geometry.size.width - CGFloat(max(0, shares.count - 1)) * 2
            HStack(spacing: 2) {
                ForEach(shares) { share in
                    Rectangle()
                        .fill(share.color)
                        .frame(width: max(2, room * CGFloat(share.seconds / total)))
                        .help("\(share.name) · \(WheelhouseInsightFormat.length(share.seconds))")
                }
            }
        }
        .frame(height: 16)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .accessibilityHidden(true)
    }

    private var figures: some View {
        HStack(alignment: .top, spacing: 28) {
            figure(session.requests.map(WheelhouseInsightFormat.count), Wording.modelRequests)
            figure(session.inputTokens.map(WheelhouseInsightFormat.count), Wording.tokensIn)
            figure(session.outputTokens.map(WheelhouseInsightFormat.count), Wording.tokensOut)
            figure(
                WheelhouseInsightFormat.cost(session.costUSD, withStarted: totals[row.id]),
                totals[row.id] == nil ? Wording.cost : Wording.costWithStarted)
        }
    }

    @ViewBuilder
    private func figure(_ value: String?, _ label: String) -> some View {
        if let value {
            VStack(alignment: .leading, spacing: 1) {
                Text(value).font(.system(size: 16, weight: .semibold)).monospacedDigit()
                Text(label).font(.system(size: 11)).foregroundColor(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: What happened

    private var happened: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(Wording.whatHappened).font(.system(size: 13, weight: .semibold))
            if entries == nil && !failed {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(Wording.reading)
                }
                .font(.system(size: 12))
                .foregroundColor(.secondary)
            } else if entries?.isEmpty == true {
                Text(Wording.nothingFound)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
            let days = Self.days(of: entries ?? [])
            ForEach(days, id: \.day) { day, entries in
                // The heading has the day of a session that kept to one.
                if days.count > 1 {
                    Text(day.formatted(.dateTime.weekday(.wide).day().month()))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.secondary)
                        .padding(.top, 4)
                }
                ForEach(entries) { line($0) }
            }
        }
    }

    /// `entries` by the day they happened, in order.
    static func days(
        of entries: [YnrTimelineEntry], calendar: Calendar = .current
    ) -> [(day: Date, entries: [YnrTimelineEntry])] {
        Dictionary(grouping: entries) { calendar.startOfDay(for: $0.time) }
            .map { ($0.key, $0.value) }
            .sorted { $0.0 < $1.0 }
    }

    private func line(_ entry: YnrTimelineEntry) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(entry.time.formatted(date: .omitted, time: .shortened))
                .monospacedDigit()
                .foregroundColor(.secondary)
                .frame(width: 64, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                if let child = startedRow(entry) {
                    startedLine(entry, child)
                } else if entry.calls.isEmpty {
                    Text(title(entry.event))
                } else {
                    Button {
                        openLines.formSymmetricDifference([entry.id])
                    } label: {
                        HStack(spacing: 4) {
                            Text(title(entry.event))
                            Image(systemName: openLines.contains(entry.id) ? "chevron.down" : "chevron.right")
                                .font(.system(size: 9))
                                .foregroundColor(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if let more = detail(entry.event) {
                    Text([more, cost(of: entry.calls)].compactMap { $0 }.joined(separator: " · "))
                        .foregroundColor(.secondary)
                }
                if openLines.contains(entry.id) { calls(entry.calls) }
            }
        }
        .font(.system(size: 12))
    }

    private func page(of row: WheelhouseActivity.Row) -> WheelhouseSeatPage {
        WheelhouseSeatPage(
            root: row.wheelhouse.root, command: row.seat.command, tab: .activity, session: row.id,
            sessionStart: row.session.startedAt)
    }

    private func startedRow(_ entry: YnrTimelineEntry) -> WheelhouseActivity.Row? {
        guard let id = entry.startedSession else { return nil }
        return others.first { $0.id == id }
    }

    /// The session this one started: how it went, and the way to it.
    @ViewBuilder
    private func startedLine(_ entry: YnrTimelineEntry, _ child: WheelhouseActivity.Row) -> some View {
        Button {
            stage.follow(from: page(of: row), to: page(of: child))
        } label: {
            HStack(spacing: 4) {
                Text(title(entry.event))
                Image(systemName: "arrow.up.right").font(.system(size: 9))
            }
            .foregroundColor(.accentColor)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        HStack(spacing: 8) {
            WheelhouseSessionStateLabel(state: child.state)
            Text(WheelhouseInsightFormat.length(child.session.duration(state: child.state, now: now)))
            if let cost = WheelhouseInsightFormat.cost(child.session.costUSD, withStarted: totals[child.id]) {
                Text(cost)
            }
        }
        .monospacedDigit()
        .foregroundColor(.secondary)
    }

    /// What the requests behind a run of calls cost, when ynr says.
    private func cost(of calls: [YnrTimelineEntry.Call]) -> String? {
        let used = calls.compactMap(\.usage)
        return used.isEmpty ? nil : WheelhouseInsightFormat.cost(used.reduce(0) { $0 + $1.costUSD })
    }

    private func calls(_ calls: [YnrTimelineEntry.Call]) -> some View {
        let hasUsage = calls.contains { $0.usage != nil }
        return Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 3) {
            if hasUsage {
                GridRow {
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    Text(Wording.tokensIn).gridColumnAlignment(.trailing)
                    Text(Wording.tokensOut).gridColumnAlignment(.trailing)
                    Text(Wording.cost).gridColumnAlignment(.trailing)
                }
                .foregroundColor(.secondary)
            }
            ForEach(Array(calls.enumerated()), id: \.offset) { _, call in
                GridRow {
                    Text(call.time.formatted(date: .omitted, time: .standard))
                        .foregroundColor(.secondary)
                    Text(call.name).textSelection(.enabled)
                    Text(Self.callLength(call.seconds))
                        .gridColumnAlignment(.trailing)
                    if hasUsage {
                        Text(call.usage.map { WheelhouseInsightFormat.count($0.inputTokens) } ?? "")
                        Text(call.usage.map { WheelhouseInsightFormat.count($0.outputTokens) } ?? "")
                        Text(call.usage.map { WheelhouseInsightFormat.cost($0.costUSD) } ?? "")
                    }
                    if call.failed {
                        WheelhouseSessionStateLabel(state: .failed)
                    }
                }
            }
        }
        .monospacedDigit()
        .padding(.top, 2)
    }

    /// A call is often under a second, which a session's lengths round away.
    static func callLength(_ seconds: Double) -> String {
        guard seconds < 10 else { return WheelhouseInsightFormat.length(seconds) }
        return Duration.seconds(seconds)
            .formatted(.units(allowed: [.seconds], width: .narrow, fractionalPart: .show(length: 1)))
    }

    private func title(_ event: YnrTimelineEntry.Event) -> String {
        switch event {
        case .started: return Wording.sessionStarted
        case .finished: return Wording.sessionFinished
        case .startedSeat(let command): return Wording.startedSeat(name(ofSeat: command))
        case .skill(let skill): return Wording.usedSkill(skill)
        case .tookItem(let item): return Wording.tookItem(item)
        case .releasedItem(let item): return Wording.releasedItem(item)
        case .closedItem(let item): return Wording.closedItem(item)
        case .tools(let counts, _): return "\(Wording.tools): \(counts.reduce(0) { $0 + $1.count })"
        case .waited(let tool, let seconds): return Wording.waited(tool, WheelhouseInsightFormat.length(seconds))
        }
    }

    private func detail(_ event: YnrTimelineEntry.Event) -> String? {
        guard case .tools(let counts, let failed) = event else { return nil }
        let used = counts.map { "\($0.name) \($0.count)" }.joined(separator: ", ")
        return failed > 0 ? "\(used). \(Wording.toolsFailed(failed))" : used
    }
}
