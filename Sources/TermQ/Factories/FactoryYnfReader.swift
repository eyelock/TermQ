import Foundation
import TermQShared

/// An installed ynf that can show a factory's files.
struct FactoryYnf: Sendable {
    let path: String
    var runner: any YNHCommandRunner = LiveYNHCommandRunner()

    /// The features `ynf version` must list.
    static let features = ["lanes-show-file", "factory-show-file"]
    /// Whether it can also change a lanes file.
    var canEdit = false
    /// Runs a command that reads what it is told on standard input.
    var send:
        @Sendable (_ executable: String, _ arguments: [String], _ input: Data) async throws
            -> CommandRunner.Result = {
                try await CommandRunner.run(executable: $0, arguments: $1, input: $2)
            }
    static let editFeature = "lanes-edit"
    /// Whether its `sweep` takes `--now`.
    var searchesNow = false
    static let nowFeature = "tracker-intake"
    /// The config file the ticket commands read; nil for ynf's default.
    var config: String?

    func reading(_ config: String?) -> FactoryYnf {
        var ynf = self
        ynf.config = config
        return ynf
    }
}

/// Takes what a factory's files say from `ynf lanes show` and `ynf factory
/// show`, so TermQ applies ynf's rules rather than its own copy of them. A
/// file ynf can't show keeps what `FactoryLoader` read.
enum FactoryYnfReader {
    /// A problem, note or unchecked item. The code is stable; the message is English.
    struct Finding: Decodable {
        let code: String
        let path: String
        let message: String
    }

    // What ynf shows of a file keeps wrong values as they are, so each part is
    // decoded on its own: a value TermQ can't read must not lose the problems.
    private struct Lanes: Decodable {
        struct Lane: Decodable {
            let effective: LaneSettings?

            enum CodingKeys: String, CodingKey { case effective }

            init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                effective = try? container.decode(LaneSettings.self, forKey: .effective)
            }
        }

        let fingerprint: String?
        let lanes: [String: Lane]
        let problems: [Finding]?
        let notChecked: [Finding]?

        enum CodingKeys: String, CodingKey {
            case fingerprint, lanes, problems
            case notChecked = "not_checked"
        }
    }

    private struct Shown: Decodable {
        let set: FactoryFile?
        let problems: [Finding]?

        enum CodingKeys: String, CodingKey { case set, problems }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            set = try? container.decode(FactoryFile.self, forKey: .set)
            problems = try container.decodeIfPresent([Finding].self, forKey: .problems)
        }
    }

    static func read(_ factory: Factory, with ynf: FactoryYnf) async -> Factory {
        var factory = factory
        let config = URL(fileURLWithPath: factory.configPath)
        if let shown = await show(Shown.self, "factory", config.appendingPathComponent(FactoryLoader.factoryFile), ynf)
        {
            if let set = shown.set {
                factory.title = set.title?.nonEmpty
                factory.summary = set.description?.nonEmpty
                factory.repos = set.repos ?? []
            }
            factory.replaceProblems(of: FactoryLoader.factoryFile, with: shown.problems ?? [])
        }
        if let shown = await show(Lanes.self, "lanes", config.appendingPathComponent(FactoryLoader.lanesFile), ynf) {
            let mayOverride = (shown.notChecked ?? []).contains { $0.code == "incomplete_lane" }
            let problems = shown.problems ?? []
            var expected: Set<String> = []
            let read = factory.lanes
            factory.lanes = shown.lanes
                .map { name, lane in
                    var result =
                        lane.effective.map { FactoryLane(name: name, lane: $0, defaults: nil) }
                        ?? read.first { $0.name == name }
                        ?? FactoryLane(name: name, lane: LaneSettings(), defaults: nil)
                    // A lane with neither a kind nor outcomes is taken to
                    // override one in the configuration repository, so lacking
                    // those is not a mistake. Anything else it lacks still is.
                    let missing = Set(problems.filter { $0.code == "missing" }.map(\.path))
                    let prefix = FactoryYnfReader.Finding.path(of: name)
                    if mayOverride && missing.isSuperset(of: [prefix + "/kind", prefix + "/when"]) {
                        result.isOverride = true
                        expected.formUnion(["kind", "intake", "run", "when"].map { "\(prefix)/\($0)" })
                    }
                    return result
                }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            factory.lanesFingerprint = ynf.canEdit ? shown.fingerprint : nil
            factory.replaceProblems(
                of: FactoryLoader.lanesFile,
                with: problems.filter { !($0.code == "missing" && expected.contains($0.path)) })
        }
        return factory
    }

    /// Why ynf didn't save a change.
    struct EditFailure: Error, Equatable, Decodable {
        /// `stale_file`, `unsupported` and so on; nil when ynf couldn't be run.
        let reason: String?
        let message: String
        /// The factory and lane the change was for.
        var subject: String?
        /// Whether it was a retry of a ticket that failed, not an edit.
        var isRetry = false

        enum CodingKeys: String, CodingKey { case reason, message, subject }
    }

    private struct Failed: Decodable {
        let error: EditFailure
    }

    /// Turns a lane on or off in `lanes.yaml`. ynf changes only that line, and
    /// refuses when the file is no longer the one `factory` was read from.
    static func setEnabled(
        _ enabled: Bool, lane: String, in factory: Factory, with ynf: FactoryYnf
    ) async throws {
        guard let fingerprint = factory.lanesFingerprint else { return }
        let file = URL(fileURLWithPath: factory.configPath).appendingPathComponent(FactoryLoader.lanesFile)
        let result: CommandRunner.Result
        do {
            result = try await ynf.runner.run(
                executable: ynf.path,
                arguments: [
                    "--format", "json", "lanes", "set", lane, "enabled=\(enabled)", "--file", file.path,
                    "--expect", fingerprint,
                ])
        } catch {
            throw EditFailure(reason: nil, message: error.localizedDescription)
        }
        guard !result.didSucceed else { return }
        throw (try? JSONDecoder().decode(Failed.self, from: Data(result.stdout.utf8)))?.error
            ?? EditFailure(reason: nil, message: result.stderr)
    }

    private struct Values: Decodable {
        struct Lane: Decodable {
            let set: FactoryValue?
            let effective: FactoryValue?
        }

        let fingerprint: String
        let lanes: [String: Lane]
    }

    /// A lane's settings, to edit.
    static func form(lane: String, in factory: Factory, with ynf: FactoryYnf) async throws -> FactoryLaneForm {
        let file = URL(fileURLWithPath: factory.configPath).appendingPathComponent(FactoryLoader.lanesFile)
        let output = try await output(["--format", "json", "lanes", "show", "--file", file.path], ynf)
        let values = try JSONDecoder().decode(Values.self, from: Data(output.utf8))
        guard let found = values.lanes[lane] else { throw EditFailure(reason: "stale_file", message: "") }
        return FactoryLaneForm(
            lane: lane, fingerprint: values.fingerprint, set: found.set ?? .object([:]),
            effective: found.effective ?? .object([:]))
    }

    private struct Saved: Decodable {
        struct Notice: Decodable {
            let message: String
        }

        let notices: [Notice]?
    }

    /// Makes all the changes or none, and returns ynf's notes about them.
    static func edit(
        _ changes: [FactoryChange], fingerprint: String, in factory: Factory, with ynf: FactoryYnf
    ) async throws -> [String] {
        let file = URL(fileURLWithPath: factory.configPath).appendingPathComponent(FactoryLoader.lanesFile)
        let result: CommandRunner.Result
        do {
            result = try await ynf.send(
                ynf.path,
                ["--format", "json", "lanes", "edit", "--file", file.path, "--expect", fingerprint],
                try Self.body(of: changes))
        } catch {
            throw EditFailure(reason: nil, message: error.localizedDescription)
        }
        guard result.didSucceed else {
            throw (try? JSONDecoder().decode(Failed.self, from: Data(result.stdout.utf8)))?.error
                ?? EditFailure(reason: nil, message: result.stderr)
        }
        let saved = try? JSONDecoder().decode(Saved.self, from: Data(result.stdout.utf8))
        return (saved?.notices ?? []).map(\.message)
    }

    /// A lane's YAML as saving `changes` would leave it. ynf makes the changes
    /// to a throwaway copy, so the text is its own and the file isn't touched.
    static func preview(
        _ changes: [FactoryChange], fingerprint: String, lane: String, in factory: Factory, with ynf: FactoryYnf
    ) async throws -> (yaml: String, problems: [String]) {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appendingPathComponent("factory-preview-\(UUID().uuidString)")
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: folder) }
        let copy = folder.appendingPathComponent(FactoryLoader.lanesFile)
        // The bytes, not the file: copying a symlink would leave ynf editing the original.
        try Data(
            contentsOf: URL(fileURLWithPath: factory.configPath).appendingPathComponent(FactoryLoader.lanesFile)
        ).write(to: copy)
        if !changes.isEmpty {
            var scratch = factory
            scratch.configPath = folder.path
            _ = try await edit(changes, fingerprint: fingerprint, in: scratch, with: ynf)
        }
        let shown = await show(Lanes.self, "lanes", copy, ynf)
        // A lane overriding one in the configuration repository may lack settings.
        let partial = (shown?.notChecked ?? []).contains { $0.code == "incomplete_lane" }
        guard let shown else {
            throw EditFailure(reason: nil, message: Strings.Factories.checkNotRun)
        }
        let problems = (shown.problems ?? [])
            .filter { $0.path.hasPrefix(Finding.path(of: lane) + "/") && !(partial && $0.code == "missing") }
            .map { "\($0.path): \($0.message)" }
        return (FactoryLaneYaml.excerpt(lane: lane, of: try String(contentsOf: copy, encoding: .utf8)), problems)
    }

    /// ynf reads each value as YAML, which has no `\/`, so slashes stay bare.
    static func body(of changes: [FactoryChange]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        return try encoder.encode(changes)
    }

    private struct Items: Decodable {
        /// Null when there are none.
        let items: [FactoryRun]?
    }

    /// The tickets ynf knows about.
    static func runs(with ynf: FactoryYnf) async throws -> [FactoryRun] {
        let output = try await output(["--format", "json", "items", "ls"], ynf)
        return (try JSONDecoder().decode(Items.self, from: Data(output.utf8)).items ?? []).map {
            var run = $0
            run.config = ynf.config
            return run
        }
    }

    /// Everything ynf decided and did about a ticket.
    static func log(of run: FactoryRun, with ynf: FactoryYnf) async -> String {
        do {
            return try await output(["items", "log", run.key], ynf)
        } catch {
            return (error as? EditFailure)?.message ?? error.localizedDescription
        }
    }

    /// Puts a ticket back to ready, for the next sweep.
    static func retry(_ run: FactoryRun, with ynf: FactoryYnf) async throws {
        _ = try await output(["items", "retry", run.key], ynf)
    }

    /// What a command prints; ynf's own message when it fails.
    private static func output(_ arguments: [String], _ ynf: FactoryYnf) async throws -> String {
        // The item commands sign in to the forge, through `gh` if need be, so
        // they need more than the PATH an app is started with.
        let environment = ProcessInfo.processInfo.environment
            .merging(await ToolEnvironment.environment(for: ynf.path)) { $1 }
        let result: CommandRunner.Result
        do {
            let chosen = ynf.config.map { ["--config", $0] } ?? []
            result = try await ynf.runner.run(
                executable: ynf.path, arguments: chosen + arguments, environment: environment)
        } catch {
            throw EditFailure(reason: nil, message: error.localizedDescription)
        }
        guard result.didSucceed else {
            throw EditFailure(reason: nil, message: result.stderr.nonEmpty ?? result.stdout)
        }
        return result.stdout
    }

    private static func show<Output: Decodable>(
        _ type: Output.Type, _ noun: String, _ file: URL, _ ynf: FactoryYnf
    ) async -> Output? {
        guard FileManager.default.fileExists(atPath: file.path),
            let result = try? await ynf.runner.run(
                executable: ynf.path, arguments: ["--format", "json", noun, "show", "--file", file.path]),
            result.didSucceed
        else { return nil }
        return try? JSONDecoder().decode(type, from: Data(result.stdout.utf8))
    }
}

extension FactoryYnfReader.Finding {
    /// The path ynf gives a lane, as a JSON Pointer.
    static func path(of lane: String) -> String {
        "/lanes/" + lane.replacingOccurrences(of: "~", with: "~0").replacingOccurrences(of: "/", with: "~1")
    }
}

extension Factory {
    /// Puts what ynf finds wrong in a file in place of what TermQ made of it.
    fileprivate mutating func replaceProblems(of file: String, with found: [FactoryYnfReader.Finding]) {
        problems.removeAll { $0.file == file }
        guard !found.isEmpty else { return }
        let lines = found.map { $0.path.isEmpty ? $0.message : "\($0.path): \($0.message)" }
        problems.append(FactoryProblem(file: file, reason: lines.joined(separator: "\n"), isInvalid: true))
    }
}
