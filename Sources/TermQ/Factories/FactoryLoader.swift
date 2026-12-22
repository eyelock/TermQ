import Foundation
import TermQShared
import Yams

/// Finds ynf factories in repository checkouts and reads them. Read-only, and
/// a file that can't be read is reported on the factory rather than hiding it.
enum FactoryLoader {
    /// Where ynf looks for a factory's files inside its folder, in its order.
    static let configFolders = [".agents/factory", ".ynh/ynf", ".ynm/ynf", ".ynf"]
    static let factoryFile = "factory.yaml"
    static let lanesFile = "lanes.yaml"
    /// The folder of a repository that holds several factories.
    static let factoriesFolder = "factories"

    /// The factory at the root of `repoPath`, then those in `factories/*` by name.
    static func discover(repoPath: String) -> [Factory] {
        let root = URL(fileURLWithPath: repoPath).standardizedFileURL
        let parent = root.appendingPathComponent(factoriesFolder)
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: parent.path)) ?? [])
            .filter { !$0.hasPrefix(".") }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        let nested = names.compactMap {
            load(folder: parent.appendingPathComponent($0), relativePath: "\(factoriesFolder)/\($0)")
        }
        return [load(folder: root, relativePath: ".")].compactMap { $0 } + nested
    }

    /// The factories in a repository's checkout, then those only its worktrees
    /// have, marked with their branch. One the checkout has too isn't repeated,
    /// nor is one that says the same in several worktrees. Scratch copies are last.
    static func discover(repoPath: String, worktrees: [Worktree]) -> [Factory] {
        let own = discover(repoPath: repoPath)
        let known = Set(own.map(\.relativePath))
        var added: [Factory] = []
        for worktree in worktrees.filter({ !$0.isScratch }) + worktrees.filter(\.isScratch) {
            for var factory in discover(repoPath: worktree.path) where !known.contains(factory.relativePath) {
                guard !added.contains(where: { $0.saysTheSame(as: factory) }) else { continue }
                if factory.relativePath == "." { factory.name = URL(fileURLWithPath: repoPath).lastPathComponent }
                factory.branch = worktree.branch
                factory.isScratch = worktree.isScratch
                added.append(factory)
            }
        }
        return own + added
    }

    struct Worktree: Equatable, Sendable {
        let path: String
        /// Its branch, or the commit when it is on none.
        let branch: String
        /// Whether it is outside the repository's own worktree folder.
        var isScratch = false
    }

    /// The factory kept in `folder`, or nil when there is none.
    static func load(folder: URL, relativePath: String) -> Factory? {
        let fileManager = FileManager.default
        let config = configFolders.map { folder.appendingPathComponent($0) }.first { candidate in
            [factoryFile, lanesFile].contains {
                fileManager.fileExists(atPath: candidate.appendingPathComponent($0).path)
            }
        }
        guard let config else { return nil }

        var factory = Factory(
            name: folder.lastPathComponent, path: folder.path, relativePath: relativePath, configPath: config.path)
        do {
            factory.harness = try harness(in: folder)
        } catch {
            factory.problems.append(
                FactoryProblem(file: HarnessManifestLayout.manifestFile, reason: reason(for: error)))
        }
        do {
            let file = try read(FactoryFile.self, from: config.appendingPathComponent(factoryFile))
            factory.title = file?.title?.nonEmpty
            factory.summary = file?.description?.nonEmpty
            factory.repos = file?.repos ?? []
        } catch {
            factory.problems.append(FactoryProblem(file: factoryFile, reason: reason(for: error)))
        }
        do {
            let file = try read(LanesFile.self, from: config.appendingPathComponent(lanesFile))
            factory.lanes = (file?.lanes ?? [:])
                .map { FactoryLane(name: $0.key, lane: $0.value, defaults: file?.defaults) }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        } catch {
            factory.problems.append(FactoryProblem(file: lanesFile, reason: reason(for: error)))
        }
        return factory
    }

    /// Decodes a YAML file; nil when it doesn't exist.
    private static func read<File: Decodable>(_ type: File.Type, from url: URL) throws -> File? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try YAMLDecoder().decode(type, from: Data(contentsOf: url))
    }

    private static func harness(in folder: URL) throws -> FactoryHarness? {
        guard let layout = HarnessManifestLayout.resolve(at: folder.path) else { return nil }
        let manifest = folder.appendingPathComponent(layout.dir)
            .appendingPathComponent(HarnessManifestLayout.manifestFile)
        guard FileManager.default.fileExists(atPath: manifest.path) else { return nil }
        return try JSONDecoder().decode(FactoryHarness.self, from: Data(contentsOf: manifest))
    }

    /// Where in the file the problem is and what it is, from the parser.
    private static func reason(for error: Error) -> String {
        guard let error = error as? DecodingError else {
            return (error as? YamlError).map { "\($0)" } ?? error.localizedDescription
        }
        let context: DecodingError.Context
        switch error {
        case .typeMismatch(_, let found), .valueNotFound(_, let found), .keyNotFound(_, let found),
            .dataCorrupted(let found):
            context = found
        @unknown default:
            return error.localizedDescription
        }
        if let underlying = context.underlyingError as? YamlError { return "\(underlying)" }
        let place = context.codingPath.map { $0.intValue.map { "[\($0)]" } ?? $0.stringValue }.joined(separator: ".")
        return place.isEmpty ? context.debugDescription : "\(place): \(context.debugDescription)"
    }
}

extension String {
    /// Nil for a value that says nothing.
    var nonEmpty: String? { isEmpty ? nil : self }
}
