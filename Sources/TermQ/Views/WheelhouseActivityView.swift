import SwiftUI
import TermQShared

/// What every seat in view has been doing: totals, what went wrong, the
/// latest sessions, and a timeline of them all.
struct WheelhouseActivityView: View {
    let model: WheelhouseActivity
    let wheelhouses: [Wheelhouse]
    let window: YnrWindow

    private typealias Wording = Strings.WheelhouseInsight
    @ObservedObject private var stage: WheelhouseStage = .shared
    @ObservedObject private var insight: WheelhouseInsightStore = .shared

    private static let pageSize = 25
    private static let notableCount = 6
    @State private var showsAllNotable = false

    var body: some View {
        if model.rows.isEmpty {
            ContentUnavailableView(
                Wording.noSessions, systemImage: WheelhouseMenuIcon.activity,
                description: Text(Wording.noSessionsMessage)
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    tiles
                    HStack(alignment: .top, spacing: 20) {
                        worthALook.frame(width: 280)
                        sessionList
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            sectionTitle(Wording.sessionsBySeat)
                            Spacer()
                            if insight.timelineZoom != nil {
                                Button(Wording.resetZoom) { insight.timelineZoom = nil }
                                    .controlSize(.small)
                            }
                            legend
                        }
                        WheelhouseSessionTimeline(
                            seats: model.bySeat(wheelhouses), span: insight.timelineZoom ?? model.span(window),
                            now: model.now, onPick: open, onPickSeat: open, onZoom: { insight.timelineZoom = $0 })
                    }
                }
                .padding(16)
            }
        }
    }

    private func open(_ entry: WheelhouseActivity.SeatRows) {
        guard let row = entry.rows.first else { return }
        stage.showSeat(WheelhouseSeatPage(root: row.wheelhouse.root, command: entry.seat.command, tab: .activity))
    }

    private func open(_ row: WheelhouseActivity.Row) {
        stage.showSeat(
            WheelhouseSeatPage(
                root: row.wheelhouse.root, command: row.seat.command, tab: .activity, session: row.session.id,
                sessionStart: row.session.startedAt))
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text).font(.system(size: 13, weight: .semibold))
    }

    // MARK: Totals

    private var tiles: some View {
        HStack(spacing: 12) {
            tile("\(model.summary.open)", Wording.openNow)
            tile("\(model.summary.sessions)", Wording.sessions)
            tile(WheelhouseInsightFormat.length(model.summary.time), Wording.sessionTime)
            if let cost = model.summary.costUSD {
                tile(
                    WheelhouseInsightFormat.cost(cost), Wording.cost,
                    note: Wording.costReported(model.seatsReportingCost, of: model.seatCount))
            } else {
                tile("–", Wording.cost, note: Wording.notReported)
                    .help(Wording.noBreakdownHelp)
            }
        }
    }

    private func tile(_ value: String, _ label: String, note: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 22, weight: .semibold))
                .monospacedDigit()
            Text(label)
                .font(.system(size: 12))
                .foregroundColor(.secondary)
            if let note {
                Text(note)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 66, alignment: .topLeading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
        .accessibilityElement(children: .combine)
    }

    // MARK: Worth a look

    private var worthALook: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle(Wording.worthALook)
            if model.notable.isEmpty {
                Text(Wording.nothingStandsOut)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
            ForEach(model.notable.prefix(showsAllNotable ? .max : Self.notableCount)) { item in
                notableRow(item)
            }
            if model.notable.count > Self.notableCount {
                Button(showsAllNotable ? Wording.showFewer : Wording.showAll(model.notable.count)) {
                    showsAllNotable.toggle()
                }
                .buttonStyle(.link)
                .font(.system(size: 12))
            }
        }
    }

    private func notableRow(_ item: WheelhouseActivity.Notable) -> some View {
        Button {
            open(item.latest)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.latest.seat.name).fontWeight(.semibold)
                    WheelhouseSessionStateLabel(state: item.latest.state)
                    if item.count > 1 {
                        Text("×\(item.count)")
                            .monospacedDigit()
                            .foregroundColor(.secondary)
                    }
                }
                .font(.system(size: 12))
                Text(Wording.latestAt(WheelhouseInsightFormat.moment(item.latest.session.startedAt, now: model.now)))
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Every session

    private var days: [Date] {
        Set(model.rows.map { Calendar.current.startOfDay(for: $0.session.startedAt) }).sorted(by: >)
    }

    private var sessionList: some View {
        let days = self.days
        // A day that has dropped out of the window shows every day.
        let day = insight.sessionList.day.flatMap { days.contains($0) ? $0 : nil }
        let rows =
            day.map { day in
                model.rows.filter { Calendar.current.isDate($0.session.startedAt, inSameDayAs: day) }
            } ?? model.rows
        let page = Self.page(insight.sessionList.page, of: rows.count, size: Self.pageSize)
        let totals = WheelhouseActivity.costsWithStarted(model.rows)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                sectionTitle(Wording.sessions)
                Spacer()
                Picker(Wording.allDays, selection: dayChoice(day)) {
                    Text(Wording.allDays).tag(Date?.none)
                    ForEach(days, id: \.self) { day in
                        Text(day.formatted(.dateTime.weekday(.wide).day().month())).tag(Date?.some(day))
                    }
                }
                .labelsHidden()
                .controlSize(.small)
                .fixedSize()
            }
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 7) {
                GridRow {
                    Text(Wording.started)
                    Text(Wording.seat)
                    Text(Wording.startedBy)
                    Text(Wording.result)
                    Text(Wording.length).gridColumnAlignment(.trailing)
                    Text(Wording.cost).gridColumnAlignment(.trailing)
                }
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                Divider()
                ForEach(rows[page.range]) { row in
                    sessionRow(row, total: totals[row.id])
                }
            }
            pager(page, of: rows.count)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func dayChoice(_ shown: Date?) -> Binding<Date?> {
        Binding(get: { shown }, set: { insight.sessionList = .init(day: $0) })
    }

    struct Page: Equatable {
        let number: Int
        let last: Int
        let range: Range<Int>
    }

    /// Page `wanted` of `count` rows, or the nearest there is.
    static func page(_ wanted: Int, of count: Int, size: Int) -> Page {
        let last = max(0, (count - 1) / size)
        let number = min(max(0, wanted), last)
        let start = min(number * size, count)
        return Page(number: number, last: last, range: start..<min(start + size, count))
    }

    private func pager(_ page: Page, of count: Int) -> some View {
        HStack(spacing: 10) {
            Spacer()
            Text(Wording.range(page.range.lowerBound + 1, page.range.upperBound, of: count))
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundColor(.secondary)
            Button {
                insight.sessionList.page = page.number - 1
            } label: {
                Image(systemName: "chevron.left")
            }
            .disabled(page.number == 0)
            .accessibilityLabel(Wording.back)
            Button {
                insight.sessionList.page = page.number + 1
            } label: {
                Image(systemName: "chevron.right")
            }
            .disabled(page.number == page.last)
            .accessibilityLabel(Wording.forward)
        }
        .buttonStyle(.borderless)
    }

    private func sessionRow(_ row: WheelhouseActivity.Row, total: Double?) -> some View {
        GridRow {
            Text(WheelhouseInsightFormat.moment(row.session.startedAt, now: model.now))
                .monospacedDigit()
            Button(row.seat.name) { open(row) }
                .buttonStyle(.link)
            Text(starter(of: row))
                .foregroundColor(row.session.startedBy == nil ? .secondary : .primary)
            WheelhouseSessionStateLabel(state: row.state)
            Text(
                WheelhouseInsightFormat.length(row.session.duration(state: row.state, now: model.now))
            )
            .monospacedDigit()
            let cost = WheelhouseInsightFormat.cost(row.session.costUSD, withStarted: total)
            Text(cost ?? "–")
                .monospacedDigit()
                .foregroundColor(cost == nil ? .secondary : .primary)
        }
        .font(.system(size: 12))
        .lineLimit(1)
    }

    private func starter(of row: WheelhouseActivity.Row) -> String {
        guard let command = row.session.startedBy else { return "–" }
        return row.wheelhouse.seats.first { $0.command == command }?.name ?? command
    }

    /// States that share a bar share a key.
    private func key(_ states: YnrSessionState...) -> some View {
        HStack(spacing: 5) {
            WheelhouseSessionBar(state: states[0]).frame(width: 14, height: 10)
            Text(states.map(Wording.state).joined(separator: ", "))
        }
    }

    private var legend: some View {
        HStack(spacing: 12) {
            key(.open)
            key(.ended, .stopped)
            key(.failed, .killed, .didNotStart)
            key(.noEndRecorded)
        }
        .font(.system(size: 11))
        .foregroundColor(.secondary)
    }
}
