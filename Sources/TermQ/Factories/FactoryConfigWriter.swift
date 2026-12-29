import Foundation
import TermQShared

/// Writes the ynf config that lets a factory be run from this machine.
enum FactoryConfigWriter {
    enum Failure: Error, Equatable {
        /// No `origin` that names a repository on a server.
        case noRemote
        /// ynf reads the factory from there, so its branch has to be on it.
        case notPushed(branch: String)
    }

    /// A new file beside ynf's own, with its own tickets and working folder.
    /// An existing file is never written over.
    static func write(
        _ factory: Factory, repository: String,
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) async throws -> URL {
        let remote = try? await GitServiceShared.runGitCommand(
            repoPath: repository, args: ["remote", "get-url", "origin"])
        guard let name = remote.flatMap(FactoryRepositoryName.init(remote:)) else { throw Failure.noRemote }
        let branch = factory.onBranch ?? ""
        let pushed = try? await GitServiceShared.runGitCommand(
            repoPath: repository, args: ["rev-parse", "--verify", "--quiet", "refs/remotes/origin/\(branch)"])
        guard !branch.isEmpty, pushed != nil else { throw Failure.notPushed(branch: branch) }

        let manager = FileManager.default
        let folders = FactoryLoader.configFolders.map { home.appendingPathComponent($0) }
        let directory =
            folders.first { manager.fileExists(atPath: $0.appendingPathComponent("config.yaml").path) }
            ?? home.appendingPathComponent(".ynf")
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)

        let base = slug(factory.relativePath == "." ? name.name : factory.relativePath)
        var id = base
        var next = 2
        while manager.fileExists(atPath: directory.appendingPathComponent("config-\(id).yaml").path) {
            id = "\(base)-\(next)"
            next += 1
        }
        let file = directory.appendingPathComponent("config-\(id).yaml")
        let repo = name.host == "github.com" ? name.name : "\(name.host)/\(name.name)"
        let text = text(repo: repo, path: factory.relativePath, ref: branch, id: id)
        try Data(text.utf8).write(to: file, options: .withoutOverwriting)
        return file
    }

    /// The last part of a path or name, as a file name can hold it.
    static func slug(_ text: String) -> String {
        let last = text.split(separator: "/").last.map(String.init) ?? ""
        let kept = last.map { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") ? $0 : "-" }
        let slug = String(kept).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return slug.isEmpty ? "factory" : slug.lowercased()
    }

    static func text(repo: String, path: String, ref: String, id: String) -> String {
        // A JSON string is a YAML string, whatever the name holds.
        func quoted(_ value: String) -> String {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .withoutEscapingSlashes
            let encoded = (try? encoder.encode(value)).flatMap { String(bytes: $0, encoding: .utf8) }
            return encoded ?? "\"\""
        }
        var lines = [
            "# yaml-language-server: $schema=https://eyelock.github.io/ynf/schema/config.schema.json",
            "version: 1",
            "factory:",
            "  repo: \(quoted(repo))",
        ]
        if path != "." { lines.append("  path: \(quoted(path))") }
        lines += [
            "  ref: \(quoted(ref))",
            "memory:",
            "  provider: none",
            "store: sqlite://state-\(id).db",
            "work_dir: work-\(id)",
        ]
        return lines.joined(separator: "\n") + "\n"
    }
}
