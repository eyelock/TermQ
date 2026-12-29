import Foundation
import TermQShared

/// The factories in the repositories added to TermQ, for the Factories tab.
@MainActor
final class FactoryStore: ObservableObject {
    static let shared = FactoryStore()

    struct Repository: Equatable, Sendable {
        let name: String
        let path: String
        /// The folder chosen for its worktrees, when it isn't the default.
        var worktreeFolder: String?
    }

    /// One repository's factories. Repositories without any have no group.
    struct Group: Equatable, Sendable, Identifiable {
        let repository: Repository
        let factories: [Factory]

        var id: String { repository.path }
    }

    /// One entry per factory, each the version being looked at.
    @Published private(set) var groups: [Group] = []
    /// Every version found, one group per repository.
    private var found: [Group] = []
    /// The version picked for a factory, by repository and folder.
    private var picked: [String: Factory.ID] = [:]
    /// The factory ynf is set to run.
    @Published private(set) var target: FactoryYnfTarget?
    private let readConfigs: () -> [FactoryYnfConfig]
    /// ynf's config files, the default first.
    private(set) var configs: [FactoryYnfConfig] = []
    @Published private(set) var isLoading = false
    /// A row in the list: a factory, or one of its lanes.
    struct Selection: Hashable, Sendable {
        let factory: Factory.ID
        var lane: String?
    }

    /// The factory whose details are open, and the lane they are open at.
    @Published var selection: Selection?

    /// The terminal set aside while a factory's details are open.
    var cardBeforeFactory: UUID?

    /// What was open when the Factories tab was left, to open again on return.
    private var openOnReturn: Selection?
    private var isTabShown = true

    private var generation = 0
    private var repositories: [Repository] = []

    /// A change being saved; switches wait for it.
    struct Saving: Equatable {
        let factory: Factory.ID
        let lane: String
        let enabled: Bool
    }

    @Published private(set) var saving: Saving?
    /// The tickets ynf has taken on, across every factory.
    @Published private(set) var runs: [FactoryRun] = []
    /// Whether a run can ask for a search that isn't due yet.
    @Published private(set) var searchesNow = false
    /// Why the tickets couldn't be listed; `runs` keeps what was last read.
    @Published private(set) var runsFailure: String?
    /// The same, for each config file other than the default.
    @Published private(set) var configFailures: [String: String] = [:]
    /// Why the last factory asked for couldn't be set up to run.
    @Published private(set) var setUpFailure: (factory: Factory.ID, message: String)?
    /// The tickets being retried, by key.
    @Published private(set) var retrying: Set<String> = []
    /// Why the last change wasn't saved, until it has been shown.
    @Published var editFailure: FactoryYnfReader.EditFailure?

    /// The installed ynf, when it can show a factory's files.
    private let ynf: @MainActor () async -> FactoryYnf?

    init(
        ynf: @escaping @MainActor () async -> FactoryYnf? = FactoryStore.installedYnf,
        configs: @escaping () -> [FactoryYnfConfig] = { FactoryYnfConfig.all() }
    ) {
        self.ynf = ynf
        readConfigs = configs
    }

    static func installedYnf() async -> FactoryYnf? {
        let detector = YNFDetector.shared
        await detector.detect()
        guard case .ready(let path) = detector.status,
            FactoryYnf.features.allSatisfy(detector.features.contains)
        else { return nil }
        return FactoryYnf(
            path: path, canEdit: detector.features.contains(FactoryYnf.editFeature),
            searchesNow: detector.features.contains(FactoryYnf.nowFeature))
    }

    var selected: Factory? {
        guard let selection else { return nil }
        return groups.lazy.flatMap(\.factories).first { $0.id == selection.factory }
    }

    /// Closes the details without going back to the terminal set aside for them.
    func closeToBoard() {
        cardBeforeFactory = nil
        openOnReturn = nil
        selection = nil
    }

    /// Closes the details while another tab is shown.
    func tabLeft() {
        isTabShown = false
        openOnReturn = selection
        selection = nil
    }

    /// Opens the details that were open when the tab was left. Waits a turn, as
    /// leaving the Wheelhouse stage first puts its own terminal back.
    func tabShown() async {
        isTabShown = true
        await Task.yield()
        guard isTabShown, selection == nil, let last = openOnReturn else { return }
        openOnReturn = nil
        if groups.contains(where: { $0.factories.contains { $0.id == last.factory } }) { selection = last }
    }

    /// Reads the factories again. The latest call wins when several overlap.
    /// Returns false when a later call overtook this one.
    @discardableResult
    func refresh(repositories: [Repository]) async -> Bool {
        self.repositories = repositories
        generation += 1
        let current = generation
        isLoading = true
        let tool = await ynf()
        searchesNow = tool?.searchesNow ?? false
        let read = readConfigs()
        async let listed = Self.runs(with: tool, configs: read)
        let scanned = await Self.scan(repositories, ynf: tool)
        let latest = await listed
        guard current == generation else { return false }
        configs = read
        apply(latest)
        isLoading = false
        // What is open stays on screen, whatever has changed around it.
        if let selected { pick(selected) }
        found = scanned
        target = read.first?.factory
        showPicked()
        if let selected {
            if let lane = selection?.lane, !selected.lanes.contains(where: { $0.name == lane }) {
                selection?.lane = nil
            }
        } else {
            selection = nil
        }
        return true
    }

    /// Reads everything again, from the repositories last given.
    func reload() async {
        await refresh(repositories: repositories)
    }

    /// The same factory on each branch that says something different.
    func versions(of factory: Factory) -> [Factory] {
        for group in found where group.factories.contains(where: { $0.id == factory.id }) {
            // The one on screen stands for its copies, then the one ynf runs.
            return Factory.distinct(
                group.factories.filter { $0.relativePath == factory.relativePath },
                preferring: [
                    { $0.id == factory.id }, { self.target?.runs($0, in: group.repository.path) == true },
                ])
        }
        return [factory]
    }

    func isRunByYnf(_ factory: Factory) -> Bool {
        found.contains { group in
            group.factories.contains { $0.id == factory.id }
                && target?.runs(factory, in: group.repository.path) == true
        }
    }

    /// The config that runs a factory; nil when none does.
    func config(of factory: Factory) -> FactoryYnfConfig? {
        for group in found where group.factories.contains(where: { $0.id == factory.id }) {
            return FactoryYnfConfig.running(factory, in: group.repository.path, of: configs)
        }
        return configs.first
    }

    /// Writes a ynf config for a factory that has none, then reads again.
    func setUp(_ factory: Factory) async {
        setUpFailure = nil
        guard let group = found.first(where: { $0.factories.contains { $0.id == factory.id } }) else { return }
        do {
            _ = try await FactoryConfigWriter.write(factory, repository: group.repository.path)
        } catch {
            let message =
                switch error {
                case FactoryConfigWriter.Failure.noRemote: Strings.Factories.setUpNoRemote
                case FactoryConfigWriter.Failure.notPushed(let branch): Strings.Factories.setUpNotPushed(branch)
                default: error.localizedDescription
                }
            setUpFailure = (factory.id, message)
            return
        }
        while await !refresh(repositories: repositories) {}
    }

    /// Why the last ticket asked for couldn't be taken over.
    @Published private(set) var takeOverFailure: (run: FactoryRun.ID, message: String)?

    /// The folder to open a terminal in, to work on a ticket's branch.
    func takeOver(_ run: FactoryRun) async -> String? {
        takeOverFailure = nil
        do {
            return try await FactoryTakeOver.directory(for: run, in: repositories)
        } catch {
            let message =
                error as? FactoryTakeOver.Failure == .noRepository
                ? Strings.Factories.takeOverNoRepository(run.repo) : error.localizedDescription
            takeOverFailure = (run.id, message)
            return nil
        }
    }

    /// The tickets recorded under a factory's config.
    func runs(for factory: Factory) -> [FactoryRun] {
        guard let config = config(of: factory) else { return [] }
        return runs.filter { $0.config == config.file }
    }

    func failure(for factory: Factory) -> String? {
        guard let file = config(of: factory)?.file else { return runsFailure }
        return configFailures[file]
    }

    /// Looks at another branch's version of the factory that is open.
    func show(_ version: Factory) {
        pick(version)
        showPicked()
        selection = Selection(factory: version.id, lane: selection?.lane)
    }

    private func pick(_ version: Factory) {
        for group in found where group.factories.contains(where: { $0.id == version.id }) {
            picked[group.repository.path + "|" + version.relativePath] = version.id
        }
    }

    /// The picked version of each factory, else the one ynf runs, else the
    /// first, which is the checkout's.
    private func showPicked() {
        let shown = found.map { group in
            var order: [String] = []
            var versions: [String: [Factory]] = [:]
            for factory in group.factories {
                if versions[factory.relativePath] == nil { order.append(factory.relativePath) }
                versions[factory.relativePath, default: []].append(factory)
            }
            let factories = order.compactMap { path -> Factory? in
                let all = versions[path] ?? []
                let choice = picked[group.repository.path + "|" + path]
                return all.first { $0.id == choice }
                    ?? all.first { target?.runs($0, in: group.repository.path) == true }
                    ?? all.first
            }
            return Group(repository: group.repository, factories: factories)
        }
        if shown != groups { groups = shown }
    }

    /// Turns a lane on or off, then reads the factories again, also after a
    /// refusal, as the file may have changed.
    func setEnabled(_ enabled: Bool, lane: String, in factory: Factory) async {
        guard saving == nil else { return }
        saving = Saving(factory: factory.id, lane: lane, enabled: enabled)
        defer { saving = nil }
        do {
            guard let ynf = await ynf(), ynf.canEdit else {
                throw FactoryYnfReader.EditFailure(reason: "no_ynf", message: "")
            }
            try await FactoryYnfReader.setEnabled(enabled, lane: lane, in: factory, with: ynf)
        } catch {
            var failure = error as? FactoryYnfReader.EditFailure
            failure?.subject = "\(factory.displayName) · \(lane)"
            editFailure = failure
        }
        // Until what is shown was read after the write, the switches stay off limits.
        while await !refresh(repositories: repositories) {}
    }

    /// What the lane editor's pickers can offer for a factory.
    func editorSources(for factory: Factory) async -> FactoryEditorSources {
        var sources = FactoryEditorSources()
        sources.repositories = factory.repos.map(FactoryText.shortRepo)
        // The checkout this copy of the factory is in.
        var own = URL(fileURLWithPath: factory.path).standardizedFileURL
        if factory.relativePath != "." {
            for _ in factory.relativePath.split(separator: "/") { own.deleteLastPathComponent() }
        }
        if let first = sources.repositories.first {
            sources.root = await checkout(of: FactoryRepositoryName(first), preferring: own)
        } else {
            // It works on the repository it is kept in.
            sources.root = own
        }
        sources.harnesses = sources.root.map(FactoryHarnessChoice.all(in:)) ?? []
        await HarnessRepository.shared.refresh()
        sources.installed = HarnessRepository.shared.harnesses
        await VendorService.shared.refresh()
        sources.vendors = VendorService.shared.vendors.map(\.vendorID)
        for lane in found.flatMap(\.factories).flatMap(\.lanes) {
            guard let model = lane.model else { continue }
            sources.models[lane.vendor ?? Factory.ynfDefaultVendor, default: []].insert(model)
        }
        sources.variables = GlobalEnvironmentManager.shared.variables.map(\.key)
        return sources
    }

    /// A checkout whose `origin` is that repository: the factory's own when it
    /// is one, else one added to TermQ.
    private func checkout(of wanted: FactoryRepositoryName, preferring own: URL) async -> URL? {
        for folder in [own] + repositories.map({ URL(fileURLWithPath: $0.path) }) {
            if let remote = try? await GitService.shared.remoteURL(repoPath: folder.path),
                FactoryRepositoryName(remote: remote)?.isSame(as: wanted) == true
            {
                return folder
            }
        }
        return nil
    }

    func form(lane: String, in factory: Factory) async throws -> FactoryLaneForm {
        try await FactoryYnfReader.form(lane: lane, in: factory, with: try await editingYnf())
    }

    /// Saves a lane's changes, returns ynf's notes on them and reads again.
    func save(_ changes: [FactoryChange], fingerprint: String, in factory: Factory) async throws -> [String] {
        let ynf = try await editingYnf()
        let notices = try await FactoryYnfReader.edit(changes, fingerprint: fingerprint, in: factory, with: ynf)
        while await !refresh(repositories: repositories) {}
        return notices
    }

    /// A lane as saving `changes` would leave it: its YAML and what ynf finds
    /// wrong with it.
    func preview(
        _ changes: [FactoryChange], fingerprint: String, lane: String, in factory: Factory
    ) async throws
        -> (yaml: String, problems: [String])
    {
        try await FactoryYnfReader.preview(
            changes, fingerprint: fingerprint, lane: lane, in: factory, with: try await editingYnf())
    }

    private func editingYnf() async throws -> FactoryYnf {
        guard let ynf = await ynf(), ynf.canEdit else {
            throw FactoryYnfReader.EditFailure(reason: "no_ynf", message: "")
        }
        return ynf
    }

    func retry(_ run: FactoryRun) async {
        guard retrying.insert(run.id).inserted else { return }
        defer { retrying.remove(run.id) }
        do {
            guard let ynf = await ynf() else { throw FactoryYnfReader.EditFailure(reason: "no_ynf", message: "") }
            try await FactoryYnfReader.retry(run, with: ynf.reading(run.config))
        } catch {
            var failure = error as? FactoryYnfReader.EditFailure
            failure?.subject = run.ticket.key
            failure?.isRetry = true
            editFailure = failure
        }
        while await !refresh(repositories: repositories) {}
    }

    /// The command that runs a lane in a terminal, when ynf is there to run it.
    func runCommand(lane: String, config: String?) async -> String? {
        guard let ynf = await ynf() else {
            runsFailure = Strings.Factories.editNoYnf
            return nil
        }
        return FactoryCommand.sweep(lane: lane, ynf: ynf.path, now: ynf.searchesNow, config: config)
    }

    func log(of run: FactoryRun) async -> String {
        guard let ynf = await ynf() else { return Strings.Factories.editNoYnf }
        return await FactoryYnfReader.log(of: run, with: ynf.reading(run.config))
    }

    private typealias Listing = Result<[FactoryRun], FactoryYnfReader.EditFailure>

    /// A config that can't be read keeps the tickets last read from it.
    private func apply(_ listings: [(config: String?, listing: Listing)]) {
        var all: [FactoryRun] = []
        var failures: [String: String] = [:]
        var defaultFailure: String?
        for (config, listing) in listings {
            switch listing {
            case .success(let listed): all += listed
            case .failure(let failure):
                all += runs.filter { $0.config == config }
                if let config { failures[config] = failure.message } else { defaultFailure = failure.message }
            }
        }
        if all != runs { runs = all }
        configFailures = failures
        runsFailure = defaultFailure
    }

    nonisolated private static func runs(
        with ynf: FactoryYnf?, configs: [FactoryYnfConfig]
    ) async -> [(config: String?, listing: Listing)] {
        guard let ynf else { return [(nil, .success([]))] }
        var listings: [(config: String?, listing: Listing)] = []
        for config in configs.map(\.file) {
            do {
                listings.append((config, .success(try await FactoryYnfReader.runs(with: ynf.reading(config)))))
            } catch let failure as FactoryYnfReader.EditFailure {
                listings.append((config, .failure(failure)))
            } catch {
                listings.append((config, .failure(.init(reason: nil, message: error.localizedDescription))))
            }
        }
        return listings
    }

    nonisolated private static func scan(_ repositories: [Repository], ynf: FactoryYnf?) async -> [Group] {
        var seen = Set<String>()
        let unique = repositories.filter { seen.insert(resolved($0.path)).inserted }
        let added = seen
        return await withTaskGroup(of: (Int, Group).self) { tasks in
            for (index, repository) in unique.enumerated() {
                tasks.addTask(priority: .userInitiated) {
                    let all = (try? await GitServiceShared.listWorktrees(repoPath: repository.path)) ?? []
                    let main = all.first(where: \.isMainWorktree)
                    var factories: [Factory] = []
                    // A worktree added as a repository is part of its main
                    // checkout's entry, when that is added too.
                    let path = resolved(repository.path)
                    if let main, resolved(main.path) != path, added.contains(resolved(main.path)),
                        all.contains(where: { resolved($0.path) == path })
                    {
                        return (index, Group(repository: repository, factories: []))
                    }
                    let isMain = main.map { resolved($0.path) == path } ?? false
                    factories = FactoryLoader.discover(
                        repoPath: repository.path,
                        worktrees: isMain ? worktrees(all, of: repository, added: added) : [])
                    if let ynf {
                        for index in factories.indices {
                            factories[index] = await FactoryYnfReader.read(factories[index], with: ynf)
                        }
                    }
                    for index in factories.indices where factories[index].branch == nil {
                        factories[index].checkoutBranch = all.first { resolved($0.path) == path }?.branch
                    }
                    return (index, Group(repository: repository, factories: factories))
                }
            }
            var found: [(Int, Group)] = []
            for await result in tasks where !result.1.factories.isEmpty { found.append(result) }
            return found.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    /// The other worktrees of a repository's main checkout.
    nonisolated private static func worktrees(
        _ all: [GitWorktree], of repository: Repository, added: Set<String>
    ) -> [FactoryLoader.Worktree] {
        // The folder TermQ puts worktrees in, chosen or by default.
        let own = [repository.path + "/.worktrees", repository.worktreeFolder].compactMap { $0 }.filter { !$0.isEmpty }
            .map { resolved($0) + "/" }
        return all.filter { !$0.isMainWorktree }
            .map { worktree in
                let path = resolved(worktree.path)
                return .init(
                    path: worktree.path, branch: worktree.branch ?? worktree.commitHash,
                    isScratch: !added.contains(path) && !own.contains(where: path.hasPrefix))
            }
    }

    nonisolated private static func resolved(_ path: String) -> String {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().path
    }
}

extension Factory {
    /// Its lanes, each with what selecting it in the list selects.
    var laneRows: [(selection: FactoryStore.Selection, lane: FactoryLane)] {
        lanes.map { (.init(factory: id, lane: $0.name), $0) }
    }
}
