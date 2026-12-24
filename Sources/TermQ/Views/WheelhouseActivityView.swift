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

    private static let latestCount = 12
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
                        latest
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            sectionTitle(Wording.sessionsBySeat)
                            Spacer()
                            legend
                        }
                        WheelhouseSessionTimeline(
                            seats: model.bySeat(wheelhouses), span: model.span(window), now: model.now, onPick: open,
                            onPickSeat: open)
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

    // MARK: Latest

    private var latest: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle(Wording.latest)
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
                ForEach(model.rows.prefix(Self.latestCount)) { row in
                    latestRow(row)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func latestRow(_ row: WheelhouseActivity.Row) -> some View {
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
            Text(row.session.costUSD.map(WheelhouseInsightFormat.cost) ?? "–")
                .monospacedDigit()
                .foregroundColor(row.session.costUSD == nil ? .secondary : .primary)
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

/// One line per seat, with a bar for each of its sessions.
struct WheelhouseSessionTimeline: View {
    let seats: [WheelhouseActivity.SeatRows]
    let span: ClosedRange<Date>
    let now: Date
    let onPick: (WheelhouseActivity.Row) -> Void
    let onPickSeat: (WheelhouseActivity.SeatRows) -> Void

    private static let nameWidth: CGFloat = 110
    private static let rowHeight: CGFloat = 24
    private static let barHeight: CGFloat = 12
    /// A session of seconds is still there to see and click.
    private static let minimumBar: CGFloat = 4

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(seats.enumerated()), id: \.offset) { _, entry in
                HStack(spacing: 8) {
                    Button(entry.seat.name) { onPickSeat(entry) }
                        .buttonStyle(.link)
                        .font(.system(size: 12))
                        .lineLimit(1)
                        .frame(width: Self.nameWidth, alignment: .leading)
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            ticks(width: geometry.size.width)
                            // Oldest first, so the newest is on top.
                            ForEach(entry.rows.reversed()) { row in
                                bar(row, width: geometry.size.width)
                            }
                        }
                    }
                }
                .frame(height: Self.rowHeight)
            }
            axis
        }
    }

    private func x(_ date: Date, width: CGFloat) -> CGFloat {
        let length = span.upperBound.timeIntervalSince(span.lowerBound)
        guard length > 0 else { return 0 }
        return width * CGFloat(min(1, max(0, date.timeIntervalSince(span.lowerBound) / length)))
    }

    private func bar(_ row: WheelhouseActivity.Row, width: CGFloat) -> some View {
        let start = x(row.session.startedAt, width: width)
        let end = x(row.session.effectiveEnd(state: row.state, now: now), width: width)
        let length = max(Self.minimumBar, end - start)
        let summary = [
            row.seat.name, Strings.WheelhouseInsight.state(row.state),
            WheelhouseInsightFormat.moment(row.session.startedAt, now: now),
            WheelhouseInsightFormat.length(row.session.duration(state: row.state, now: now)),
        ].joined(separator: " · ")
        return Button {
            onPick(row)
        } label: {
            WheelhouseSessionBar(state: row.state)
                .frame(width: length, height: Self.barHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(summary)
        .accessibilityLabel(summary)
        .offset(x: min(start, width - length))
    }

    // MARK: Axis

    private var spansDays: Bool { span.upperBound.timeIntervalSince(span.lowerBound) > 36 * 3600 }

    /// Round times across the span, few enough to label.
    static func tickDates(in span: ClosedRange<Date>, calendar: Calendar = .current) -> [Date] {
        let hours = span.upperBound.timeIntervalSince(span.lowerBound) / 3600
        let (unit, step): (Calendar.Component, Int) =
            hours > 36
            ? (.day, max(1, Int((hours / 24 / 8).rounded(.up)))) : (.hour, max(1, Int((hours / 8).rounded(.up))))
        guard var tick = calendar.dateInterval(of: unit, for: span.lowerBound)?.start else { return [] }
        var ticks: [Date] = []
        while tick <= span.upperBound {
            if tick >= span.lowerBound { ticks.append(tick) }
            guard let next = calendar.date(byAdding: unit, value: step, to: tick) else { break }
            tick = next
        }
        return ticks
    }

    private func ticks(width: CGFloat) -> some View {
        ForEach(Self.tickDates(in: span), id: \.self) { date in
            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(width: 1)
                .offset(x: x(date, width: width))
        }
    }

    private var axis: some View {
        GeometryReader { geometry in
            ForEach(Self.tickDates(in: span), id: \.self) { date in
                let position = x(date, width: geometry.size.width)
                // The last label would run off the edge.
                if position < geometry.size.width - 34 {
                    Text(
                        spansDays
                            ? date.formatted(.dateTime.day().month(.abbreviated))
                            : date.formatted(.dateTime.hour().minute())
                    )
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
                    .monospacedDigit()
                    .fixedSize()
                    .offset(x: position)
                }
            }
        }
        .padding(.leading, Self.nameWidth + 8)
        .frame(height: 16)
        .accessibilityHidden(true)
    }
}
