import AppKit
import SwiftUI

/// Sidebar content for the Factories tab: every factory in the added
/// repositories with its lanes. Clicking one opens its details.
struct FactoriesSidebarTab: View {
    @ObservedObject var worktreeViewModel: WorktreeSidebarViewModel
    @ObservedObject var store: FactoryStore = .shared
    @State private var collapsed: Set<String> = []

    private var repositories: [FactoryStore.Repository] {
        worktreeViewModel.repositories.map { .init(name: $0.name, path: $0.path, worktreeFolder: $0.worktreeBasePath) }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if store.groups.isEmpty && store.isLoading {
                ProgressView(Strings.Factories.loading)
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if store.groups.isEmpty {
                emptyState
            } else {
                list
            }
        }
        .task(id: repositories) { await store.refresh(repositories: repositories) }
        .onReceive(
            NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
        ) { _ in
            Task { await store.refresh(repositories: repositories) }
        }
    }

    private var header: some View {
        HStack {
            Text(Strings.Settings.Ynf.tabFactories)
                .font(.headline)
            Spacer()
            if store.isLoading {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel(Strings.Factories.loading)
            } else {
                Button {
                    Task { await store.refresh(repositories: repositories) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .imageScale(.medium)
                }
                .buttonStyle(.plain)
                .help(Strings.Factories.refreshHelp)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: SidebarTab.factories.icon)
                .font(.system(size: 28))
                .foregroundColor(.secondary)
            Text(Strings.Factories.empty)
                .font(.headline)
                .multilineTextAlignment(.center)
            Text(Strings.Factories.emptyHint)
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var list: some View {
        List(selection: $store.selection) {
            ForEach(store.groups) { group in
                DisclosureGroup(isExpanded: expanded(group.id)) {
                    ForEach(group.factories) { factory in rows(factory) }
                } label: {
                    Label(group.repository.name, systemImage: SidebarTab.factories.icon)
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundColor(.secondary)
                        .textCase(.uppercase)
                        .help(group.repository.path)
                        .contextMenu { WheelhousePathMenuItems(path: group.repository.path) }
                }
            }
        }
        .listStyle(.sidebar)
    }

    @ViewBuilder
    private func rows(_ factory: Factory) -> some View {
        FactoryRow(
            factory: factory, showsLanes: expanded(factory.id), others: store.versions(of: factory).count - 1
        )
        .opacity(factory.isScratch ? 0.55 : 1)
        .tag(FactoryStore.Selection(factory: factory.id))
        .contextMenu { WheelhousePathMenuItems(path: factory.path) }
        if !collapsed.contains(factory.id) {
            // Identified by what selecting it selects: two factories can have
            // lanes of the same name, and the list must not take them for one.
            ForEach(factory.laneRows, id: \.selection) { row in
                FactoryLaneRow(lane: row.lane)
                    .opacity(factory.isScratch ? 0.55 : 1)
                    .tag(row.selection)
                    .contextMenu { WheelhousePathMenuItems(path: factory.path) }
            }
        }
    }

    private func expanded(_ id: String) -> Binding<Bool> {
        Binding(
            get: { !collapsed.contains(id) },
            set: { if $0 { collapsed.remove(id) } else { collapsed.insert(id) } })
    }
}

/// A factory in the list, laid out like a harness: its name, what it is for,
/// and what it runs on.
struct FactoryRow: View {
    let factory: Factory
    @Binding var showsLanes: Bool
    /// How many other branches have a different version.
    let others: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(factory.displayName)
                    .font(.system(.body, weight: .medium))
                    .lineLimit(1)
                if !factory.issues.isEmpty {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 9))
                        .foregroundColor(.yellow)
                        .help(factory.issues.map(FactoryText.issue).joined(separator: "\n"))
                        .accessibilityLabel(factory.issues.map(FactoryText.issue).joined(separator: ". "))
                }
                Spacer()
                if !factory.lanes.isEmpty { lanesToggle }
            }
            if let description = factory.summary ?? factory.harness?.description, !description.isEmpty {
                Text(description)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }
            HStack(spacing: 6) {
                ForEach(factory.vendors, id: \.self) { badge($0, Color.purple.opacity(0.7), .white) }
                ForEach(factory.sources, id: \.self) { badge($0, Color.secondary.opacity(0.15), .primary) }
                if !factory.repos.isEmpty {
                    Text(verbatim: "→ " + factory.repos.map(FactoryText.shortRepo).joined(separator: ", "))
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .help(Strings.Factories.worksOn)
                }
            }
            if let branch = others > 0 ? factory.onBranch : factory.branch {
                HStack(spacing: 3) {
                    Image(systemName: "arrow.triangle.branch").font(.system(size: 9))
                    Text(branch).font(.system(size: 10)).lineLimit(1).truncationMode(.middle)
                    if others > 0 { Text(verbatim: "+\(others)").font(.system(size: 10)) }
                }
                .foregroundColor(.secondary)
                .help(factory.path)
            }
        }
        .padding(.vertical, 2)
    }

    /// The number of lanes; clicking it shows or hides them.
    private var lanesToggle: some View {
        Button {
            showsLanes.toggle()
        } label: {
            HStack(spacing: 3) {
                Text(verbatim: "\(factory.lanes.count)")
                Image(systemName: showsLanes ? "chevron.down" : "chevron.right").imageScale(.small)
            }
            .font(.caption)
            .foregroundColor(.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(Strings.Factories.lanes)
        .accessibilityLabel("\(Strings.Factories.lanes) \(factory.lanes.count)")
    }

    private func badge(_ text: String, _ background: Color, _ foreground: Color) -> some View {
        Text(verbatim: text)
            .font(.system(size: 10, weight: .medium))
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(background)
            .foregroundColor(foreground)
            .clipShape(Capsule())
    }
}

/// One lane under its factory: its name, whether it is on, and its search.
struct FactoryLaneRow: View {
    let lane: FactoryLane

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            FactoryLaneDot(enabled: lane.enabled)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(lane.name).font(.callout).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(lane.enabled ? Strings.Factories.laneOn : Strings.Factories.laneOff)
                        .foregroundColor(.secondary)
                }
                ForEach(Array(lane.intake.enumerated()), id: \.offset) { _, intake in
                    HStack(spacing: 4) {
                        Image(systemName: lane.adopts ? "arrow.triangle.pull" : "ticket").imageScale(.small)
                        Text(verbatim: [intake.shortQuery, intake.every].compactMap { $0 }.joined(separator: " · "))
                            .lineLimit(1)
                    }
                    .foregroundColor(.secondary)
                    .help(intake.query)
                }
            }
        }
        .font(.caption)
        .padding(.leading, 12)
        .accessibilityElement(children: .combine)
    }
}

/// Filled when the lane is on, hollow when it is off.
struct FactoryLaneDot: View {
    let enabled: Bool

    var body: some View {
        Image(systemName: enabled ? "circle.fill" : "circle")
            .font(.system(size: 7))
            .foregroundColor(enabled ? .green : .secondary)
            .accessibilityHidden(true)
    }
}

enum FactoryText {
    /// ynf's own message is in English, for the reasons TermQ has no text for.
    static func editFailure(_ failure: FactoryYnfReader.EditFailure) -> String {
        switch failure.reason {
        case "no_ynf": Strings.Factories.editNoYnf
        case "stale_file": Strings.Factories.editStale
        case "unsupported": Strings.Factories.editUnsupported
        default: failure.message
        }
    }

    static func issue(_ issue: FactoryIssue) -> String {
        switch issue {
        case .unreadable(let file): return Strings.Factories.unreadable(file)
        case .invalid(let file): return Strings.Factories.invalid(file)
        case .keyWithoutVendor(let lane): return Strings.Factories.keyWithoutVendor(lane)
        case .sameSearch(let lanes): return Strings.Factories.sameSearch(lanes.joined(separator: ", "))
        }
    }

    /// `github.com/owner/name` as `owner/name`; other hosts stay in full.
    static func shortRepo(_ repo: String) -> String {
        let host = "github.com/"
        return repo.hasPrefix(host) ? String(repo.dropFirst(host.count)) : repo
    }
}
