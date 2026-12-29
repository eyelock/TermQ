import Foundation

extension FactoryLaneEditorModel {
    /// Checks the lane as it stands: ynf's own checks on a throwaway copy, then
    /// what ynf would only find when the lane runs.
    func validate() async {
        guard let form, !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        checkedChanges = changes
        var found: [FactoryCheckResult] = []
        func add(_ level: FactoryCheckResult.Level, _ message: String) {
            found.append(.init(level: level, message: message))
        }
        do {
            let preview = try await store.preview(changes, fingerprint: form.fingerprint, lane: lane, in: factory)
            for problem in preview.problems { add(.error, problem) }
            if preview.problems.isEmpty { add(.passed, Strings.Factories.checkYnfPassed) }
        } catch {
            add(.error, (error as? FactoryYnfReader.EditFailure)?.message ?? error.localizedDescription)
        }
        for problem in FactoryLaneCheck.rule(applies("guards.eligible"), adopts: adopts) { add(.error, problem) }
        checkAgent(add)
        await checkSearches(form, add)
        let unknown = lines("run.env").filter { !sources.variables.contains($0) }
        if !unknown.isEmpty { add(.warning, Strings.Factories.checkVariables(unknown.joined(separator: ", "))) }
        checks = found
    }

    private func checkAgent(_ add: (FactoryCheckResult.Level, String) -> Void) {
        guard applies("run.runner") != "command" else { return }
        if !isCopyPathSafe { add(.error, Strings.Factories.copyOutside) }
        if draft.mode == .prompt, !draft.isPromptReady { add(.error, Strings.Factories.checkPrompt) }
        guard let harness else {
            add(.warning, Strings.Factories.checkHarness)
            return
        }
        let focus = applies("run.ynh.focus")
        if draft.mode == .focus, !focus.isEmpty, harness.focuses[focus] == nil {
            add(.error, Strings.Factories.focusMissing(focus))
        }
        let profile = draft.mode == .prompt ? draft.profile : applies("run.ynh.profile")
        if !profile.isEmpty, !harness.profiles.contains(profile) {
            add(.error, Strings.Factories.checkProfile(profile))
        }
    }

    /// ynf drops what a search finds outside the repository it works on, so each
    /// search has to name one of the factory's.
    private func checkSearches(
        _ form: FactoryLaneForm, _ add: (FactoryCheckResult.Level, String) -> Void
    ) async {
        if form.searches.isEmpty { add(.warning, Strings.Factories.checkNoSearch) }
        for search in form.searches where search.key == "github.search" {
            guard let name = FactorySearchQuery(search.query).repository else {
                add(.error, Strings.Factories.checkSearchNoRepository)
                continue
            }
            let repository = repository(named: name)
            let known = sources.repositories.map { FactoryRepositoryName($0).name }
            if !known.isEmpty, !known.contains(name) { add(.warning, Strings.Factories.checkRepository(name)) }
            guard case .ready(let gh, _) = GhCliProbe.shared.status,
                let count = await FactoryEditorSources.matches(of: search.query, host: repository.host, gh: gh)
            else {
                add(.warning, Strings.Factories.checkSearchNotRun)
                continue
            }
            add(count == 0 ? .warning : .passed, Strings.Factories.checkMatches(count))
        }
    }
}
