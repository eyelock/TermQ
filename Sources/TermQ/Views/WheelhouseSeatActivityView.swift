import SwiftUI
import TermQShared

/// One seat's sessions, and what happened in the one picked.
struct WheelhouseSeatActivityView: View {
    /// The seat's sessions, newest first.
    let rows: [WheelhouseActivity.Row]
    let page: WheelhouseSeatPage
    let now: Date

    private typealias Wording = Strings.WheelhouseInsight
    @ObservedObject private var stage: WheelhouseStage = .shared
    @ObservedObject private var insight: WheelhouseInsightStore = .shared

    private var picked: WheelhouseActivity.Row? {
        Self.picked(page, in: rows) ?? rows.first
    }

    static func picked(_ page: WheelhouseSeatPage, in rows: [WheelhouseActivity.Row]) -> WheelhouseActivity.Row? {
        if let row = rows.first(where: { $0.id == page.session }) { return row }
        guard page.session != nil, let start = page.sessionStart else { return nil }
        func gap(_ row: WheelhouseActivity.Row) -> TimeInterval { abs(row.session.startedAt.timeIntervalSince(start)) }
        return rows.min { gap($0) < gap($1) }.flatMap { gap($0) <= 60 ? $0 : nil }
    }

    private var days: [(day: Date, rows: [WheelhouseActivity.Row])] {
        Dictionary(grouping: rows) { Calendar.current.startOfDay(for: $0.session.startedAt) }
            .map { ($0.key, $0.value) }
            .sorted { $0.0 > $1.0 }
    }

    var body: some View {
        if rows.isEmpty {
            ContentUnavailableView(
                Wording.noSessions, systemImage: WheelhouseMenuIcon.activity,
                description: Text(Wording.noSessionsMessage)
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            HStack(spacing: 0) {
                sessionList.frame(width: 220)
                Divider()
                if let picked {
                    WheelhouseSessionDetail(
                        row: picked, entries: insight.timelines[picked.id] ?? [],
                        failed: insight.timelineProblems.contains(picked.id), now: now
                    )
                    .task(id: TimelineKey(session: picked.id, read: insight.current?.at)) {
                        await insight.readTimeline(of: picked.session)
                    }
                }
            }
        }
    }

    /// An open session's timeline is read again with each read of the list.
    private struct TimelineKey: Equatable {
        let session: String
        let read: Date?
    }

    private var sessionList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(days, id: \.day) { day, rows in
                    Text(day.formatted(.dateTime.weekday(.wide).day().month()))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.secondary)
                        .padding(.top, 10)
                        .padding(.horizontal, 8)
                    ForEach(rows) { sessionRow($0) }
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 10)
        }
    }

    private func sessionRow(_ row: WheelhouseActivity.Row) -> some View {
        let isPicked = row.id == picked?.id
        return Button {
            var next = page
            next.session = row.id
            next.sessionStart = row.session.startedAt
            stage.showSeat(next)
        } label: {
            HStack(spacing: 8) {
                Text(row.session.startedAt.formatted(date: .omitted, time: .shortened))
                    .monospacedDigit()
                WheelhouseSessionStateLabel(state: row.state)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(WheelhouseInsightFormat.length(row.session.duration(state: row.state, now: now)))
                    .monospacedDigit()
                    .foregroundColor(.secondary)
            }
            .font(.system(size: 12))
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 5).fill(isPicked ? Color.accentColor.opacity(0.2) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}

/// One session: how it went, where its time went, and what happened.
struct WheelhouseSessionDetail: View {
    let row: WheelhouseActivity.Row
    let entries: [YnrTimelineEntry]
    /// Whether the last read of what happened failed.
    let failed: Bool
    let now: Date

    private typealias Wording = Strings.WheelhouseInsight
    private var session: YnrSession { row.session }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                heading
                breakdown
                if !entries.isEmpty { happened }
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
                Text(WheelhouseInsightFormat.length(session.duration(state: row.state, now: now)))
                if session.item != nil {
                    Text(WheelhouseInsightFormat.moment(session.startedAt, now: now))
                }
                if let starter = session.startedBy {
                    Text("\(Wording.startedBy): \(name(ofSeat: starter))")
                }
                if let code = session.exitCode, code != 0 { Text(Wording.exitCode(code)) }
            }
            .font(.system(size: 12))
            .foregroundColor(.secondary)
        }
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
            if session.costUSD != nil { figures }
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
            figure(session.costUSD.map(WheelhouseInsightFormat.cost), Wording.cost)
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
            let days = Self.days(of: entries)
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
                Text(title(entry.event))
                if let more = detail(entry.event) {
                    Text(more).foregroundColor(.secondary)
                }
            }
        }
        .font(.system(size: 12))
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
