import Foundation
import Yams

/// The factory the installed ynf is set to run, from its config file, so the
/// list can show that branch of it first.
struct FactoryYnfTarget: Equatable, Sendable, Decodable {
    /// `owner/name`, or with its host.
    let repo: String
    var path: String?
    var ref: String?

    func runs(_ factory: Factory, in repository: String) -> Bool {
        names(factory, in: repository) && factory.onBranch == ref
    }

    /// Whether it points at this factory, on any branch.
    func names(_ factory: Factory, in repository: String) -> Bool {
        let folder = URL(fileURLWithPath: repository).lastPathComponent
        let wanted = path.map { $0.hasSuffix("/") ? String($0.dropLast()) : $0 } ?? "."
        return repo.split(separator: "/").last.map(String.init) == folder
            && factory.relativePath == (wanted.isEmpty ? "." : wanted)
    }
}

/// One of ynf's config files. Each names a factory and keeps its own tickets.
struct FactoryYnfConfig: Equatable, Sendable {
    /// Nil for the one ynf reads unasked, so its commands name no file.
    var file: String?
    var factory: FactoryYnfTarget?

    /// The default first, then the other YAML files beside it, by name. ynf's
    /// config folders are looked in in its order.
    static func all(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [FactoryYnfConfig] {
        struct Config: Decodable {
            let version: Int?
            let factory: FactoryYnfTarget?
        }
        func read(_ url: URL) -> Config? {
            (try? Data(contentsOf: url)).flatMap { try? YAMLDecoder().decode(Config.self, from: $0) }
        }
        var found: [FactoryYnfConfig] = []
        var others: [FactoryYnfConfig] = []
        var hasDefault = false
        for folder in FactoryLoader.configFolders {
            let directory = home.appendingPathComponent(folder)
            let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
            for name in names.sorted() where name.hasSuffix(".yaml") {
                let url = directory.appendingPathComponent(name)
                if name == "config.yaml", !hasDefault {
                    hasDefault = true
                    found.append(.init(file: nil, factory: read(url)?.factory))
                } else if name != "config.yaml", let factory = read(url)?.factory {
                    others.append(.init(file: url.path, factory: factory))
                }
            }
        }
        // Without a default, ynf still runs on its own settings.
        return (found.isEmpty ? [.init(file: nil, factory: nil)] : found) + others
    }

    /// The one that runs a factory: one naming the branch looked at, else the
    /// first naming the factory, else a default that names none, which works
    /// from each repository's own files. Nil when there is no such config.
    static func running(
        _ factory: Factory, in repository: String, of configs: [FactoryYnfConfig]
    ) -> FactoryYnfConfig? {
        configs.first { $0.factory?.runs(factory, in: repository) == true }
            ?? configs.first { $0.factory?.names(factory, in: repository) == true }
            ?? configs.first { $0.file == nil && $0.factory == nil }
    }
}
