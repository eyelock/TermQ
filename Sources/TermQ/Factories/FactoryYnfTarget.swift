import Foundation
import Yams

/// The factory the installed ynf is set to run, from its config file, so the
/// list can show that branch of it first.
struct FactoryYnfTarget: Equatable, Sendable, Decodable {
    /// `owner/name`, or with its host.
    let repo: String
    var path: String?
    var ref: String?

    /// Where ynf looks for its config file in the home folder, in its order.
    static func read(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> FactoryYnfTarget? {
        struct Config: Decodable { let factory: FactoryYnfTarget? }
        for folder in FactoryLoader.configFolders {
            let file = home.appendingPathComponent(folder).appendingPathComponent("config.yaml")
            guard let data = try? Data(contentsOf: file) else { continue }
            return (try? YAMLDecoder().decode(Config.self, from: data))?.factory
        }
        return nil
    }

    func runs(_ factory: Factory, in repository: String) -> Bool {
        let folder = URL(fileURLWithPath: repository).lastPathComponent
        let wanted = path.map { $0.hasSuffix("/") ? String($0.dropLast()) : $0 } ?? "."
        return repo.split(separator: "/").last.map(String.init) == folder
            && factory.relativePath == (wanted.isEmpty ? "." : wanted) && factory.onBranch == ref
    }
}
