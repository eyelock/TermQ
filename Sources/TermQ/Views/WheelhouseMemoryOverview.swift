import SwiftUI
import TermQShared

/// What every seat of a Wheelhouse remembers: a count for each seat, then all
/// their memories in one list to search.
struct WheelhouseMemoryOverview: View {
    let wheelhouse: Wheelhouse

    private typealias Wording = Strings.WheelhouseInsight
    @ObservedObject private var insight: WheelhouseInsightStore = .shared
    @ObservedObject private var stage: WheelhouseStage = .shared
    /// Bumped to read again. The page's task reads, so a read ends with it.
    @State private var readsAsked = 0

    /// Kept by the store, so it outlasts a switch to another tab.
    private var state: Binding<WheelhouseInsightStore.MemoryViewState> {
        Binding(
            get: { insight.memoryViews[wheelhouse.root] ?? .init() },
            set: { insight.memoryViews[wheelhouse.root] = $0 })
    }

    private struct SeatSummary: Identifiable {
        let seat: WheelhouseSeat
        let total: Int
        let counts: [SeatMemoryKind: Int]
        let latest: Date?
        var id: String { seat.command }
    }

    var body: some View {
        Group {
            if let memories = insight.wheelhouseMemories[wheelhouse.root] {
                if memories.isEmpty {
                    ContentUnavailableView(
                        Wording.noMemories(wheelhouse.title), systemImage: WheelhouseMenuIcon.memory,
                        description: Text(Wording.noMemoriesMessage(wheelhouse.title)))
                } else {
                    page(memories)
                }
            } else if let problem = insight.wheelhouseMemoryProblems[wheelhouse.root] {
                WheelhouseInsightProblem(problem: problem, subject: .wheelhouseMemory, onRetry: read)
            } else {
                ProgressView(Wording.reading).controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: readsAsked) { await insight.readMemory(of: wheelhouse) }
    }

    private func read() { readsAsked += 1 }

    private func seatName(of memory: SeatMemory) -> String {
        wheelhouse.seats.first { SeatMemoryReader.namespace(forSeat: $0.command) == memory.namespace }?.name
            ?? memory.namespace
    }

    private func page(_ memories: [SeatMemory]) -> some View {
        let shown = memories.filter { $0.matches(state.wrappedValue.query) }
        let current = shown.first { $0.id == state.wrappedValue.picked } ?? shown.first
        return VStack(spacing: 0) {
            controls(shown: shown.count, total: memories.count)
            Divider()
            summaries(memories)
            Divider()
            HStack(spacing: 0) {
                list(shown, current: current).frame(width: 420)
                Divider()
                if let current {
                    // What a seat starts with is read for one seat at a time.
                    WheelhouseMemoryDetail(
                        memory: current, snapshot: SeatMemorySnapshot(memories: [], loadedAtStart: nil))
                } else {
                    Text(Wording.noMatches)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }

    private func controls(shown: Int, total: Int) -> some View {
        HStack(spacing: 12) {
            Text(Wording.remembers(wheelhouse.title))
                .font(.system(size: 13, weight: .semibold))
            Spacer(minLength: 8)
            if insight.isReadingMemory {
                ProgressView().controlSize(.small)
            } else if insight.wheelhouseMemoryProblems[wheelhouse.root] != nil {
                Label(Wording.wheelhouseMemoryFailed, systemImage: "exclamationmark.triangle")
                    .font(.system(size: 11))
                    .foregroundColor(.orange)
            }
            Text(Wording.shownOf(shown, total))
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundColor(.secondary)
            Button(action: read) { Image(systemName: "arrow.clockwise") }
                .buttonStyle(.borderless)
                .disabled(insight.isReadingMemory)
                .help(Wording.readAgain)
                .accessibilityLabel(Wording.readAgain)
            TextField(Strings.Diagnostics.searchPlaceholder, text: state.query)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
                .frame(width: 180)
        }
        .padding(.horizontal, 14)
        .frame(height: 38)
    }

    // MARK: Seats

    private func summaries(_ memories: [SeatMemory]) -> some View {
        let bySeat = Dictionary(grouping: memories, by: \.namespace)
        let kinds = SeatMemorySnapshot(memories: memories, loadedAtStart: nil).counts().map(\.kind)
        let rows = wheelhouse.seats.map { seat in
            let own = bySeat[SeatMemoryReader.namespace(forSeat: seat.command)] ?? []
            return SeatSummary(
                seat: seat, total: own.count, counts: Dictionary(grouping: own, by: \.kind).mapValues(\.count),
                latest: own.compactMap { $0.updatedAt ?? $0.createdAt }.max())
        }
        return ScrollView([.horizontal, .vertical]) {
            Grid(alignment: .trailing, horizontalSpacing: 18, verticalSpacing: 5) {
                GridRow {
                    Text(Wording.seat).gridColumnAlignment(.leading)
                    Text(Wording.total)
                    ForEach(kinds, id: \.self) { Text(Wording.kind($0)) }
                    Text(Wording.latestChange).gridColumnAlignment(.leading)
                }
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                Divider()
                ForEach(rows) { row in
                    GridRow {
                        Button(row.seat.name) {
                            stage.showSeat(
                                WheelhouseSeatPage(root: wheelhouse.root, command: row.seat.command, tab: .memory))
                        }
                        .buttonStyle(.link)
                        Text("\(row.total)")
                        ForEach(kinds, id: \.self) { kind in
                            Text(row.counts[kind].map(String.init) ?? "–")
                        }
                        Text(row.latest.map { WheelhouseInsightFormat.moment($0) } ?? "–")
                    }
                    .font(.system(size: 12))
                    .monospacedDigit()
                }
            }
            .padding(12)
        }
        .frame(maxWidth: .infinity, maxHeight: 230, alignment: .leading)
    }

    // MARK: List

    private func list(_ memories: [SeatMemory], current: SeatMemory?) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(memories) { memory in
                    row(memory, isPicked: memory.id == current?.id)
                }
            }
            .padding(8)
        }
    }

    private func row(_ memory: SeatMemory, isPicked: Bool) -> some View {
        Button {
            state.wrappedValue.picked = memory.id
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(memory.title)
                    .font(.system(size: 12))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(
                    [
                        seatName(of: memory), Wording.kind(memory.kind),
                        memory.updatedAt?.formatted(date: .abbreviated, time: .omitted),
                    ]
                    .compactMap { $0 }.joined(separator: " · ")
                )
                .font(.system(size: 11))
                .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 5).fill(isPicked ? Color.accentColor.opacity(0.2) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}
