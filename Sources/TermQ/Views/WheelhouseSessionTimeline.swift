import SwiftUI
import TermQShared

/// One line per seat, with a bar for each of its sessions.
struct WheelhouseSessionTimeline: View {
    let seats: [WheelhouseActivity.SeatRows]
    let span: ClosedRange<Date>
    let now: Date
    let onPick: (WheelhouseActivity.Row) -> Void
    let onPickSeat: (WheelhouseActivity.SeatRows) -> Void
    /// Dragging across the chart asks for that stretch of time.
    let onZoom: (ClosedRange<Date>) -> Void

    /// Where the drag started and is now, across the whole view.
    @GestureState private var drag: (from: CGFloat, to: CGFloat)?
    @State private var width: CGFloat = 0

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
                            ForEach(visible(entry.rows).reversed()) { row in
                                bar(row, width: geometry.size.width)
                            }
                        }
                    }
                }
                .frame(height: Self.rowHeight)
            }
            axis
        }
        .contentShape(Rectangle())
        .background(
            GeometryReader { geometry in
                Color.clear
                    .onAppear { width = geometry.size.width }
                    .onChange(of: geometry.size.width) { _, new in width = new }
            }
        )
        .overlay(alignment: .topLeading) { selection }
        // Ahead of the bars, so a drag that starts on one still selects; a
        // click moves too little to count, and reaches the bar.
        .highPriorityGesture(
            DragGesture(minimumDistance: 6)
                .updating($drag) { value, state, _ in state = (value.startLocation.x, value.location.x) }
                .onEnded { value in
                    // Not an up-and-down drag, nor one over the names alone.
                    guard abs(value.translation.width) >= 6,
                        max(value.startLocation.x, value.location.x) > Self.chartStart
                    else { return }
                    let chart = width - Self.chartStart
                    guard chart > 0 else { return }
                    onZoom(
                        Self.zoomed(
                            span, from: (value.startLocation.x - Self.chartStart) / chart,
                            to: (value.location.x - Self.chartStart) / chart))
                }
        )
        .help(Strings.WheelhouseInsight.zoomHint)
    }

    private static var chartStart: CGFloat { nameWidth + 8 }

    /// The part of `span` between two fractions of it, in either order, and
    /// never less than a minute.
    static func zoomed(_ span: ClosedRange<Date>, from: CGFloat, to: CGFloat) -> ClosedRange<Date> {
        let length = span.upperBound.timeIntervalSince(span.lowerBound)
        let fractions = [from, to].map { Double(min(1, max(0, $0))) }.sorted()
        let shortest = min(60, length)
        var start = span.lowerBound.addingTimeInterval(length * fractions[0])
        let end = max(span.lowerBound.addingTimeInterval(length * fractions[1]), start.addingTimeInterval(shortest))
        let last = min(end, span.upperBound)
        start = min(start, last.addingTimeInterval(-shortest))
        return start...last
    }

    @ViewBuilder
    private var selection: some View {
        if let drag {
            let ends = [drag.from, drag.to].map { min(width, max(Self.chartStart, $0)) }.sorted()
            Rectangle()
                .fill(Color.accentColor.opacity(0.18))
                .frame(width: ends[1] - ends[0])
                .offset(x: ends[0])
                .allowsHitTesting(false)
        }
    }

    /// The sessions with any part inside the span.
    private func visible(_ rows: [WheelhouseActivity.Row]) -> [WheelhouseActivity.Row] {
        rows.filter {
            $0.session.startedAt <= span.upperBound
                && $0.session.effectiveEnd(state: $0.state, now: now) >= span.lowerBound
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
            ? (.day, max(1, Int((hours / 24 / 8).rounded(.up))))
            // Zoomed in to less than an hour.
            : hours < 1
                ? (.minute, [1, 2, 5, 10, 15].first { hours * 60 / Double($0) <= 8 } ?? 15)
                : (.hour, max(1, Int((hours / 8).rounded(.up))))
        // Minute ticks count from the hour, so they land on round times.
        let from = unit == .minute ? .hour : unit
        guard var tick = calendar.dateInterval(of: from, for: span.lowerBound)?.start else { return [] }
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
