import Foundation

/// The PATH the human's login shell ends up with.
///
/// Version managers (nvm, fnm, asdf, volta) add their folders in the shell's
/// startup files, and those folders name a version, so no fixed list finds
/// them. Asking the shell is the only answer that stays right.
public actor LoginShellPath {
    public static let shared = LoginShellPath()

    private let shell: String
    private let timeout: TimeInterval
    private let retryAfter: TimeInterval
    private var lookup: Task<String?, Never>?
    private var failedAt: Date?

    public init(
        shell: String = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh", timeout: TimeInterval = 10,
        retryAfter: TimeInterval = 300
    ) {
        self.retryAfter = retryAfter
        self.shell = shell
        self.timeout = timeout
    }

    /// Asked once, then remembered. Nil when the shell couldn't say; it is
    /// asked again after `retryAfter`, so a slow start doesn't last for good.
    public func value() async -> String? {
        if let failedAt, Date().timeIntervalSince(failedAt) < retryAfter { return nil }
        let task = lookup ?? Self.ask(shell: shell, timeout: timeout)
        lookup = task
        let path = await task.value
        if path == nil, lookup == task {
            lookup = nil
            failedAt = Date()
        }
        return path
    }

    /// `read` waits for the shell, so it runs off the cooperative pool.
    private static func ask(shell: String, timeout: TimeInterval) -> Task<String?, Never> {
        Task {
            await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(returning: read(shell: shell, timeout: timeout))
                }
            }
        }
    }

    /// Runs the shell as a login and interactive one, which reads every startup
    /// file. The answer goes to a file, not a pipe: startup files can print,
    /// and can leave a program running that holds a pipe open.
    private static func read(shell: String, timeout: TimeInterval) -> String? {
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("termq-path-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: output) }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: shell)
        process.arguments = ["-i", "-l", "-c", "printenv PATH > \"$TERMQ_PATH_OUTPUT\""]
        var environment = ProcessInfo.processInfo.environment
        environment["TERMQ_PATH_OUTPUT"] = output.path
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        guard (try? process.run()) != nil else { return nil }
        if exited.wait(timeout: .now() + timeout) == .timedOut {
            // An interactive shell ignores SIGTERM.
            kill(process.processIdentifier, SIGKILL)
            return nil
        }
        let path = (try? String(contentsOf: output, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return path?.isEmpty == false ? path : nil
    }
}
