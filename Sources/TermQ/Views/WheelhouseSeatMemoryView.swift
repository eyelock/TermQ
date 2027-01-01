import SwiftUI
import TermQShared

/// What a seat remembers, read from ynm: every memory of its own, or what is
/// loaded when a session of the seat starts. To look at, not to change.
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
    private var query: String { state.wrappedValue.query }
    private var picked: String? { state.wrappedValue.picked }

    /// The block size on show: the one picked under "At start", else the one
    /// the seat's sessions get.
    private func size(_ snapshot: SeatMemorySnapshot) -> SeatMemorySize {
        let picked = state.wrappedValue.startOnly ? state.wrappedValue.size : nil
        return picked ?? snapshot.knownStart?.sizeInUse ?? .large
    }

    var body: some View {
        Group {
            if let snapshot = insight.memories[key] {
                if hasNothingToShow(snapshot) {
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

    /// No memories of its own, none loaded and nothing wrong.
    private func hasNothingToShow(_ snapshot: SeatMemorySnapshot) -> Bool {
        guard snapshot.memories.isEmpty, snapshot.hookFaults.isEmpty, let start = snapshot.knownStart else {
            return false
        }
        return start.blocks.values.allSatisfy { $0.included.isEmpty }
    }

    private func page(_ snapshot: SeatMemorySnapshot) -> some View {
        // Without an answer from ynm there are no sizes to pick between.
        let startSize = state.wrappedValue.startOnly && snapshot.knownStart != nil ? size(snapshot) : nil
        // A type picked elsewhere, with none here, would leave nothing to click.
        let present = snapshot.counts(startSize: startSize).map(\.kind)
        let kind = state.wrappedValue.kind.flatMap { present.contains($0) ? $0 : nil }
        let shown = snapshot.filtered(kind: kind, startSize: startSize, query: query)
        let current = shown.first { $0.id == picked } ?? shown.first
        return VStack(spacing: 0) {
            controls(snapshot)
            Divider()
            warnings(snapshot)
            if let startSize { blockFacts(snapshot, size: startSize) }
            HStack(spacing: 0) {
                kinds(snapshot, startSize: startSize, picked: kind).frame(width: 210)
                Divider()
                list(shown, current: current, snapshot: snapshot, startSize: startSize).frame(width: 330)
                Divider()
                if let current {
                    WheelhouseMemoryDetail(memory: current, atStart: atStart(current, snapshot: snapshot))
                } else {
                    Text(emptyListMessage(startSize: startSize, filtered: kind != nil || !query.isEmpty))
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }

    private func emptyListMessage(startSize: SeatMemorySize?, filtered: Bool) -> String {
        if filtered { return Wording.noMatches }
        return startSize == nil ? Wording.noMemories(seat.name) : Wording.nothingAtStart
    }

    private func atStart(_ memory: SeatMemory, snapshot: SeatMemorySnapshot) -> String? {
        guard snapshot.knownStart != nil else { return nil }
        guard snapshot.isLoaded(memory, at: size(snapshot)) else { return Wording.notLoaded }
        return memory.isPinned ? Wording.loadedPinned : Wording.loaded
    }

    // MARK: What is wrong, and the block

    @ViewBuilder
    private func warnings(_ snapshot: SeatMemorySnapshot) -> some View {
        // About what the seat's sessions get, whatever size is on show.
        let faults = snapshot.faults(at: snapshot.knownStart?.sizeInUse ?? .large)
        let lines = faults.map { Wording.fault($0, seat: seat.name) } + [unreadable(snapshot.start)].compactMap { $0 }
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(lines, id: \.self) { line in
                    Label(line, systemImage: "exclamationmark.triangle.fill")
                        .symbolRenderingMode(.multicolor)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .font(.system(size: 12))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.orange.opacity(0.12))
            Divider()
        }
    }

    /// Why what the seat starts with can't be shown.
    private func unreadable(_ start: SeatStartReading) -> String? {
        switch start {
        case .known: return nil
        case .noHook: return Wording.startNoHook
        case .needsShell: return Wording.startNeedsShell
        case .needsNewerYnm: return Wording.startNeedsNewerYnm
        case .failed: return Wording.startFailed
        }
    }

    @ViewBuilder
    private func blockFacts(_ snapshot: SeatMemorySnapshot, size: SeatMemorySize) -> some View {
        if let block = snapshot.knownStart?.blocks[size] {
            let unread = snapshot.unread(at: size)
            let facts = [
                Wording.charactersUsed(block.characters, of: size.limit * block.parts),
                block.leftOut.map(Wording.leftOut),
                unread > 0 ? Wording.unread(unread) : nil,
            ]
            Text(facts.compactMap { $0 }.joined(separator: " · "))
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundColor(.secondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
            Divider()
        }
    }

    // MARK: Controls

    private func controls(_ snapshot: SeatMemorySnapshot) -> some View {
        HStack(spacing: 12) {
            Text(Wording.remembers(seat.name))
                .font(.system(size: 13, weight: .semibold))
            if snapshot.knownStart != nil {
                Picker(Wording.remembers(seat.name), selection: state.startOnly) {
                    Text(Wording.everything).tag(false)
                    Text(Wording.atStartView).tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .fixedSize()
                if state.wrappedValue.startOnly { sizePicker(snapshot) }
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

    private func sizePicker(_ snapshot: SeatMemorySnapshot) -> some View {
        Picker(
            Wording.blockSize,
            selection: Binding(get: { size(snapshot) }, set: { state.wrappedValue.size = $0 })
        ) {
            ForEach(SeatMemorySize.allCases) { option in
                let name = Wording.size(option)
                Text(option == snapshot.knownStart?.sizeInUse ? Wording.sizeInUse(name) : name).tag(option)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.small)
        .fixedSize()
    }

    // MARK: Types

    private func kinds(
        _ snapshot: SeatMemorySnapshot, startSize: SeatMemorySize?, picked: SeatMemoryKind?
    ) -> some View {
        let counts = snapshot.counts(startSize: startSize)
        return ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                kindRow(
                    nil, name: Wording.allTypes, purpose: nil, count: counts.reduce(0) { $0 + $1.count },
                    isPicked: picked == nil)
                ForEach(counts, id: \.kind) { entry in
                    kindRow(
                        entry.kind, name: Wording.kind(entry.kind), purpose: Wording.kindPurpose(entry.kind),
                        count: entry.count, isPicked: picked == entry.kind)
                }
            }
            .padding(8)
        }
    }

    private func kindRow(
        _ value: SeatMemoryKind?, name: String, purpose: String?, count: Int, isPicked: Bool
    ) -> some View {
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
            .background(RoundedRectangle(cornerRadius: 5).fill(isPicked ? Color.accentColor.opacity(0.2) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }

    // MARK: List

    /// What is in the block comes in groups, by whose it is.
    private func list(
        _ memories: [SeatMemory], current: SeatMemory?, snapshot: SeatMemorySnapshot, startSize: SeatMemorySize?
    ) -> some View {
        let groups: [(owner: SeatMemoryNames.Owner?, memories: [SeatMemory])] =
            startSize == nil
            ? [(nil, memories)]
            : SeatMemoryNames.Owner.allCases.map { owner in
                (owner, memories.filter { snapshot.owner(of: $0) == owner })
            }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(groups, id: \.owner) { group in
                    if let owner = group.owner, !group.memories.isEmpty {
                        Text(Wording.group(owner, seat: seat.name, count: group.memories.count))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(owner == .otherSeat ? .orange : .secondary)
                            .padding(.horizontal, 8)
                            .padding(.top, 8)
                    }
                    ForEach(group.memories) { memory in
                        row(
                            memory, isPicked: memory.id == current?.id,
                            otherSeat: snapshot.owner(of: memory) == .otherSeat ? memory.namespace : nil)
                    }
                }
            }
            .padding(8)
        }
    }

    private func row(_ memory: SeatMemory, isPicked: Bool, otherSeat: String?) -> some View {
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
                        [
                            otherSeat, Wording.kind(memory.kind),
                            memory.updatedAt?.formatted(date: .abbreviated, time: .omitted),
                        ]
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
    /// Whether the seat starts with it, when that is known.
    var atStart: String?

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
            if let atStart { fact(Wording.atStart, atStart) }
        }
        .font(.system(size: 12))
    }

    private func day(_ date: Date) -> String { date.formatted(date: .long, time: .shortened) }

    private func fact(_ name: String, _ value: String) -> some View {
        GridRow {
            Text(name).foregroundColor(.secondary)
            Text(value).textSelection(.enabled)
        }
    }
}
