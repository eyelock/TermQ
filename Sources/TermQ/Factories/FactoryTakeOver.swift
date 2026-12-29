import Foundation
import TermQShared

/// Gives a person the branch ynf was working on, in a worktree of its own, so
/// nothing already checked out moves.
enum FactoryTakeOver {
    enum Failure: Error, Equatable {
        /// None of the added repositories is the ticket's.
        case noRepository
    }

    static func directory(for run: FactoryRun, in repositories: [FactoryStore.Repository]) async throws -> String {
        let wanted = FactoryRepositoryName("\(run.forge)/\(run.repo)")
        for repository in repositories {
            let remote = try? await GitServiceShared.runGitCommand(
                repoPath: repository.path, args: ["remote", "get-url", "origin"])
            guard remote.flatMap(FactoryRepositoryName.init(remote:))?.isSame(as: wanted) == true else { continue }
            guard let branch = run.branch else { break }
            return try await worktree(
                of: branch, repository: repository.path,
                folder: repository.worktreeFolder ?? repository.path + "/.worktrees")
        }
        throw Failure.noRepository
    }

    /// The worktree the branch is already in, else a new one of it as `origin` has it.
    static func worktree(of branch: String, repository: String, folder: String) async throws -> String {
        let existing = try await GitServiceShared.listWorktrees(repoPath: repository)
        if let found = existing.first(where: { $0.branch == branch }) { return found.path }
        // `--` keeps a name that starts like an option from being read as one.
        _ = try await GitServiceShared.runGitCommand(repoPath: repository, args: ["fetch", "origin", "--", branch])
        let path = URL(fileURLWithPath: folder).appendingPathComponent(branch).path
        try await GitServiceShared.checkoutBranchAsWorktree(
            repoPath: repository, branch: branch, worktreePath: path)
        return path
    }
}
