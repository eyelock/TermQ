import AppKit
import SwiftUI

/// Sidebar content for the Factories tab: every factory in the added
/// repositories with its lanes. Clicking one opens its details.
struct FactoriesSidebarTab: View {
    @ObservedObject var worktreeViewModel: WorktreeSidebarViewModel
    @ObservedObject var store: FactoryStore = .shared
    @State private var collapsed: Set<String> = []

    private var repositories: [FactoryStore.Repository] {
        worktreeViewModel.repositories.map { .init(name: $0.name, path: $0.path) }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if store.groups.isEmpty && !store.isLoading {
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
            Button {
                Task { await store.refresh(repositories: repositories) }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .imageScale(.medium)
            }
            .buttonStyle(.plain)
            .help(Strings.Factories.refreshHelp)
            .disabled(store.isLoading)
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
        List(selection: $store.selectedId) {
            ForEach(store.groups) { group in
                DisclosureGroup(isExpanded: expanded(group.id)) {
                    ForEach(group.factories) { factory in
                        FactoryRow(factory: factory)
                            .tag(factory.id)
                            .contextMenu {
                                Button {
                                    NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: factory.path)
                                } label: {
                                    Label(Strings.Harnesses.revealInFinder, systemImage: "folder")
                                }
                            }
                    }
                } label: {
                    Label(group.repository.name, systemImage: SidebarTab.repositories.icon)
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundColor(.secondary)
                        .help(group.repository.path)
                }
            }
        }
        .listStyle(.sidebar)
    }

    private func expanded(_ id: String) -> Binding<Bool> {
        Binding(
            get: { !collapsed.contains(id) },
            set: { if $0 { collapsed.remove(id) } else { collapsed.insert(id) } })
    }
}

/// A factory in the list: what it works on, its harness, and its lanes.
struct FactoryRow: View {
    let factory: Factory

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(factory.name)
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .lineLimit(1)
                if !factory.problems.isEmpty {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .imageScale(.small)
                        .foregroundColor(.orange)
                        .help(factory.problems.map { Strings.Factories.unreadable($0.file) }.joined(separator: "\n"))
                }
            }
            if !factory.repos.isEmpty {
                detail(Strings.Factories.worksOn, factory.repos.map(FactoryText.shortRepo).joined(separator: ", "))
            }
            if !factory.harnessNames.isEmpty {
                detail(Strings.RemotePRs.runHarnessLabel, factory.harnessNames.joined(separator: ", "))
            }
            ForEach(factory.lanes) { lane in laneLine(lane) }
        }
        .padding(.vertical, 3)
        .help(factory.path)
    }

    private func detail(_ label: String, _ value: String) -> some View {
        (Text(label).foregroundColor(.secondary) + Text(verbatim: "  \(value)"))
            .font(.caption)
            .lineLimit(1)
            .truncationMode(.tail)
    }

    private func laneLine(_ lane: FactoryLane) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            FactoryLaneDot(enabled: lane.enabled)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(lane.name).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(lane.enabled ? Strings.Factories.laneOn : Strings.Factories.laneOff)
                        .foregroundColor(.secondary)
                }
                ForEach(Array(lane.intake.enumerated()), id: \.offset) { _, intake in
                    Text(verbatim: [intake.shortQuery, intake.every].compactMap { $0 }.joined(separator: " · "))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .font(.caption)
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
    /// `github.com/owner/name` as `owner/name`; other hosts stay in full.
    static func shortRepo(_ repo: String) -> String {
        let host = "github.com/"
        return repo.hasPrefix(host) ? String(repo.dropFirst(host.count)) : repo
    }
}
