import AppKit
import SwiftUI

/// Everything a factory's files say, one block per lane. Read-only: the files
/// are edited in the repository.
struct FactoryDetailView: View {
    let factory: Factory
    /// The lane picked in the list, brought into view.
    let lane: String?
    let onDismiss: () -> Void
    /// Opens a terminal in the factory's folder running a lane.
    let onRun: (_ lane: String, _ command: String) -> Void
    let openTerminal: (_ directory: String, _ title: String) -> Void
    @ObservedObject var store: FactoryStore = .shared
    @State private var editing: FactoryLane?
    @State private var tab = FactoryDetailTab.lanes
    @State private var showsAllRuns = false

    /// How many tickets the Runs tab shows until asked for all of them.
    private static let runLimit = 20

    var body: some View {
        ScrollViewReader { proxy in
            content
                .onAppear {
                    tab = .opening(lane: lane, waiting: waiting.count)
                    showsAllRuns = false
                    show(lane, in: proxy)
                }
                .onChange(of: lane) { _, lane in show(lane, in: proxy) }
        }
        .id(factory.id)
        .sheet(item: $editing) { lane in
            FactoryLaneEditor(factory: factory, lane: lane.name, store: store) { editing = nil }
        }
    }

    private func show(_ lane: String?, in proxy: ScrollViewProxy) {
        guard let lane else { return }
        tab = .lanes
        // After the lanes are on screen.
        Task { @MainActor in withAnimation { proxy.scrollTo(lane, anchor: .top) } }
    }

    private var tickets: [FactoryRun] { factory.runs(in: store.runs(for: factory)) }
    private var waiting: [FactoryRun] { tickets.filter(\.canRetry) }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if let description = factory.summary ?? factory.harness?.description {
                    Text(description).foregroundColor(.secondary)
                }
                ForEach(factory.problems) { problem in problemView(problem) }
                ForEach(warnings, id: \.self) { issue in
                    Label(FactoryText.issue(issue), systemImage: "exclamationmark.triangle.fill")
                        .foregroundColor(.orange)
                }
                summary
                Divider()
                tabPicker
                if store.config(of: factory) == nil {
                    setUpOffer
                }
                if let failure = store.failure(for: factory) {
                    Label {
                        Text(verbatim: failure).textSelection(.enabled)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                    }
                    .font(.caption)
                    .foregroundColor(.orange)
                }
                switch tab {
                case .needsYou: needsYou
                case .runs: allRuns
                case .lanes: lanes
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    private var setUpOffer: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(Strings.Factories.noConfig).foregroundColor(.orange)
            Button(Strings.Factories.setUp) { Task { await store.setUp(factory) } }
                .disabled(store.isLoading)
            Text(Strings.Factories.setUpHint).font(.caption).foregroundColor(.secondary)
            if let failure = store.setUpFailure, failure.factory == factory.id {
                Text(verbatim: failure.message).font(.caption).foregroundColor(.orange).textSelection(.enabled)
            }
        }
    }

    private func ticketList(_ runs: [FactoryRun]) -> some View {
        FactoryRunList(
            runs: runs, store: store,
            editLane: factory.lanesFingerprint == nil
                ? nil : { name in editing = factory.lanes.first { $0.name == name } },
            openTerminal: openTerminal)
    }

    private var tabPicker: some View {
        Picker(factory.displayName, selection: $tab) {
            ForEach(FactoryDetailTab.allCases, id: \.self) { tab in
                Text(verbatim: title(of: tab)).tag(tab)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }

    private func title(of tab: FactoryDetailTab) -> String {
        switch tab {
        case .needsYou:
            waiting.isEmpty ? Strings.Factories.needsYou : "\(Strings.Factories.needsYou) (\(waiting.count))"
        case .runs: Strings.Factories.runs
        case .lanes: Strings.Factories.lanes
        }
    }

    @ViewBuilder
    private var needsYou: some View {
        if waiting.isEmpty {
            Text(Strings.Factories.needsYouNone).foregroundColor(.secondary)
        } else {
            Text(Strings.Factories.retryNote).font(.caption).foregroundColor(.secondary)
            ticketList(waiting)
        }
    }

    @ViewBuilder
    private var allRuns: some View {
        let runs = tickets
        if runs.isEmpty {
            Text(Strings.Factories.noRuns).foregroundColor(.secondary)
        } else {
            let shown = showsAllRuns ? runs : Array(runs.prefix(Self.runLimit))
            ticketList(shown)
            if shown.count < runs.count {
                HStack(spacing: 10) {
                    Text(Strings.Factories.runsShowing(shown.count, runs.count))
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Button(Strings.Factories.showAllRuns) { showsAllRuns = true }
                        .controlSize(.small)
                }
            }
        }
    }

    @ViewBuilder
    private var lanes: some View {
        if factory.lanesFingerprint != nil {
            Text(Strings.Factories.lanesLocal).font(.caption).foregroundColor(.secondary)
        }
        if factory.lanes.isEmpty {
            Text(Strings.Factories.noLanes).foregroundColor(.secondary)
        }
        ForEach(factory.lanes) { lane in
            FactoryLaneView(
                factory: factory, lane: lane, isSelected: lane.name == self.lane,
                saving: store.saving,
                runs: factory.runs(of: lane, in: store.runs(for: factory)),
                store: store,
                onRun: factory.repos.isEmpty || factory.lanesFingerprint == nil || store.config(of: factory) == nil
                    ? nil : { command in onRun(lane.name, command) },
                edit: { editing = lane },
                setEnabled: { enabled in
                    Task { await store.setEnabled(enabled, lane: lane.name, in: factory) }
                }
            )
            .id(lane.name)
        }
    }

    /// The issues not already shown in full as a problem.
    private var warnings: [FactoryIssue] {
        factory.issues.filter {
            switch $0 {
            case .unreadable, .invalid: false
            case .keyWithoutVendor, .sameSearch: true
            }
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: SidebarTab.factories.icon)
                .font(.title2)
                .foregroundColor(.secondary)
            Text(factory.displayName).font(.title).fontWeight(.bold)
            Spacer()
            Button {
                Task { await store.reload() }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .help(Strings.Factories.refreshHelp)
            .accessibilityLabel(Strings.Factories.refreshHelp)
            .disabled(store.isLoading)
            Button {
                NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: factory.configPath)
            } label: {
                Label(Strings.Harnesses.revealInFinder, systemImage: "folder")
            }
            Button(action: onDismiss) {
                Image(systemName: "xmark")
            }
            .buttonStyle(.plain)
            .foregroundColor(.secondary)
            .keyboardShortcut(.cancelAction)
            .help(Strings.Harnesses.closeDetail)
            .accessibilityLabel(Strings.Harnesses.closeDetail)
        }
    }

    private var summary: some View {
        FactoryFields {
            FactoryField(Strings.Factories.worksOn, factory.repos.map(FactoryText.shortRepo))
            FactoryField(Strings.RemotePRs.runHarnessLabel, factory.harnessNames)
            branchRow
            FactoryField(Strings.Factories.ynfConfig, [store.config(of: factory)?.file], monospaced: true)
            FactoryField(Strings.Harnesses.detailPath, [factory.path], monospaced: true)
        }
    }

    /// The branch being looked at, with the others to pick from.
    @ViewBuilder
    private var branchRow: some View {
        let versions = store.versions(of: factory)
        if versions.count < 2 {
            FactoryField(Strings.Sidebar.checkoutBranchLabel, [factory.onBranch])
        } else {
            GridRow {
                Text(Strings.Sidebar.checkoutBranchLabel)
                    .foregroundColor(.secondary)
                    .frame(width: 170, alignment: .trailing)
                Picker(
                    Strings.Sidebar.checkoutBranchLabel,
                    selection: Binding(
                        get: { factory.id },
                        set: { id in versions.first { $0.id == id }.map(store.show) })
                ) {
                    ForEach(versions) { version in
                        Text(verbatim: branchTitle(version)).tag(version.id)
                    }
                }
                .labelsHidden()
                .fixedSize()
            }
        }
    }

    private func branchTitle(_ version: Factory) -> String {
        var notes: [String] = []
        if store.isRunByYnf(version) { notes.append(Strings.Factories.ynfRunsThis) }
        if version.isScratch { notes.append(Strings.Factories.scratchCopy) }
        let branch = version.onBranch ?? version.path
        return notes.isEmpty ? branch : "\(branch) (\(notes.joined(separator: ", ")))"
    }

    private func problemView(_ problem: FactoryProblem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(
                FactoryText.issue(
                    problem.isInvalid ? .invalid(file: problem.file) : .unreadable(file: problem.file)),
                systemImage: "exclamationmark.triangle.fill"
            )
            .fontWeight(.medium)
            .foregroundColor(.orange)
            Text(verbatim: problem.reason)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
    }
}

/// One lane, in the order work moves through it.
private struct FactoryLaneView: View {
    let factory: Factory
    let lane: FactoryLane
    let isSelected: Bool
    let saving: FactoryStore.Saving?
    let runs: [FactoryRun]
    let store: FactoryStore
    let onRun: ((String) -> Void)?
    let edit: () -> Void
    let setEnabled: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                FactoryLaneDot(enabled: shownEnabled)
                Text(lane.name).font(.headline)
                if factory.lanesFingerprint == nil {
                    Text(state).font(.caption).foregroundColor(.secondary)
                } else {
                    Toggle(isOn: Binding(get: { shownEnabled }, set: { setEnabled($0) })) {
                        Text(state).font(.caption).foregroundColor(.secondary)
                    }
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .disabled(saving != nil)
                    .accessibilityLabel("\(lane.name), \(state)")
                    Spacer()
                    Button(action: edit) {
                        Label(Strings.Factories.editLane, systemImage: "pencil")
                    }
                    .disabled(saving != nil)
                }
            }
            if lane.isOverride {
                Text(Strings.Factories.override).font(.caption).foregroundColor(.secondary)
            }
            group(Strings.Factories.picksUp, lane.adopts ? "arrow.triangle.pull" : "ticket") {
                FactoryField(
                    lane.adopts ? Strings.Factories.existingPullRequests : Strings.Factories.tickets,
                    lane.intake.map(intakeLine), monospaced: true)
            }
            group(Strings.Factories.doesTheWork, "puzzlepiece.extension") {
                if lane.usesYnh {
                    FactoryField(Strings.RemotePRs.runHarnessLabel, [factory.harnessName(of: lane)])
                    FactoryField(Strings.RemotePRs.runVendorLabel, [vendorText])
                }
                FactoryField(Strings.Factories.model, [lane.model])
                FactoryField(Strings.Factories.effort, [lane.effort])
                FactoryField(Strings.Factories.allowedVendors, lane.allowedVendors)
                FactoryField(Strings.RemotePRs.runFocusLabel, [lane.focus])
                FactoryField(Strings.RemotePRs.runProfileLabel, [lane.profile])
                FactoryField(
                    Strings.Factories.runsIn, [[lane.executor, lane.image].compactMap { $0 }.joined(separator: " · ")])
                FactoryField(Strings.Factories.environment, lane.env, monospaced: true)
                FactoryField(
                    Strings.Factories.network,
                    lane.allowedHosts.isEmpty
                        ? [lane.usesYnh ? Strings.Factories.networkModelOnly : nil] : lane.allowedHosts)
            }
            group(Strings.Factories.limits, "gauge.with.dots.needle.33percent") {
                FactoryField(Strings.Factories.budgets, lane.budgets, monospaced: true)
                FactoryField(Strings.Factories.attempts, ["\(lane.attempts)"])
                FactoryField(Strings.Factories.openProposals, [lane.maxOpenProposals.map { "\($0)" }])
                FactoryField(Strings.Factories.allowedPaths, lane.allowedPaths, monospaced: true)
                FactoryField(Strings.Factories.protectedPaths, lane.protectedPaths, monospaced: true)
            }
            group(Strings.Factories.happensNext, "arrow.turn.down.right") {
                FactoryField(
                    Strings.Factories.outcomes, lane.outcomes.map { "\($0.name) → \($0.reaction)" }, monospaced: true)
                if !lane.adopts {
                    FactoryField(
                        Strings.Factories.pullRequests, [lane.draft ? Strings.Actions.draft : Strings.Factories.ready])
                }
                FactoryField(Strings.Factories.labels, lane.labels.map(labelLine), monospaced: true)
            }
            // Where there is a ynf to run it.
            if factory.lanesFingerprint != nil, store.config(of: factory) != nil {
                VStack(alignment: .leading, spacing: 8) {
                    Divider()
                    Label(Strings.Factories.runs, systemImage: "play.circle")
                        .font(.subheadline).fontWeight(.semibold)
                    FactoryRunControls(
                        lane: lane, runs: runs, store: store, onRun: onRun, config: store.config(of: factory)?.file)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(isSelected ? Color.accentColor : Color.secondary.opacity(0.2)))
    }

    /// The value being saved, until the file has been read again.
    private var shownEnabled: Bool {
        if let saving, saving.factory == factory.id, saving.lane == lane.name { return saving.enabled }
        return lane.enabled
    }

    private var state: String {
        shownEnabled ? Strings.Factories.laneOn : Strings.Factories.laneOff
    }

    /// What the lane says, else what ynf starts without one.

    /// An override leaves it to the lane it overrides.
    private var vendorText: String? {
        lane.vendor ?? (lane.isOverride ? nil : Strings.Factories.vendorDefault(Factory.ynfDefaultVendor))
    }

    private func group<Fields: View>(
        _ title: String, _ icon: String, @ViewBuilder fields: () -> Fields
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            Label(title, systemImage: icon).font(.subheadline).fontWeight(.semibold)
            FactoryFields(content: fields)
        }
    }

    private func intakeLine(_ intake: FactoryLane.Intake) -> String {
        [
            intake.query.isEmpty ? intake.source.rawValue : "\(intake.source.rawValue): \(intake.query)",
            intake.every.map(Strings.Factories.every),
        ]
        .compactMap { $0 }.joined(separator: "\n")
    }

    private func labelLine(_ change: FactoryLane.LabelChange) -> String {
        let marks = change.add.map { "+\($0)" } + change.remove.map { "−\($0)" }
        return "\(change.event)  \(marks.joined(separator: "  "))"
    }
}

/// Label and value rows with the labels lined up.
private struct FactoryFields<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 14, verticalSpacing: 7) { content }
    }
}

/// One row, with a line per value. Nothing is shown without a value.
private struct FactoryField: View {
    let label: String
    let values: [String]
    let monospaced: Bool

    init(_ label: String, _ values: [String?], monospaced: Bool = false) {
        self.label = label
        self.values = values.compactMap { $0 }
        self.monospaced = monospaced
    }

    var body: some View {
        if !values.isEmpty {
            GridRow {
                Text(label)
                    .foregroundColor(.secondary)
                    .frame(width: 170, alignment: .trailing)
                    .multilineTextAlignment(.trailing)
                Text(verbatim: values.joined(separator: "\n"))
                    .font(monospaced ? .system(.callout, design: .monospaced) : .body)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
