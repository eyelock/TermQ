import Foundation
import TermQShared

private enum HarnessDetailError: Error {
    case missingYnd
}

private struct YNHErrorResponse: Decodable {
    struct Body: Decodable {
        let code: String?
        let message: String?
    }
    let error: Body
}

/// Extract a human-readable message from YNH stderr output.
/// YNH emits `{"error":{"code":"...","message":"..."}}` on failure.
/// Falls back to the raw trimmed string if the JSON shape doesn't match.
/// Returns nil when stderr is empty.
func ynhErrorMessage(from stderr: String) -> String? {
    let trimmed = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    if let data = trimmed.data(using: .utf8),
        let parsed = try? JSONDecoder().decode(YNHErrorResponse.self, from: data)
    {
        let msg = [parsed.error.message, parsed.error.code]
            .compactMap { $0?.isEmpty == false ? $0 : nil }
            .first
        if let msg { return msg }
    }
    return trimmed
}

/// Repository for querying installed harnesses via `ynh ls --format json`
/// and fetching full detail via `ynh info` + `ynd compose`.
///
/// Modelled as a `@MainActor` singleton (same pattern as `YNHDetector`).
/// The harness list is refreshed on explicit user action, after detection
/// status changes to `.ready`, and when the app regains focus.
///
/// Readiness model: `listState` is the canonical source of truth and uses
/// `LoadState` to distinguish "never loaded" from "loading" from "loaded
/// (possibly empty)" from "errored". Consumers that need to gate UI on
/// actually-having-data must check `listState.isLoaded` rather than looking
/// at `harnesses.isEmpty`.
@MainActor
final class HarnessRepository: ObservableObject {
    static let shared = HarnessRepository()

    /// Canonical readiness/value state for the harness list.
    @Published private(set) var listState: LoadState<[Harness]> = .idle
    /// Capabilities string from the most recent `ynh ls` envelope.
    /// Used by `HarnessDetailViewModel.phase1Capable` to gate Phase 1 affordances.
    @Published private(set) var lastCapabilities: String?
    /// On-disk schema version from the most recent `ynh ls` envelope.
    /// `2` means YNH has migrated to canonical-id shape. Lower values
    /// (or `nil`) signal the migration coordinator should run.
    @Published private(set) var lastSchemaVersion: Int?
    /// The id of the selected harness — `Harness.id` (namespace-qualified
    /// when present, bare name otherwise). Identity is canonical: writers
    /// always pass `harness.id`, never `harness.name`.
    @Published var selectedHarnessId: String?

    /// Full detail for the selected harness (info + composition), or nil until
    /// it has loaded. Derived from the selection, so one harness's detail can
    /// never show under another's name.
    var selectedDetail: HarnessDetail? { selectedHarnessId.flatMap { detailCache[$0] } }
    /// True while the selected harness's detail is being fetched.
    var isLoadingDetail: Bool { selectedHarnessId.map { detailFetches[$0] != nil } ?? false }
    /// Why the selected harness's detail could not be loaded.
    var detailError: String? { selectedHarnessId.flatMap { detailErrors[$0] } }

    /// A detail fetch in flight. The token tells it apart from a later fetch
    /// of the same harness, started after an invalidation.
    private struct DetailFetch {
        let token: UUID
        let task: Task<Void, Never>
    }

    // Detail state, keyed by `Harness.id`. Details are cached per session.
    @Published private var detailCache: [String: HarnessDetail] = [:]
    @Published private var detailErrors: [String: String] = [:]
    @Published private var detailFetches: [String: DetailFetch] = [:]

    private let ynhDetector: any YNHDetectorProtocol
    private let commandRunner: any YNHCommandRunner

    /// Whether `YNHPersistence`'s legacy bare-name → id migration has been
    /// run for this session. Runs at most once after a successful refresh.
    private var didRunIdentityMigration = false

    // MARK: - Convenience accessors

    /// The harnesses currently held in `.loaded`. Empty in any other state.
    /// Use `listState` directly when readiness vs. emptiness matters.
    var harnesses: [Harness] { listState.value ?? [] }

    /// Whether a harness by `name` is installed; nil until the list is loaded.
    func isInstalled(name: String) -> Bool? {
        guard listState.isLoaded else { return nil }
        return harnesses.contains { $0.name == name }
    }

    /// True while a `refresh()` is in flight, regardless of whether a
    /// previously-loaded list is being kept visible (stale-while-revalidate).
    @Published private(set) var isRefreshing = false

    /// True while a `refresh()` is in flight or the list has never loaded.
    /// Consumers showing a "loading..." state should use this; consumers
    /// rendering the harness list itself should use `harnesses` directly,
    /// which keeps the previously-loaded value visible during refresh.
    var isLoading: Bool { isRefreshing || listState.isLoading }

    /// The currently selected harness. Resolved by canonical `Harness.id`.
    /// Returns `nil` when the list is not yet loaded, when no selection is
    /// set, or when the selection does not match an installed harness.
    var selectedHarness: Harness? {
        guard let key = selectedHarnessId else { return nil }
        return harnesses.first { $0.id == key }
    }

    private convenience init() {
        self.init(ynhDetector: YNHDetector.shared)
    }

    init(
        ynhDetector: any YNHDetectorProtocol,
        commandRunner: any YNHCommandRunner = LiveYNHCommandRunner()
    ) {
        self.ynhDetector = ynhDetector
        self.commandRunner = commandRunner
    }

    // MARK: - List

    /// Fetch the installed harnesses list from `ynh ls --format json`.
    ///
    /// Requires `YNHDetector.status` to be `.ready`; clears the list otherwise.
    func refresh() async {
        guard case .ready(let ynhPath, _, _) = ynhDetector.status else {
            listState = .loaded([])
            selectedHarnessId = nil
            return
        }

        // Stale-while-revalidate: only show the .loading state when there
        // is no previously-loaded list to display. Once we have data, we
        // keep it visible across refreshes — the `isRefreshing` flag
        // surfaces the in-flight signal to consumers that want a spinner.
        // Without this, every focus-driven refresh would empty the list,
        // unmount the detail pane, and dismiss any open sheet.
        if !listState.isLoaded {
            listState = .loading
        }
        isRefreshing = true
        defer { isRefreshing = false }

        let env = ynhEnvironment()

        do {
            let result = try await commandRunner.run(
                executable: ynhPath,
                arguments: ["ls", "--format", "json"],
                environment: env
            )
            guard result.didSucceed else {
                throw YNHDetectionError.commandFailed(exitCode: result.exitCode, stderr: result.stderr)
            }
            let response = try JSONDecoder().decode(
                HarnessListResponse.self, from: Data(result.stdout.utf8))
            let decoded = response.harnesses
            listState = .loaded(decoded)
            lastCapabilities = response.capabilities
            lastSchemaVersion = response.schemaVersion

            // One-shot migration: rewrite any persisted association whose
            // value is a bare `name` for a now-namespaced harness so that
            // future reads see the canonical `id` form. Safe to run on every
            // session (idempotent); gate to once per session to avoid churn.
            if !didRunIdentityMigration {
                YNHPersistence.shared.migrateLegacyHarnessKeys(using: decoded)
                didRunIdentityMigration = true
            }

            // Clear selection if it does not match a canonical id. Post
            // canonical-id cutover, `selectedHarnessId` is always canonical;
            // anything else is stale state from before migration.
            if let key = selectedHarnessId,
                !decoded.contains(where: { $0.id == key })
            {
                selectedHarnessId = nil
            }
        } catch {
            // The caught error may be `YNHDetectionError.commandFailed`
            // carrying stderr (terminal output, treated as user data).
            // Default to type-only logging; full description gated to
            // file-logging mode where the developer is in the loop.
            if TermQLogger.fileLoggingEnabled {
                let desc = String(describing: error).prefix(200)
                TermQLogger.ui.error(
                    "HarnessRepository: ynh ls failed type=\(type(of: error)) desc=\(desc)"
                )
            } else {
                TermQLogger.ui.error(
                    "HarnessRepository: ynh ls failed type=\(type(of: error))"
                )
            }
            listState = .error("Failed to list harnesses")
        }
    }

    // MARK: - Detail

    /// Fetch the full detail for the harness with this id.
    ///
    /// Runs `ynh info <id> --format json` then `ynd compose <info.path>`.
    /// Results are cached per session; call ``invalidateDetail(for:)`` after
    /// mutations to force a refetch. Joins a fetch of the same harness that is
    /// already in flight. Read the result with ``cachedDetail(for:)``: the
    /// harness fetched need not be the selected one.
    func fetchDetail(for id: String) async {
        if detailCache[id] != nil {
            detailErrors[id] = nil
            return
        }

        if detailFetches[id] == nil {
            guard case .ready(let ynhPath, let yndPath, _) = ynhDetector.status else {
                detailErrors[id] = "YNH toolchain not ready"
                return
            }
            detailErrors[id] = nil
            let token = UUID()
            let task = Task {
                await loadDetail(id: id, token: token, ynhPath: ynhPath, yndPath: yndPath)
            }
            detailFetches[id] = DetailFetch(token: token, task: task)
        }

        // A finished fetch removes itself, so one still here after the wait is
        // newer: ours was invalidated, and the result to return with is its.
        while let fetch = detailFetches[id] {
            await fetch.task.value
        }
    }

    private func loadDetail(id: String, token: UUID, ynhPath: String, yndPath: String?) async {
        var detail: HarnessDetail?
        var message: String?
        do {
            detail = try await buildDetail(id: id, ynhPath: ynhPath, yndPath: yndPath)
        } catch {
            message = detailMessage(for: error)
        }

        // Invalidated while in flight: this result may predate the change.
        guard detailFetches[id]?.token == token else { return }
        detailCache[id] = detail
        detailErrors[id] = message
        detailFetches[id] = nil
    }

    private func detailMessage(for error: Error) -> String {
        if case HarnessDetailError.missingYnd = error {
            return "ynd binary not found — install the YNH dev tools for full detail"
        }
        if TermQLogger.fileLoggingEnabled {
            TermQLogger.ui.info("HarnessRepository: detail fetch failed error=\(error)")
        } else {
            TermQLogger.ui.info("HarnessRepository: detail fetch failed")
        }
        if case YNHDetectionError.commandFailed(_, let stderr) = error {
            return ynhErrorMessage(from: stderr) ?? "Failed to load harness detail"
        }
        return "Failed to load harness detail"
    }

    private func buildDetail(id: String, ynhPath: String, yndPath: String?) async throws -> HarnessDetail {
        let env = ynhEnvironment()
        let infoResult = try await commandRunner.run(
            executable: ynhPath,
            arguments: ["info", id, "--format", "json"],
            environment: env
        )
        guard infoResult.didSucceed else {
            throw YNHDetectionError.commandFailed(exitCode: infoResult.exitCode, stderr: infoResult.stderr)
        }
        let infoResponse = try JSONDecoder().decode(
            HarnessInfoResponse.self, from: Data(infoResult.stdout.utf8))
        let info = infoResponse.harness

        guard let yndBinary = yndPath else {
            throw HarnessDetailError.missingYnd
        }
        let composeResult = try await commandRunner.run(
            executable: yndBinary,
            arguments: ["compose", info.path],
            environment: env
        )
        guard composeResult.didSucceed else {
            throw YNHDetectionError.commandFailed(exitCode: composeResult.exitCode, stderr: composeResult.stderr)
        }
        let composition = try JSONDecoder().decode(HarnessComposition.self, from: Data(composeResult.stdout.utf8))
        return HarnessDetail(info: info, composition: composition)
    }

    /// Invalidate cached detail for a specific harness (call after mutations). Pass `harness.id`.
    func invalidateDetail(for id: String) {
        detailCache[id] = nil
        detailErrors[id] = nil
        detailFetches[id] = nil
    }

    /// Invalidate all cached details (call after bulk operations).
    func invalidateAllDetails() {
        detailCache.removeAll()
        detailErrors.removeAll()
        detailFetches.removeAll()
    }

    /// Returns a previously-fetched detail from the cache, or nil if not yet loaded.
    func cachedDetail(for id: String) -> HarnessDetail? {
        detailCache[id]
    }

    // MARK: - Helpers

    private func ynhEnvironment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        if let override = ynhDetector.ynhHomeOverride {
            env["YNH_HOME"] = override
        }
        return env
    }
}
