import Foundation
import TermQShared

/// One lane being edited: its settings, what the pickers offer, and saving.
@MainActor
final class FactoryLaneEditorModel: ObservableObject {
    let factory: Factory
    let lane: String
    let store: FactoryStore

    @Published var form: FactoryLaneForm?
    @Published var draft = FactoryAgentDraft()
    @Published var sources = FactoryEditorSources()
    /// The labels of the repository the search names.
    @Published private(set) var labels: [String: [String]] = [:]
    /// Why the lane couldn't be read or saved.
    @Published var failure: String?
    /// What ynf says about a change it saved.
    @Published var notices: [String] = []
    @Published private(set) var isSaving = false

    init(factory: Factory, lane: String, store: FactoryStore) {
        self.factory = factory
        self.lane = lane
        self.store = store
    }

    func load() async {
        do {
            let form = try await store.form(lane: lane, in: factory)
            sources = await store.editorSources(for: factory)
            draft.mode = value("run.ynh.focus", in: form).isEmpty ? .ticket : .focus
            draft.profile = value("run.ynh.profile", in: form)
            self.form = form
        } catch {
            failure = Self.text(error)
        }
    }

    // MARK: - Values

    func field(_ name: String) -> FactoryLaneField? {
        form?.fields.first { $0.name == name }
    }

    private func value(_ name: String, in form: FactoryLaneForm) -> String {
        form.fields.first { $0.name == name }.flatMap { form.texts[$0.id] } ?? ""
    }

    /// What the file says, as it is being edited.
    func text(_ name: String) -> String {
        form.map { value(name, in: $0) } ?? ""
    }

    func set(_ name: String, _ new: String) {
        guard let field = field(name) else { return }
        form?.texts[field.id] = new
        form?.emptied.remove(field.id)
    }

    /// A list's entries as picked. Removing them all means an empty list, not
    /// the inherited one.
    func setList(_ name: String, _ entries: [String]) {
        guard let field = field(name) else { return }
        set(name, entries.joined(separator: "\n"))
        if entries.isEmpty { form?.emptied.insert(field.id) }
    }

    /// What applies where the lane says nothing.
    func inherited(_ name: String) -> String {
        guard let form, let field = field(name) else { return "" }
        return form.inherited(field)
    }

    func applies(_ name: String) -> String {
        let own = text(name)
        if let field = field(name), form?.emptied.contains(field.id) == true { return "" }
        return own.isEmpty ? inherited(name) : own
    }

    func lines(_ name: String) -> [String] {
        applies(name).split(whereSeparator: \.isNewline).map(String.init)
    }

    // MARK: - Harness

    /// The image the lane runs, which then carries its harness.
    var image: String { applies("run.image") }

    /// What is known of the harness the lane runs: the one about to be copied, an
    /// installed one named by id, a folder in the repository, or, for an image,
    /// the copy kept in the factory's folder.
    var harness: FactoryHarnessChoice? {
        let named = applies("run.ynh.harness")
        if let source = draft.copySource, named == draft.copyPath {
            return FactoryHarnessChoice.read(folder: source, as: named)
        }
        if let installed = sources.installed.first(where: { $0.id == named }) {
            return FactoryHarnessChoice.read(folder: URL(fileURLWithPath: installed.path), as: named)
        }
        if named.isEmpty && !image.isEmpty {
            return FactoryHarnessChoice.read(folder: URL(fileURLWithPath: factory.path), as: named)
        }
        return sources.harnesses.first { $0.path == (named.isEmpty ? "." : named) }
    }

    /// Whether saving copies a harness into the repository.
    var isCopying: Bool {
        draft.copySource != nil && applies("run.ynh.harness") == draft.copyPath
    }

    /// A destination stays inside the repository, also through symlinks.
    var isCopyPathSafe: Bool {
        guard isCopying, let root = sources.root else { return true }
        return FactoryHarnessChoice.isInside(draft.copyPath, of: root)
    }

    /// The repository folder a new prompt is saved in. An installed harness, or
    /// one an image carries, can't be given one from here.
    var promptFolder: URL? {
        guard image.isEmpty, let root = sources.root, isCopyPathSafe else { return nil }
        let named = applies("run.ynh.harness")
        if isCopying { return root.appendingPathComponent(named) }
        guard let found = sources.harnesses.first(where: { $0.path == (named.isEmpty ? "." : named) }) else {
            return nil
        }
        return found.path == "." ? root : root.appendingPathComponent(found.path)
    }

    /// Names a harness folder of the repository, or an installed one by id.
    func choose(_ named: String) {
        draft.copySource = nil
        set("run.ynh.harness", named)
        dropWhatTheHarnessLacks()
    }

    func chooseCopy(of installed: Harness) {
        var path = "harnesses/\(installed.name)"
        var number = 2
        while sources.harnesses.contains(where: { $0.path == path }) {
            path = "harnesses/\(installed.name)-\(number)"
            number += 1
        }
        draft.copySource = URL(fileURLWithPath: installed.path)
        draft.copyPath = path
        set("run.ynh.harness", path)
        dropWhatTheHarnessLacks()
    }

    func moveCopy(to path: String) {
        draft.copyPath = path
        set("run.ynh.harness", path)
    }

    /// A focus or profile the new harness doesn't have would fail the lane.
    private func dropWhatTheHarnessLacks() {
        guard let harness else { return }
        if !text("run.ynh.focus").isEmpty, harness.focuses[text("run.ynh.focus")] == nil {
            set("run.ynh.focus", "")
            draft.mode = .ticket
        }
        if !text("run.ynh.profile").isEmpty, !harness.profiles.contains(text("run.ynh.profile")) {
            set("run.ynh.profile", "")
        }
        if !draft.profile.isEmpty, !harness.profiles.contains(draft.profile) { draft.profile = "" }
    }

    // MARK: - Kind of work

    var adopts: Bool { applies("kind") == "adopt" }

    /// The kind decides what a search can find and what success does.
    func setKind(_ kind: String) {
        set("kind", kind)
        let adopt = kind == "adopt"
        for index in (form?.searches ?? []).indices where form?.searches[index].key == "github.search" {
            var query = FactorySearchQuery(form?.searches[index].query ?? "")
            query.type = adopt ? "pr" : "issue"
            form?.searches[index].query = query.text
        }
        let success = adopt ? "push_commit" : "open_pr"
        let other = adopt ? "open_pr" : "push_commit"
        if applies("when.converged") == other { set("when.converged", success) }
    }

    // MARK: - Repositories

    /// The factory's entry for a search's repository, which says its server.
    func repository(named name: String) -> FactoryRepositoryName {
        sources.repositories.map(FactoryRepositoryName.init).first { $0.name == name }
            ?? FactoryRepositoryName(name)
    }

    // MARK: - GitHub

    func loadLabels(of repository: String) async {
        guard labels[repository] == nil else { return }
        guard case .ready(let gh, _) = GhCliProbe.shared.status else {
            labels[repository] = []
            return
        }
        labels[repository] = await FactoryEditorSources.labels(of: repository, gh: gh)
    }

    // MARK: - Saving

    var changes: [FactoryChange] {
        form.map { draft.applied(to: $0).changes } ?? []
    }

    @Published private(set) var yaml: String?
    @Published private(set) var yamlProblem: String?

    func loadYaml() async {
        guard let form else { return }
        yaml = nil
        yamlProblem = nil
        do {
            yaml = try await store.preview(changes, fingerprint: form.fingerprint, lane: lane, in: factory).yaml
        } catch {
            yamlProblem = (error as? FactoryYnfReader.EditFailure)?.message ?? error.localizedDescription
        }
    }

    @Published var checks: [FactoryCheckResult] = []
    @Published var isChecking = false
    /// What was checked, so results aren't shown for a lane changed since.
    @Published var checkedChanges: [FactoryChange]?

    var canSave: Bool {
        !isSaving && !changes.isEmpty && isCopyPathSafe
            && (draft.mode != .prompt || (draft.isPromptReady && promptFolder != nil))
    }

    /// Copies the harness and saves the prompt first, as the lane names them.
    func save(removing: Bool) async -> Bool {
        guard let form, !isSaving else { return false }
        isSaving = true
        defer { isSaving = false }
        do {
            let changes = removing ? [FactoryChange.unset(["lanes", lane])] : self.changes
            if !removing {
                // ynf refuses a stale or wrong change before anything else is written.
                _ = try await store.preview(changes, fingerprint: form.fingerprint, lane: lane, in: factory)
                try await writeHarness()
            }
            notices = try await store.save(changes, fingerprint: form.fingerprint, in: factory)
            failure = nil
            return notices.isEmpty
        } catch {
            failure = Self.text(error)
            return false
        }
    }

    private func writeHarness() async throws {
        if isCopying, let source = draft.copySource, let root = sources.root, isCopyPathSafe {
            try FactoryHarnessChoice.copy(from: source, to: root.appendingPathComponent(draft.copyPath))
            draft.copySource = nil
            sources.harnesses = FactoryHarnessChoice.all(in: root)
        }
        guard draft.mode == .prompt else { return }
        guard let folder = promptFolder else {
            throw FactoryYnfReader.EditFailure(reason: nil, message: Strings.Factories.promptNeedsHarness)
        }
        guard case .ready(let ynh, _, _) = YNHDetector.shared.status else {
            throw FactoryYnfReader.EditFailure(reason: nil, message: Strings.Factories.editNoYnh)
        }
        try await FactoryEditorSources.addFocus(
            name: draft.promptName, prompt: draft.prompt, profile: draft.profile, harness: folder, ynh: ynh)
        // It exists now, so a second try must not add it again.
        draft.mode = .focus
        set("run.ynh.focus", draft.promptName)
        set("run.ynh.profile", "")
        if let root = sources.root { sources.harnesses = FactoryHarnessChoice.all(in: root) }
    }

    private static func text(_ error: Error) -> String {
        (error as? FactoryYnfReader.EditFailure).map(FactoryText.editFailure) ?? error.localizedDescription
    }
}
