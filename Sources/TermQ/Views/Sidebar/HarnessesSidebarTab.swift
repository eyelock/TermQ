import AppKit
import SwiftUI
import TermQShared

/// Sidebar content for the Harnesses tab.
///
/// Shows detection state and, when YNH is ready, harnesses grouped into
/// collapsible disclosure sections: Default, GitHub orgs, registries, and local.
///
/// The `.missing` state is handled by the parent `SidebarView` which hides
/// the tab entirely, so this view never receives it.
struct HarnessesSidebarTab: View {
    @Environment(\.openSettings) private var openSettings
    @ObservedObject var detector: YNHDetector
    @ObservedObject var repository: HarnessRepository
    var onLaunchHarness: ((Harness) -> Void)?
    var onInstall: (() -> Void)?
    var onUninstall: ((String) -> Void)?
    /// Destructive "Delete" action for local-source harnesses. Differs from
    /// `onUninstall`: the parent should also remove the editable source tree
    /// from disk. The dialog copy promises file deletion, so this is the
    /// path that honours that promise.
    var onDeleteLocal: ((String) -> Void)?
    var onUpdate: ((String) -> Void)?
    var onExport: ((String, String) -> Void)?
    var onFork: ((String) -> Void)?
    /// "Publish to Repository…" — graduate a local-sourced harness into a
    /// git repository via a fresh worktree.
    var onPublish: ((String) -> Void)?
    var onNewHarness: (() -> Void)?
    var quarantinedEntries: [QuarantineEntry] = []
    var onRestoreQuarantine: ((String) -> Void)?
    var onDropQuarantine: ((String) -> Void)?
    var activeHarnessId: String?
    /// Repository roots to look for Wheelhouses in, so seat harnesses can be
    /// grouped even before the Wheelhouses tab has been opened.
    var wheelhouseRoots: [String] = []
    @ObservedObject private var ynhPersistence: YNHPersistence = .shared
    @ObservedObject private var editorRegistry: EditorRegistry = .shared
    /// Observed so the header spinner reflects in-flight `--check-updates`
    /// probes (alongside `repository.isLoading` for `ynh ls` calls).
    @ObservedObject private var availability = LiveUpdateAvailabilityService.shared
    @State private var harnessToUninstall: Harness?
    @State private var harnessToDelete: Harness?
    @State private var harnessToDuplicate: Harness?
    @State private var showWizard = false
    @State private var showAddMarketplace = false
    @State private var collapsedGroups: Set<String> = []
    @ObservedObject private var wheelhouseStore: WheelhouseStore = .shared
    @AppStorage("feature.wheelhouseTab") private var wheelhouseTabEnabled = false
    /// Roots of the Wheelhouse groups the user has opened, one per line.
    /// Wheelhouse groups start collapsed, unlike the others.
    @AppStorage("harnesses.expandedWheelhouseGroups") private var expandedWheelhouseGroups = ""
    @StateObject private var sampleRunner = MarketplaceAddRunner()
    @StateObject private var marketplaceService = YNHMarketplaceService()
    @ObservedObject private var menuCoordinator: SidebarMenuCoordinator = .shared

    var body: some View {
        VStack(spacing: 0) {
            header

            Divider()

            switch detector.status {
            case .missing:
                emptyState(
                    icon: "exclamationmark.triangle",
                    message: Strings.Harnesses.notInstalled
                )

            case .binaryOnly:
                initRequiredState

            case .outdated(_, _, let capabilities):
                outdatedState(reportedCapabilities: capabilities)

            case .ready:
                harnessList
            }
        }
        .sheet(
            isPresented: $showWizard,
            onDismiss: { Task { await repository.refresh() } },
            content: { HarnessWizardSheet(detector: detector, harnessRepository: repository) }
        )
        .sheet(isPresented: $showAddMarketplace) {
            AddYNHMarketplaceSheet(detector: detector)
                .frame(width: 480, height: 320)
        }
        .sheet(item: $harnessToDuplicate) { harness in
            DuplicateHarnessSheet(harness: harness, detector: detector, repository: repository)
                .frame(width: 480, height: 360)
        }
        .onAppear {
            if repository.harnesses.isEmpty { Task { await repository.refresh() } }
            refreshRegistryService()
            if wheelhouseTabEnabled, wheelhouseStore.wheelhouses.isEmpty, !wheelhouseStore.isLoading,
                !wheelhouseRoots.isEmpty
            {
                wheelhouseStore.refresh(roots: wheelhouseRoots)
            }
            // Consume a menu-triggered request that switched to this tab.
            if menuCoordinator.consume(.createHarness) { showWizard = true }
            if menuCoordinator.consume(.installHarness) { onInstall?() }
        }
        .onChange(of: detector.status) { _, _ in
            Task { await repository.refresh() }
            refreshRegistryService()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            refreshRegistryService()
        }
        .onChange(of: repository.selectedHarnessId) { _, _ in revealSelectedSeatHarness() }
        // A seat's harness picked before the Wheelhouses loaded.
        .onChange(of: wheelhouseStore.wheelhouses) { _, _ in revealSelectedSeatHarness() }
        .onChange(of: menuCoordinator.pending) { _, _ in
            if menuCoordinator.consume(.createHarness) { showWizard = true }
            if menuCoordinator.consume(.installHarness) { onInstall?() }
        }
    }

    private func refreshRegistryService() {
        guard case .ready(let ynhPath, _, _) = detector.status else { return }
        var env = ProcessInfo.processInfo.environment
        if let override = YNHDetector.shared.ynhHomeOverride { env["YNH_HOME"] = override }
        Task { await marketplaceService.refresh(ynhPath: ynhPath, environment: env) }
    }

    // MARK: - Header

    private var header: some View {
        HStack {
            Text(Strings.Harnesses.title)
                .font(.headline)
                .foregroundColor(.primary)

            if repository.isLoading || availability.isProbingAll {
                ProgressView()
                    .controlSize(.small)
                    .help(Strings.Harnesses.loadingHelp)
            }

            Spacer()

            Button {
                MarketplaceStore.shared.preselectedHarnessTarget = nil
                SidebarMenuCoordinator.shared.requestInMarketplaces()
                openSettings()
            } label: {
                Image(systemName: "storefront")
                    .imageScale(.medium)
            }
            .buttonStyle(.plain)
            .help(Strings.Marketplace.browseHelp)

            Button {
                showAddMarketplace = true
            } label: {
                Image(systemName: "globe")
                    .imageScale(.medium)
            }
            .buttonStyle(.plain)
            .help(Strings.Harnesses.addMarketplaceToolbarHelp)

            if case .ready = detector.status {
                Button {
                    showWizard = true
                } label: {
                    Image(systemName: "wand.and.stars")
                        .imageScale(.medium)
                }
                .buttonStyle(.plain)
                .help(Strings.Harnesses.wizardToolbarHelp)

                Button {
                    onInstall?()
                } label: {
                    Image(systemName: "plus")
                        .imageScale(.medium)
                }
                .buttonStyle(.plain)
                .help(Strings.Harnesses.installToolbarHelp)
            }

            Button {
                Task {
                    await detector.detect()
                    await repository.refresh()
                }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .imageScale(.medium)
            }
            .buttonStyle(.plain)
            .help(Strings.Harnesses.refreshHelp)
            .disabled(repository.isLoading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: - Harness List

    @ViewBuilder
    private var harnessList: some View {
        if repository.harnesses.isEmpty && !repository.isLoading && quarantinedEntries.isEmpty {
            harnessesEmptyState
        } else {
            List(selection: $repository.selectedHarnessId) {
                ForEach(groupedHarnesses, id: \.title) { group in
                    DisclosureGroup(
                        isExpanded: expandedBinding(for: group)
                    ) {
                        ForEach(group.harnesses) { harness in
                            harnessRow(harness)
                        }
                    } label: {
                        Label(group.title, systemImage: group.symbol)
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundColor(.secondary)
                            .textCase(.uppercase)
                            .contextMenu { groupContextMenu(for: group) }
                    }
                }

                if !quarantinedEntries.isEmpty {
                    DisclosureGroup(
                        isExpanded: expandedBinding(for: Strings.Harnesses.groupQuarantined)
                    ) {
                        ForEach(quarantinedEntries) { entry in
                            quarantineRow(entry)
                        }
                    } label: {
                        Label(Strings.Harnesses.groupQuarantined, systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundColor(.orange)
                            .textCase(.uppercase)
                    }
                }
            }
            .listStyle(.sidebar)
            .confirmationDialog(
                harnessToUninstall.map { Strings.Harnesses.uninstallAlertTitle($0.name) } ?? "",
                isPresented: Binding(
                    get: { harnessToUninstall != nil },
                    set: { if !$0 { harnessToUninstall = nil } }
                ),
                titleVisibility: .visible
            ) {
                if let harness = harnessToUninstall {
                    Button(Strings.Harnesses.uninstallAlertConfirm, role: .destructive) {
                        onUninstall?(harness.id)
                        harnessToUninstall = nil
                    }
                    Button(Strings.Harnesses.installCancel, role: .cancel) {
                        harnessToUninstall = nil
                    }
                }
            } message: {
                if let harness = harnessToUninstall {
                    let linked = ynhPersistence.worktrees(forHarnessId: harness.id).count
                    Text(
                        linked > 0
                            ? Strings.Harnesses.uninstallAlertWorktrees(linked)
                            : Strings.Harnesses.uninstallBaseMessage(for: harness)
                    )
                }
            }
            .confirmationDialog(
                harnessToDelete.map { Strings.Harnesses.deleteLocalTitle($0.name) } ?? "",
                isPresented: Binding(
                    get: { harnessToDelete != nil },
                    set: { if !$0 { harnessToDelete = nil } }
                ),
                titleVisibility: .visible
            ) {
                if let harness = harnessToDelete {
                    Button(Strings.Harnesses.deleteLocalConfirm, role: .destructive) {
                        performDeleteLocalHarness(harness)
                        harnessToDelete = nil
                    }
                    Button(Strings.Harnesses.installCancel, role: .cancel) {
                        harnessToDelete = nil
                    }
                }
            } message: {
                Text(Strings.Harnesses.deleteLocalMessage)
            }
        }
    }

    // MARK: - Grouping

    private enum GroupKind {
        case `default`, github, registry, local
        /// A Wheelhouse's seat harnesses; the associated value is its root.
        case wheelhouse(String)
    }

    private struct HarnessGroup {
        let title: String
        let harnesses: [Harness]
        let kind: GroupKind

        var symbol: String {
            if case .wheelhouse = kind { return "steeringwheel" }
            return "puzzlepiece.extension"
        }
    }

    /// The Wheelhouses whose seat harnesses get their own groups: none while
    /// the feature is off, so every harness stays where it always was.
    private var groupedWheelhouses: [Wheelhouse] {
        wheelhouseTabEnabled ? wheelhouseStore.wheelhouses : []
    }

    private var groupedHarnesses: [HarnessGroup] {
        let alphaSorted: ([Harness]) -> [Harness] = { harnesses in
            harnesses.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }

        // DEFAULT membership is name-based, but local-sourced harnesses
        // (forks, hand-built) always belong in LOCAL even when they share
        // a name with a known default. Without this gate a fork of
        // `ynh-dev` would appear in DEFAULT and never surface in LOCAL.
        let isDefault: (Harness) -> Bool = { harness in
            guard KnownHarnesses.defaultNames.contains(harness.name) else { return false }
            return (harness.installedFrom?.sourceType ?? "") != "local"
        }
        // Seat harnesses go to their Wheelhouse's group, at the end.
        let (seatGroups, others) = WheelhouseHarnessGrouping.split(
            repository.harnesses, wheelhouses: groupedWheelhouses)
        let defaults = others.filter(isDefault)
        let remaining = others.filter { !isDefault($0) }

        var groups: [HarnessGroup] = []

        if !defaults.isEmpty {
            groups.append(
                HarnessGroup(title: Strings.Harnesses.groupDefault, harnesses: alphaSorted(defaults), kind: .default))
        }

        var byOrg: [String: [Harness]] = [:]
        var byRegistry: [String: [Harness]] = [:]
        var local: [Harness] = []

        for harness in remaining {
            switch harness.installedFrom?.sourceType {
            case "git":
                let org = harness.installedFrom.flatMap { GitURLHelper.repoOwner($0.source) } ?? "Other"
                byOrg[org, default: []].append(harness)
            case "registry":
                let name = harness.installedFrom?.registryName ?? Strings.Harnesses.sourceMarketplace
                byRegistry[name, default: []].append(harness)
            default:
                local.append(harness)
            }
        }

        // Order: DEFAULT → REGISTRY (alpha) → GitHub (alpha) → LOCAL
        for (name, harnesses) in byRegistry.sorted(by: { $0.key < $1.key }) {
            groups.append(
                HarnessGroup(
                    title: Strings.Harnesses.groupMarketplace(name),
                    harnesses: alphaSorted(harnesses),
                    kind: .registry))
        }
        for (org, harnesses) in byOrg.sorted(by: { $0.key < $1.key }) {
            groups.append(
                HarnessGroup(
                    title: Strings.Harnesses.groupGitHub(org), harnesses: alphaSorted(harnesses), kind: .github))
        }
        if !local.isEmpty {
            groups.append(
                HarnessGroup(title: Strings.Harnesses.groupLocal, harnesses: alphaSorted(local), kind: .local))
        }
        for seatGroup in seatGroups {
            groups.append(
                HarnessGroup(
                    title: Strings.Harnesses.groupWheelhouse(seatGroup.wheelhouse.title),
                    harnesses: alphaSorted(seatGroup.harnesses),
                    kind: .wheelhouse(seatGroup.wheelhouse.root)))
        }

        return groups
    }

    private var expandedWheelhouseRoots: Set<String> {
        Set(expandedWheelhouseGroups.split(separator: "\n").map(String.init))
    }

    private func setWheelhouseGroup(_ root: String, expanded: Bool) {
        var roots = expandedWheelhouseRoots
        if expanded { roots.insert(root) } else { roots.remove(root) }
        expandedWheelhouseGroups = roots.sorted().joined(separator: "\n")
    }

    private func expandedBinding(for group: HarnessGroup) -> Binding<Bool> {
        guard case .wheelhouse(let root) = group.kind else { return expandedBinding(for: group.title) }
        return Binding(
            get: { expandedWheelhouseRoots.contains(root) },
            set: { setWheelhouseGroup(root, expanded: $0) }
        )
    }

    /// Opens the Wheelhouse group holding the selected harness, so a seat's
    /// "Harness Details…" shows its row rather than a collapsed group.
    private func revealSelectedSeatHarness() {
        guard let id = repository.selectedHarnessId,
            let harness = repository.harnesses.first(where: { $0.id == id }),
            let wheelhouse = WheelhouseHarnessGrouping.wheelhouse(of: harness, in: groupedWheelhouses)
        else { return }
        setWheelhouseGroup(wheelhouse.root, expanded: true)
    }

    private func expandedBinding(for title: String) -> Binding<Bool> {
        Binding(
            get: { !collapsedGroups.contains(title) },
            set: { expanded in
                if expanded { collapsedGroups.remove(title) } else { collapsedGroups.insert(title) }
            }
        )
    }

    // MARK: - States

    private func outdatedState(reportedCapabilities: String?) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "arrow.up.circle")
                .font(.system(size: 32))
                .foregroundColor(.secondary)

            Text(Strings.Harnesses.outdatedHeadline)
                .font(.callout)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)

            Text(
                Strings.Harnesses.outdatedDetail(
                    reported: reportedCapabilities ?? Strings.Harnesses.outdatedCapabilitiesUnknown,
                    minimum: YNHDetector.minimumCapabilitiesVersion
                )
            )
            .font(.caption)
            .foregroundColor(Color(nsColor: .tertiaryLabelColor))
            .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    private var initRequiredState: some View {
        VStack(spacing: 12) {
            Image(systemName: "wrench.and.screwdriver")
                .font(.system(size: 32))
                .foregroundColor(.secondary)

            Text(Strings.Harnesses.initRequired)
                .font(.callout)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)

            Text(Strings.Harnesses.initHint)
                .font(.caption)
                .foregroundColor(Color(nsColor: .tertiaryLabelColor))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    private var harnessesEmptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "puzzlepiece.extension")
                .font(.system(size: 32))
                .foregroundColor(.secondary)

            if !marketplaceService.marketplaces.isEmpty {
                Text(Strings.Harnesses.emptyMessage)
                    .font(.callout)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)

                Button(Strings.Harnesses.searchButton) {
                    onInstall?()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            } else {
                Text(Strings.Harnesses.emptyNoMarketplacesMessage)
                    .font(.callout)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)

                Button(Strings.Harnesses.addSampleButton) {
                    Task { await addSampleRegistry() }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(sampleRunner.isRunning || ynhPathFromDetector == nil)

                Button(Strings.Harnesses.addMarketplaceButton) {
                    showAddMarketplace = true
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Button(Strings.Harnesses.createHarnessButton) {
                showWizard = true
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    private var ynhPathFromDetector: String? {
        guard case .ready(let ynhPath, _, _) = detector.status else { return nil }
        return ynhPath
    }

    private func addSampleRegistry() async {
        guard let ynhPath = ynhPathFromDetector else { return }
        var env = ProcessInfo.processInfo.environment
        if let override = YNHDetector.shared.ynhHomeOverride { env["YNH_HOME"] = override }
        await sampleRunner.run(
            ynhPath: ynhPath,
            url: "https://github.com/eyelock/assistants",
            environment: env
        )
        if sampleRunner.succeeded, let ynhPath = ynhPathFromDetector {
            var env = ProcessInfo.processInfo.environment
            if let override = YNHDetector.shared.ynhHomeOverride { env["YNH_HOME"] = override }
            Task {
                await repository.refresh()
                await marketplaceService.refresh(ynhPath: ynhPath, environment: env)
            }
        }
    }

    private func emptyState(icon: String, message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 32))
                .foregroundColor(.secondary)

            Text(message)
                .font(.callout)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}

// MARK: - Helpers

extension HarnessesSidebarTab {
    fileprivate func harnessRow(_ harness: Harness) -> some View {
        HarnessRowView(
            harness: harness,
            isActiveTerminal: harness.id == activeHarnessId || harness.name == activeHarnessId
        )
        .tag(harness.id)
        .contextMenu {
            // Group 1 — Launch. A harness here has no folder of its own, so
            // there is no Quick Launch: the sheet asks where.
            LaunchMenuItems(name: harness.name, openSheet: { onLaunchHarness?(harness) })
            Divider()
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString("ynh run \(harness.id)", forType: .string)
            } label: {
                Label(Strings.Wheelhouse.copyCommand, systemImage: "doc.on.clipboard")
            }

            Divider()

            // Group 2 — Location.
            Button {
                NSWorkspace.shared.activateFileViewerSelecting(
                    [URL(fileURLWithPath: harness.editablePath)]
                )
            } label: {
                Label(Strings.Sidebar.revealInFinder, systemImage: "folder")
            }
            Button {
                openInTerminal(path: harness.editablePath)
            } label: {
                Label(Strings.Sidebar.openInTerminal, systemImage: "apple.terminal")
            }
            if !editorRegistry.available.isEmpty {
                Menu(Strings.Sidebar.openIn) {
                    ForEach(editorRegistry.available) { editor in
                        Button(editor.displayName) {
                            openIn(editor: editor, path: harness.editablePath)
                        }
                    }
                }
            }
            if let source = harness.installedFrom?.source,
                let url = GitURLHelper.browserURL(
                    for: source,
                    path: harness.installedFrom?.path
                )
            {
                Button {
                    NSWorkspace.shared.open(url)
                } label: {
                    Label(Strings.Harnesses.openInBrowser, systemImage: "safari")
                }
            }
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(harness.editablePath, forType: .string)
            } label: {
                Label(Strings.Harnesses.copyPath, systemImage: "doc.on.clipboard")
            }

            Divider()

            // Group 3 — Actions. Sidebar drops Export as Marketplace
            // (advanced, detail-pane only).
            if !harness.isFork {
                Button {
                    onUpdate?(harness.id)
                } label: {
                    Label(Strings.Harnesses.updateButton, systemImage: "arrow.triangle.2.circlepath")
                }
            }
            if harness.installedFrom?.sourceType == "registry" {
                Button {
                    onFork?(harness.id)
                } label: {
                    Label(Strings.Harnesses.forkToLocal, systemImage: "tuningfork")
                }
            }
            if harness.installedFrom?.sourceType != "registry" {
                Button {
                    harnessToDuplicate = harness
                } label: {
                    Label(Strings.HarnessDuplicate.duplicateButton, systemImage: "doc.on.doc")
                }
            }
            // Local-sourced harnesses (hand-built, forked, or registered
            // from a sources dir) can graduate into a repository. Forks
            // are covered by "local": `ynh fork` registers its pointer
            // with source_type "local" (fork provenance lives in
            // forked_from, not the source type).
            if harness.installedFrom?.sourceType == "local"
                || harness.installedFrom?.sourceType == "source"
            {
                Button {
                    onPublish?(harness.id)
                } label: {
                    Label(Strings.Harnesses.publishToRepository, systemImage: "square.and.arrow.up")
                }
            }

            Divider()

            // Group 4 — Destructive.
            Button(role: .destructive) {
                harnessToUninstall = harness
            } label: {
                Label(Strings.Harnesses.uninstallButton, systemImage: "trash")
            }
            if harness.installedFrom == nil || harness.installedFrom?.sourceType == "local" {
                Button(role: .destructive) {
                    harnessToDelete = harness
                } label: {
                    Label(Strings.Harnesses.deleteLocalButton, systemImage: "trash.fill")
                }
            }
        }
    }

    @ViewBuilder
    private func groupContextMenu(for group: HarnessGroup) -> some View {
        switch group.kind {
        case .registry, .github:
            Button {
                SettingsCoordinator.shared.requestedTab = .marketplaces
                openSettings()
            } label: {
                Label(Strings.Harnesses.groupMenuSettings, systemImage: "gearshape")
            }
            if let source = group.harnesses.first?.installedFrom?.source,
                let url = GitURLHelper.browserURL(for: source)
            {
                Button {
                    NSWorkspace.shared.open(url)
                } label: {
                    Label(Strings.Harnesses.openInBrowser, systemImage: "safari")
                }
            }

        case .default:
            Button {
                SettingsCoordinator.shared.requestedTab = .marketplaces
                openSettings()
            } label: {
                Label(Strings.Harnesses.groupMenuSettings, systemImage: "gearshape")
            }

        case .wheelhouse(let root):
            WheelhousePathMenuItems(path: root)

        case .local:
            Button {
                SettingsCoordinator.shared.requestedTab = .marketplaces
                openSettings()
            } label: {
                Label(Strings.Harnesses.groupMenuSettings, systemImage: "gearshape")
            }
            Button {
                revealLocalGroupInFinder(group)
            } label: {
                Label(Strings.Sidebar.revealInFinder, systemImage: "folder")
            }
        }
    }

    fileprivate func performDeleteLocalHarness(_ harness: Harness) {
        // Delete = uninstall + remove editable source tree. Falls back to
        // plain uninstall when the parent didn't wire the delete callback.
        if let onDeleteLocal {
            onDeleteLocal(harness.id)
        } else {
            onUninstall?(harness.id)
        }
    }

    @ViewBuilder
    private func quarantineRow(_ entry: QuarantineEntry) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.name)
                .font(.caption)
                .fontWeight(.medium)
            Text(entry.reason)
                .font(.caption2)
                .foregroundColor(.secondary)
                .lineLimit(2)
        }
        .padding(.vertical, 2)
        .contextMenu {
            Button {
                onRestoreQuarantine?(entry.name)
            } label: {
                Label(Strings.Harnesses.quarantineRestore, systemImage: "arrow.uturn.backward")
            }
            Button(role: .destructive) {
                onDropQuarantine?(entry.name)
            } label: {
                Label(Strings.Harnesses.quarantineDrop, systemImage: "trash")
            }
        }
    }

    private func revealLocalGroupInFinder(_ group: HarnessGroup) {
        let path =
            group.harnesses.first?.installedFrom?.source
            ?? HarnessAuthorPreferences.shared.defaultDirectory
        guard !path.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    fileprivate func openInTerminal(path: String) {
        guard let terminalURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else {
            TermQLogger.ui.error("openInTerminal: Terminal.app not found")
            return
        }
        let config = NSWorkspace.OpenConfiguration()
        config.addsToRecentItems = false
        NSWorkspace.shared.open(
            [URL(fileURLWithPath: path)],
            withApplicationAt: terminalURL,
            configuration: config
        )
    }

    fileprivate func openIn(editor: ExternalEditor, path: String) {
        let url = URL(fileURLWithPath: path)
        let config = NSWorkspace.OpenConfiguration()
        config.addsToRecentItems = false
        NSWorkspace.shared.open([url], withApplicationAt: editor.appURL, configuration: config)
    }
}
