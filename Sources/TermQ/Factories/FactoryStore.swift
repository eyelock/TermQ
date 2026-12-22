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

    @Published private(set) var groups: [Group] = []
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
    /// Why the last change wasn't saved, until it has been shown.
    @Published var editFailure: FactoryYnfReader.EditFailure?

    /// The installed ynf, when it can show a factory's files.
    private let ynf: @MainActor () async -> FactoryYnf?

    init(ynf: @escaping @MainActor () async -> FactoryYnf? = FactoryStore.installedYnf) {
        self.ynf = ynf
    }

    static func installedYnf() async -> FactoryYnf? {
        let detector = YNFDetector.shared
        await detector.detect()
        guard case .ready(let path) = detector.status,
            FactoryYnf.features.allSatisfy(detector.features.contains)
        else { return nil }
        return FactoryYnf(path: path, canEdit: detector.features.contains(FactoryYnf.editFeature))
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
        let found = await Self.scan(repositories, ynf: await ynf())
        guard current == generation else { return false }
        isLoading = false
        if found != groups { groups = found }
        if let selected {
            if let lane = selection?.lane, !selected.lanes.contains(where: { $0.name == lane }) {
                selection?.lane = nil
            }
        } else {
            selection = nil
        }
        return true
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

    nonisolated private static func scan(_ repositories: [Repository], ynf: FactoryYnf?) async -> [Group] {
        var seen = Set<String>()
        let unique = repositories.filter { seen.insert(resolved($0.path)).inserted }
        let added = seen
        return await withTaskGroup(of: (Int, Group).self) { tasks in
            for (index, repository) in unique.enumerated() {
                tasks.addTask(priority: .userInitiated) {
                    let worktrees = await worktrees(of: repository, excluding: added)
                    var factories = FactoryLoader.discover(repoPath: repository.path, worktrees: worktrees)
                    if let ynf {
                        for index in factories.indices {
                            factories[index] = await FactoryYnfReader.read(factories[index], with: ynf)
                        }
                    }
                    return (index, Group(repository: repository, factories: factories))
                }
            }
            var found: [(Int, Group)] = []
            for await result in tasks where !result.1.factories.isEmpty { found.append(result) }
            return found.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    /// The other worktrees of a repository's main checkout. A worktree added as
    /// a repository itself is listed there, and has none of its own.
    nonisolated private static func worktrees(
        of repository: Repository, excluding added: Set<String>
    ) async -> [FactoryLoader.Worktree] {
        guard let all = try? await GitServiceShared.listWorktrees(repoPath: repository.path),
            let main = all.first(where: \.isMainWorktree), resolved(main.path) == resolved(repository.path)
        else { return [] }
        // The folder TermQ puts worktrees in, chosen or by default.
        let own = [repository.path + "/.worktrees", repository.worktreeFolder].compactMap { $0 }.filter { !$0.isEmpty }
            .map { resolved($0) + "/" }
        return all.filter { !$0.isMainWorktree && !added.contains(resolved($0.path)) }
            .map { worktree in
                let path = resolved(worktree.path)
                return .init(
                    path: worktree.path, branch: worktree.branch ?? worktree.commitHash,
                    isScratch: !own.contains(where: path.hasPrefix))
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
