import Foundation
import TermQShared

/// A harness a lane can name: a folder in the repository being worked on.
struct FactoryHarnessChoice: Equatable, Sendable, Identifiable {
    struct Focus: Equatable, Sendable, Decodable {
        let prompt: String?
        let profile: String?
    }

    /// As the lane names it: `.` or a path in the repository.
    let path: String
    let name: String
    var focuses: [String: Focus] = [:]
    var profiles: [String] = []
    var summary: String?
    /// Its checks that run a command, by name.
    var sensors: [String: String] = [:]

    var id: String { path }

    private struct Manifest: Decodable {
        struct Empty: Decodable {}
        struct Sensor: Decodable {
            struct Source: Decodable { let command: String? }
            let source: Source?
        }

        let name: String
        let focuses: [String: Focus]?
        let profiles: [String: Empty]?
        let description: String?
        let sensors: [String: Sensor]?
    }

    /// The harness in `folder`, or nil when there is none ynh will run.
    static func read(folder: URL, as path: String) -> FactoryHarnessChoice? {
        let manifest = folder.appendingPathComponent(HarnessManifestLayout.canonicalDir)
            .appendingPathComponent(HarnessManifestLayout.manifestFile)
        guard let data = try? Data(contentsOf: manifest),
            let found = try? JSONDecoder().decode(Manifest.self, from: data)
        else { return nil }
        return .init(
            path: path, name: found.name, focuses: found.focuses ?? [:],
            profiles: (found.profiles ?? [:]).keys.sorted(), summary: found.description,
            sensors: (found.sensors ?? [:]).compactMapValues { $0.source?.command })
    }

    /// The harnesses in a repository: at its root, and up to two folders down.
    static func all(in root: URL) -> [FactoryHarnessChoice] {
        func folders(_ url: URL) -> [String] {
            ((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? [])
                .filter { !$0.hasPrefix(".") }.sorted()
        }
        var paths = ["."]
        for first in folders(root) {
            paths.append(first)
            paths += folders(root.appendingPathComponent(first)).map { "\(first)/\($0)" }
        }
        return paths.compactMap { read(folder: $0 == "." ? root : root.appendingPathComponent($0), as: $0) }
    }

    /// What a harness is made of, so copying one that sits at the top of a
    /// repository doesn't copy the repository.
    private static let parts = [
        ".agents/harness", "skills", "agents", "rules", "commands", "hooks", "scripts", "AGENTS.md",
        "instructions.md",
    ]

    /// Whether a relative path stays under `root` once symlinks are followed.
    static func isInside(_ path: String, of root: URL) -> Bool {
        let parts = path.split(separator: "/").map(String.init)
        guard !path.hasPrefix("/"), !parts.isEmpty, !parts.contains(".."), parts != ["."] else { return false }
        let top = root.resolvingSymlinksInPath().path
        var folder = root
        for part in parts {
            folder.appendPathComponent(part)
            if let target = try? FileManager.default.destinationOfSymbolicLink(atPath: folder.path) {
                let resolved = URL(fileURLWithPath: target, relativeTo: folder.deletingLastPathComponent())
                    .resolvingSymlinksInPath().path
                if resolved != top && !resolved.hasPrefix(top + "/") { return false }
            }
        }
        return true
    }

    /// Copies an installed harness into a repository: all of it, or nothing.
    static func copy(from source: URL, to destination: URL) throws {
        let files = FileManager.default
        guard !files.fileExists(atPath: destination.path) else { throw CocoaError(.fileWriteFileExists) }
        let parent = destination.deletingLastPathComponent()
        try files.createDirectory(at: parent, withIntermediateDirectories: true)
        let partial = parent.appendingPathComponent(".copying-\(UUID().uuidString)")
        defer { try? files.removeItem(at: partial) }
        for part in parts where files.fileExists(atPath: source.appendingPathComponent(part).path) {
            let target = partial.appendingPathComponent(part)
            try files.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try files.copyItem(at: source.appendingPathComponent(part), to: target)
        }
        try files.moveItem(at: partial, to: destination)
    }
}

/// What the editor's pickers offer, gathered from what TermQ already knows.
struct FactoryEditorSources: Sendable {
    /// The checkout of the repository the lane works on, when TermQ has it.
    var root: URL?
    /// `owner/name` of the repositories the factory works on.
    var repositories: [String] = []
    var harnesses: [FactoryHarnessChoice] = []
    var installed: [Harness] = []
    var vendors: [String] = []
    /// The models other lanes name, by vendor.
    var models: [String: Set<String>] = [:]
    var variables: [String] = []

    /// The label names of a repository, from `gh`; empty when it can't say.
    static func labels(of repository: String, gh: String) async -> [String] {
        struct Label: Decodable { let name: String }
        let environment = ProcessInfo.processInfo.environment
            .merging(await ToolEnvironment.environment(for: gh)) { $1 }
        guard
            let result = try? await CommandRunner.run(
                executable: gh,
                arguments: ["label", "list", "--repo", repository, "--limit", "200", "--json", "name"],
                environment: environment),
            result.didSucceed,
            let labels = try? JSONDecoder().decode([Label].self, from: Data(result.stdout.utf8))
        else { return [] }
        return labels.map(\.name).sorted()
    }

    /// How many items a search finds on the repository's server; nil when gh
    /// can't run it.
    static func matches(of query: String, host: String, gh: String) async -> Int? {
        let environment = ProcessInfo.processInfo.environment
            .merging(await ToolEnvironment.environment(for: gh)) { $1 }
        guard
            let result = try? await CommandRunner.run(
                executable: gh,
                arguments: [
                    "api", "--hostname", host, "-X", "GET", "search/issues", "-f", "q=\(query)", "-F", "per_page=1",
                    "--jq", ".total_count",
                ],
                environment: environment),
            result.didSucceed
        else { return nil }
        return Int(result.stdout.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Saves a prompt in a harness folder, as `ynh focus add` does.
    static func addFocus(
        name: String, prompt: String, profile: String, harness folder: URL, ynh: String
    ) async throws {
        var arguments = ["focus", "add", folder.path, name, prompt]
        if !profile.isEmpty { arguments += ["--profile", profile] }
        let environment = ProcessInfo.processInfo.environment
            .merging(await ToolEnvironment.environment(for: ynh)) { $1 }
        let result = try await CommandRunner.run(executable: ynh, arguments: arguments, environment: environment)
        guard result.didSucceed else {
            throw FactoryYnfReader.EditFailure(reason: nil, message: result.stderr.nonEmpty ?? result.stdout)
        }
    }
}

/// What the lane should do beyond the ticket, and the harness files to write.
struct FactoryAgentDraft: Equatable, Sendable {
    enum Mode: Sendable {
        case focus, prompt, ticket
    }

    var mode = Mode.ticket
    var promptName = ""
    var prompt = ""
    var profile = ""
    /// An installed harness to copy into the repository on saving, and where.
    var copySource: URL?
    var copyPath = ""

    var isPromptReady: Bool {
        promptName.range(of: "^[a-z][a-z0-9_-]*$", options: .regularExpression) != nil
            && !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The form as it would be saved.
    func applied(to form: FactoryLaneForm) -> FactoryLaneForm {
        var form = form
        let focus = ["run", "ynh", "focus"].joined(separator: "\u{1}")
        let profileField = ["run", "ynh", "profile"].joined(separator: "\u{1}")
        switch mode {
        case .focus: break
        case .ticket: form.texts[focus] = ""
        case .prompt:
            form.texts[focus] = promptName
            // The new focus carries the profile.
            form.texts[profileField] = ""
        }
        return form
    }
}
