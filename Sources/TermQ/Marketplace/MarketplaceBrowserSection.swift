import AppKit
import SwiftUI
import TermQShared

/// Identifiable wrapper so sheet(item:) can present a specific marketplace.
struct MarketplaceSelection: Identifiable {
    let id: UUID
    var marketplace: Marketplace
}

/// The plugin marketplaces in Settings > Marketplaces: browse, add, refresh and
/// remove them. Clicking one opens its plugins in `MarketplaceDetailView`.
struct MarketplaceBrowserSection: View {
    @ObservedObject private var detector: YNHDetector = .shared
    @ObservedObject private var harnessRepository: HarnessRepository = .shared
    @ObservedObject private var store: MarketplaceStore = .shared
    @ObservedObject private var menuCoordinator: SidebarMenuCoordinator = .shared

    @State private var selectedMarketplace: MarketplaceSelection?
    @State private var showAddSheet = false
    @State private var marketplaceToRemove: Marketplace?

    var body: some View {
        Section {
            if store.marketplaces.isEmpty {
                Text(Strings.Marketplace.empty)
                    .foregroundStyle(.secondary)
            }
            ForEach(groupedMarketplaces, id: \.title) { group in
                Text(group.title)
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(.secondary)
                ForEach(group.marketplaces) { marketplace in
                    marketplaceRow(marketplace)
                }
            }
            HStack {
                Button(Strings.Settings.Marketplaces.addMarketplace) { showAddSheet = true }
                Spacer()
                Button(Strings.Marketplace.restoreDefaults) { restoreDefaults() }
                    .help(Strings.Marketplace.restoreDefaultsHelp)
            }
        } header: {
            header
        }
    }

    /// The section's title and refresh button. The sheets hang off this one
    /// view: on the section itself, every row would present its own.
    private var header: some View {
        HStack {
            Text(Strings.Settings.Marketplaces.sectionMarketplaces)
            Spacer()
            Button {
                refreshAll()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.plain)
            .help(Strings.Marketplace.refreshAllHelp)
            .accessibilityLabel(Strings.Marketplace.refreshAllHelp)
            .disabled(store.marketplaces.isEmpty)
        }
        .sheet(isPresented: $showAddSheet) {
            AddMarketplaceSheet { marketplace in
                store.add(marketplace)
                Task { await refresh(marketplace) }
            }
        }
        .background {
            // Its own host: one view can't present both sheets.
            Color.clear.sheet(item: $selectedMarketplace) { selection in
                if let current = store.marketplaces.first(where: { $0.id == selection.id }) {
                    MarketplaceDetailView(
                        marketplace: current, detector: detector, harnessRepository: harnessRepository)
                }
            }
        }
        .confirmationDialog(
            Strings.Settings.Marketplaces.removeConfirmTitle,
            isPresented: Binding(get: { marketplaceToRemove != nil }, set: { if !$0 { marketplaceToRemove = nil } }),
            titleVisibility: .visible,
            presenting: marketplaceToRemove
        ) { marketplace in
            Button(Strings.Marketplace.rowRemove, role: .destructive) { store.remove(id: marketplace.id) }
            Button(Strings.Common.cancel, role: .cancel) {}
        } message: { marketplace in
            Text(Strings.Settings.Marketplaces.removeConfirmMessage(marketplace.vendor.displayName))
        }
        .onAppear {
            if let preID = store.preselectedMarketplaceID,
                let marketplace = store.marketplaces.first(where: { $0.id == preID })
            {
                selectedMarketplace = MarketplaceSelection(id: marketplace.id, marketplace: marketplace)
                store.preselectedMarketplaceID = nil
            }
            // Adding a plugin offers the installed harnesses to add it to.
            if !harnessRepository.listState.isLoaded, case .ready = detector.status {
                Task { await harnessRepository.refresh() }
            }
            consumeMenuRequest()
        }
        .onChange(of: menuCoordinator.pending) { _, _ in
            consumeMenuRequest()
        }
    }

    /// Carries out what the Workspace > Marketplaces menu asked for, both when
    /// it opened this section and when the section was already showing.
    private func consumeMenuRequest() {
        if menuCoordinator.consume(.addMarketplace) { showAddSheet = true }
        if menuCoordinator.consume(.refreshMarketplaces) { refreshAll() }
        if menuCoordinator.consume(.restoreDefaultMarketplaces) { restoreDefaults() }
    }

    private func refreshAll() {
        Task {
            for marketplace in store.marketplaces { await refresh(marketplace) }
        }
    }

    private func restoreDefaults() {
        store.restoreDefaults(force: true)
        refreshAll()
    }

    // MARK: - Rows

    private func marketplaceRow(_ marketplace: Marketplace) -> some View {
        HStack(spacing: 10) {
            Button {
                selectedMarketplace = MarketplaceSelection(id: marketplace.id, marketplace: marketplace)
            } label: {
                MarketplaceRowView(marketplace: marketplace)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointingHandCursor()

            Button {
                Task { await refresh(marketplace) }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.plain)
            .help(Strings.Marketplace.rowRefreshHelp)
            .accessibilityLabel(Strings.Marketplace.rowRefresh)

            Button(role: .destructive) {
                marketplaceToRemove = marketplace
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.red)
            .help(Strings.Marketplace.rowRemove)
            .accessibilityLabel(Strings.Marketplace.rowRemove)
        }
        .contextMenu {
            Button {
                Task { await refresh(marketplace) }
            } label: {
                Label(Strings.Marketplace.rowRefresh, systemImage: "arrow.clockwise")
            }
            if marketplace.isLocal {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: marketplace.localPath)])
                } label: {
                    Label(Strings.Marketplace.rowReveal, systemImage: "folder")
                }
                Button {
                    openInTerminal(path: marketplace.localPath)
                } label: {
                    Label(Strings.Sidebar.openInTerminal, systemImage: "apple.terminal")
                }
            } else if let url = marketplaceBrowserURL(marketplace) {
                Button {
                    NSWorkspace.shared.open(url)
                } label: {
                    Label(Strings.Harnesses.openInBrowser, systemImage: "safari")
                }
            }
            Divider()
            Button(Strings.Marketplace.rowRemove, role: .destructive) { marketplaceToRemove = marketplace }
        }
    }

    // MARK: - Grouping

    private struct MarketplaceGroup {
        let title: String
        let marketplaces: [Marketplace]
    }

    private var groupedMarketplaces: [MarketplaceGroup] {
        let alphaSorted: ([Marketplace]) -> [Marketplace] = { items in
            items.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }

        let knownURLs = Set(KnownMarketplaces.all.map { $0.url })
        let defaults = store.marketplaces.filter { knownURLs.contains($0.url) }
        let remaining = store.marketplaces.filter { !knownURLs.contains($0.url) }

        var groups: [MarketplaceGroup] = []

        if !defaults.isEmpty {
            groups.append(
                MarketplaceGroup(
                    title: Strings.Marketplace.groupDefault, marketplaces: alphaSorted(defaults)))
        }

        var byOrg: [String: [Marketplace]] = [:]
        var local: [Marketplace] = []

        for marketplace in remaining {
            if marketplace.isLocal {
                local.append(marketplace)
            } else {
                let org = GitURLHelper.repoOwner(marketplace.url) ?? "Other"
                byOrg[org, default: []].append(marketplace)
            }
        }

        for (org, marketplaces) in byOrg.sorted(by: { $0.key < $1.key }) {
            groups.append(
                MarketplaceGroup(
                    title: Strings.Marketplace.groupGitHub(org),
                    marketplaces: alphaSorted(marketplaces)
                )
            )
        }

        if !local.isEmpty {
            groups.append(
                MarketplaceGroup(
                    title: Strings.Marketplace.groupLocal, marketplaces: alphaSorted(local)))
        }

        return groups
    }

    private func openInTerminal(path: String) {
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

    private func marketplaceBrowserURL(_ marketplace: Marketplace) -> URL? {
        // marketplace.url may already include the scheme
        if marketplace.url.hasPrefix("http") {
            return URL(string: marketplace.url)
        }
        return GitURLHelper.browserURL(for: marketplace.url)
    }

    // MARK: - Fetch

    private func refresh(_ marketplace: Marketplace) async {
        store.markFetching(id: marketplace.id)
        do {
            let updated = try await MarketplaceFetcher.fetch(marketplace: marketplace)
            store.update(updated)
        } catch {
            var failed = marketplace
            failed.fetchError = error.localizedDescription
            store.update(failed)
        }
    }
}

// MARK: - Row

struct MarketplaceRowView: View {
    let marketplace: Marketplace

    private var isStale: Bool {
        guard let last = marketplace.lastFetched else { return false }
        let cutoff = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        return last < cutoff
    }

    private var displayName: String { marketplace.displayName }

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(displayName)
                        .font(.subheadline)
                        .lineLimit(1)
                    vendorBadge
                    if marketplace.ref != nil {
                        pinIcon
                    }
                }
                Text(verbatim: GitURLHelper.shortURL(marketplace.url))
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                subtitle
            }
            Spacer()
            Image(systemName: "chevron.right")
                .imageScale(.small)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 2)
    }

    private var pinIcon: some View {
        Image(systemName: marketplace.isPinnedToSHA ? "pin.fill" : "pin")
            .imageScale(.small)
            .foregroundColor(marketplace.isPinnedToSHA ? .accentColor : .secondary)
            .help(marketplace.ref.map { Strings.Marketplace.rowPinnedHelp($0) } ?? "")
    }

    private var vendorBadge: some View {
        Text(marketplace.vendor.displayName)
            .font(.caption2)
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(Color.accentColor.opacity(0.15))
            .foregroundColor(.accentColor)
            .clipShape(Capsule())
    }

    @ViewBuilder
    private var subtitle: some View {
        if let err = marketplace.fetchError {
            Text(err)
                .font(.caption)
                .foregroundColor(.red)
                .lineLimit(1)
        } else if let last = marketplace.lastFetched {
            let count = marketplace.plugins.count
            let rel = RelativeDateTimeFormatter().localizedString(for: last, relativeTo: Date())
            let staleLabel = isStale ? Strings.Marketplace.rowStale : ""
            Text("\(count) plugin\(count == 1 ? "" : "s") · \(rel)\(staleLabel)")
                .font(.caption)
                .foregroundColor(isStale ? .orange : .secondary)
                .lineLimit(1)
        } else {
            Text(Strings.Marketplace.rowNeverFetched)
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }
}
