import SwiftUI
import TermQShared

/// What a seat remembers, read from ynm: every memory, or only what ynm would
/// load when the seat starts. To look at, not to change.
struct WheelhouseSeatMemoryView: View {
    let wheelhouse: Wheelhouse
    let seat: WheelhouseSeat

    private typealias Wording = Strings.WheelhouseInsight
    @ObservedObject var insight: WheelhouseInsightStore = .shared
    /// Bumped to read again. The page's task reads, so a read ends with it.
    @State private var readsAsked = 0

    private var key: String { WheelhouseInsightStore.key(seat, in: wheelhouse) }

    /// Kept by the store, so it outlasts a switch to another tab.
    private var state: Binding<WheelhouseInsightStore.MemoryViewState> {
        Binding(
            get: { insight.memoryViews[key] ?? .init() },
            set: { insight.memoryViews[key] = $0 })
    }
    private var wantsStartOnly: Bool { state.wrappedValue.startOnly }
    private var kind: SeatMemoryKind? { state.wrappedValue.kind }
    private var query: String { state.wrappedValue.query }
    private var picked: String? { state.wrappedValue.picked }

    var body: some View {
        Group {
            if let snapshot = insight.memories[key] {
                if snapshot.memories.isEmpty {
                    ContentUnavailableView(
                        Wording.noMemories(seat.name), systemImage: WheelhouseMenuIcon.memory,
                        description: Text(Wording.noMemoriesMessage(seat.name)))
                } else {
                    page(snapshot)
                }
            } else if let problem = insight.memoryProblems[key] {
                WheelhouseInsightProblem(problem: problem, subject: .memory, onRetry: read)
            } else {
                ProgressView(Wording.reading).controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: readsAsked) { await insight.readMemory(of: seat, in: wheelhouse) }
    }

    private func read() { readsAsked += 1 }

    private func page(_ snapshot: SeatMemorySnapshot) -> some View {
        // Without an answer from ynm the choice isn't offered, so it can't hold.
        let startOnly = wantsStartOnly && snapshot.loadedAtStart != nil
        let shown = snapshot.filtered(kind: kind, startOnly: startOnly, query: query)
        let current = shown.first { $0.id == picked } ?? shown.first
        return VStack(spacing: 0) {
            controls(snapshot)
            Divider()
            HStack(spacing: 0) {
                kinds(snapshot, startOnly: startOnly).frame(width: 210)
                Divider()
                list(shown, current: current).frame(width: 330)
                Divider()
                if let current {
                    WheelhouseMemoryDetail(memory: current, snapshot: snapshot)
                } else {
                    Text(Wording.noMatches)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }

    // MARK: Controls

    private func controls(_ snapshot: SeatMemorySnapshot) -> some View {
        HStack(spacing: 12) {
            Text(Wording.remembers(seat.name))
                .font(.system(size: 13, weight: .semibold))
            if snapshot.loadedAtStart != nil {
                Picker(Wording.remembers(seat.name), selection: state.startOnly) {
                    Text(Wording.everything).tag(false)
                    Text(Wording.startsWith).tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .fixedSize()
            }
            Spacer(minLength: 8)
            if insight.isReadingMemory {
                ProgressView().controlSize(.small)
            } else if insight.memoryProblems[key] != nil {
                Label(Wording.memoryFailed, systemImage: "exclamationmark.triangle")
                    .font(.system(size: 11))
                    .foregroundColor(.orange)
            }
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

    // MARK: Types

    private func kinds(_ snapshot: SeatMemorySnapshot, startOnly: Bool) -> some View {
        let counts = snapshot.counts(startOnly: startOnly)
        return ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                kindRow(nil, name: Wording.allTypes, purpose: nil, count: counts.reduce(0) { $0 + $1.count })
                ForEach(counts, id: \.kind) { entry in
                    kindRow(
                        entry.kind, name: Wording.kind(entry.kind), purpose: Wording.kindPurpose(entry.kind),
                        count: entry.count)
                }
            }
            .padding(8)
        }
    }

    private func kindRow(_ value: SeatMemoryKind?, name: String, purpose: String?, count: Int) -> some View {
        Button {
            state.wrappedValue.kind = value
        } label: {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).font(.system(size: 12, weight: .medium))
                    if let purpose {
                        Text(purpose)
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 6)
                Text("\(count)")
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 5).fill(kind == value ? Color.accentColor.opacity(0.2) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(kind == value ? .isSelected : [])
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
                HStack(spacing: 6) {
                    if memory.isPinned {
                        Image(systemName: WheelhouseMenuIcon.pinned).font(.system(size: 9))
                    }
                    Text(
                        [Wording.kind(memory.kind), memory.updatedAt?.formatted(date: .abbreviated, time: .omitted)]
                            .compactMap { $0 }.joined(separator: " · "))
                }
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

/// One memory in full.
struct WheelhouseMemoryDetail: View {
    let memory: SeatMemory
    let snapshot: SeatMemorySnapshot

    private typealias Wording = Strings.WheelhouseInsight

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(memory.content)
                    .font(.system(size: 13))
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .frame(maxWidth: 680, alignment: .leading)
                if let recency = memory.recency { weight(recency) }
                facts
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .id(memory.id)
    }

    private func weight(_ recency: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(Wording.weightLeft).font(.system(size: 12, weight: .medium))
                Spacer()
                Text(recency.formatted(.percent.precision(.fractionLength(0))))
                    .font(.system(size: 12))
                    .monospacedDigit()
            }
            ProgressView(value: min(1, max(0, recency)))
            Text(Wording.weightLeftHelp)
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: 420)
        .accessibilityElement(children: .combine)
    }

    private var facts: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 6) {
            fact(Wording.type, Wording.kind(memory.kind))
            fact(Wording.importance, memory.importance.formatted(.percent.precision(.fractionLength(0))))
            if let created = memory.createdAt { fact(Wording.written, day(created)) }
            if memory.versions > 1 {
                if let updated = memory.updatedAt { fact(Wording.changed, day(updated)) }
                fact(Wording.versions, "\(memory.versions)")
            }
            if !memory.tags.isEmpty { fact(Wording.tags, memory.tags.joined(separator: ", ")) }
            if snapshot.loadedAtStart != nil { fact(Wording.atStart, atStart) }
        }
        .font(.system(size: 12))
    }

    private var atStart: String {
        guard snapshot.isLoadedAtStart(memory) else { return Wording.notLoaded }
        return memory.isPinned ? Wording.loadedPinned : Wording.loaded
    }

    private func day(_ date: Date) -> String { date.formatted(date: .long, time: .shortened) }

    private func fact(_ name: String, _ value: String) -> some View {
        GridRow {
            Text(name).foregroundColor(.secondary)
            Text(value).textSelection(.enabled)
        }
    }
}
