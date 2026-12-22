import Foundation

/// The factories in the repositories added to TermQ, for the Factories tab.
@MainActor
final class FactoryStore: ObservableObject {
    static let shared = FactoryStore()

    struct Repository: Equatable, Sendable {
        let name: String
        let path: String
    }

    /// One repository's factories. Repositories without any have no group.
    struct Group: Equatable, Sendable, Identifiable {
        let repository: Repository
        let factories: [Factory]

        var id: String { repository.path }
    }

    @Published private(set) var groups: [Group] = []
    @Published private(set) var isLoading = false
    /// The factory whose details are open.
    @Published var selectedId: Factory.ID?

    /// The terminal set aside while a factory's details are open.
    var cardBeforeFactory: UUID?

    private var generation = 0

    var selected: Factory? {
        guard let selectedId else { return nil }
        return groups.lazy.flatMap(\.factories).first { $0.id == selectedId }
    }

    /// Closes the details without going back to the terminal set aside for them.
    func closeToBoard() {
        cardBeforeFactory = nil
        selectedId = nil
    }

    /// Reads the factories again. The latest call wins when several overlap.
    func refresh(repositories: [Repository]) async {
        generation += 1
        let current = generation
        isLoading = true
        let found = await Task.detached(priority: .userInitiated) { Self.scan(repositories) }.value
        guard current == generation else { return }
        isLoading = false
        if found != groups { groups = found }
        if selected == nil { selectedId = nil }
    }

    nonisolated private static func scan(_ repositories: [Repository]) -> [Group] {
        var seen = Set<String>()
        return repositories.compactMap { repository in
            let path = URL(fileURLWithPath: repository.path).standardizedFileURL.path
            guard seen.insert(path).inserted else { return nil }
            let factories = FactoryLoader.discover(repoPath: path)
            return factories.isEmpty ? nil : Group(repository: repository, factories: factories)
        }
    }
}
