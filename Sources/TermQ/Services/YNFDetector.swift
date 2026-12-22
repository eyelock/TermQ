import Foundation
import TermQShared

/// Whether `ynf`, the factory tool, is installed.
enum YNFStatus: Equatable, Sendable {
    case missing
    case ready(ynfPath: String)
}

/// Finds the `ynf` binary and asks it for its version.
///
/// Mirrors `YNHDetector`. Running `ynf version` needs no configuration, so this says only that the
/// tool is there, not that a factory is set up.
@MainActor
final class YNFDetector: ObservableObject {
    static let shared = YNFDetector()

    @Published private(set) var status: YNFStatus = .missing
    @Published private(set) var version: String?

    private let candidates: [String]

    /// GUI apps don't inherit the shell's `$PATH`, so the usual places are checked by name, ynf's
    /// own install folder first.
    init(
        candidates: [String] = [
            "\(NSHomeDirectory())/.ynf/bin/ynf",
            "/opt/homebrew/bin/ynf",
            "/usr/local/bin/ynf",
        ]
    ) {
        self.candidates = candidates
    }

    func detect() async {
        guard let path = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            status = .missing
            version = nil
            return
        }
        version = await Self.fetchVersion(ynfPath: path)
        status = .ready(ynfPath: path)
    }

    private struct VersionInfo: Decodable {
        let version: String
    }

    /// `--format` is one of ynf's global flags, so it goes before the command.
    private static func fetchVersion(ynfPath: String) async -> String? {
        guard
            let result = try? await CommandRunner.run(
                executable: ynfPath, arguments: ["--format", "json", "version"]),
            result.didSucceed
        else { return nil }
        return try? JSONDecoder().decode(VersionInfo.self, from: Data(result.stdout.utf8)).version
    }
}
