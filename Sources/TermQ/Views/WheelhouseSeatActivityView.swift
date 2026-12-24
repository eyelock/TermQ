import SwiftUI
import TermQShared

/// One seat's sessions, and what happened in the one picked.
struct WheelhouseSeatActivityView: View {
    /// The seat's sessions, newest first.
    let rows: [WheelhouseActivity.Row]
    /// Every seat's sessions, to tell about one this seat started.
    let everySeats: [WheelhouseActivity.Row]
    let page: WheelhouseSeatPage
    let now: Date
    /// Asks the seat about a session that didn't finish.
    let ask: (WheelhouseActivity.Row) -> Void

    private typealias Wording = Strings.WheelhouseInsight
    @ObservedObject private var stage: WheelhouseStage = .shared
    @ObservedObject private var insight: WheelhouseInsightStore = .shared

    private var picked: WheelhouseActivity.Row? {
        Self.shownRow(page, in: rows)
    }

    /// The session picked, else the one still open, which is what the seat is
    /// doing now; else the newest.
    static func shownRow(_ page: WheelhouseSeatPage, in rows: [WheelhouseActivity.Row]) -> WheelhouseActivity.Row? {
        picked(page, in: rows) ?? rows.first { $0.state == .open } ?? rows.first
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
                        row: picked, others: everySeats, totals: WheelhouseActivity.costsWithStarted(everySeats),
                        // ynr has nothing yet for a session it hasn't recorded.
                        entries: picked.session.isRecorded ? insight.timelines[picked.id] : [],
                        failed: insight.timelineProblems.contains(picked.id), now: now, ask: { ask(picked) }
                    )
                    .id(picked.id)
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
