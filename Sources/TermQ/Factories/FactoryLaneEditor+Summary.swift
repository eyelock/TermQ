import AppKit
import SwiftUI

extension FactoryLaneEditor {
    // MARK: - Summary

    @ViewBuilder
    var summary: some View {
        Picker(Strings.Factories.sectionSummary, selection: $showsYaml) {
            Text(Strings.Factories.inWords).tag(false)
            Text(Strings.Factories.asYaml).tag(true)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        if showsYaml {
            yaml
        } else {
            words
        }
    }

    private var results: some View {
        FactoryCard(title: Strings.Factories.checkTitle) {
            ForEach(model.checks) { result in
                Label {
                    Text(verbatim: result.message)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    switch result.level {
                    case .error: Image(systemName: "xmark.octagon.fill").foregroundColor(.red)
                    case .warning: Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.orange)
                    case .passed: Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
                    }
                }
            }
        }
    }

    /// The lane as `lanes.yaml` will hold it.
    private var yaml: some View {
        FactoryCard(title: "lanes.yaml", hint: Strings.Factories.yamlHint) {
            if let text = model.yaml {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                } label: {
                    Label(Strings.Factories.copy, systemImage: "doc.on.doc")
                }
                ScrollView(.horizontal) {
                    Text(verbatim: text)
                        .font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled)
                }
            } else if let problem = model.yamlProblem {
                note(problem)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .task(id: model.changes) { await model.loadYaml() }
    }

    @ViewBuilder
    private var words: some View {
        if model.isChecking {
            ProgressView().controlSize(.small)
        } else if model.checkedChanges == model.changes {
            results
        }
        FactoryCard(title: Strings.Factories.summaryWill) {
            ForEach(Array(sentences.enumerated()), id: \.offset) { _, sentence in
                row(sentence.title) {
                    Text(verbatim: sentence.value).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        FactoryCard(title: Strings.Factories.summaryChanges) {
            if model.changes.isEmpty { note(Strings.Factories.summaryNoChanges) }
            ForEach(model.changes, id: \.path) { change in
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: changeName(change)).fontWeight(.medium)
                    Text(verbatim: change.value?.inline ?? Strings.Factories.summaryRemoved)
                        .font(.system(.callout, design: .monospaced))
                        .foregroundColor(.secondary)
                        .textSelection(.enabled)
                }
            }
            if model.isCopying { note(Strings.Factories.harnessWillCopy(model.draft.copyPath)) }
            if model.draft.mode == .prompt { note(Strings.Factories.summaryNewFocus(model.draft.promptName)) }
            note(Strings.Factories.summaryCommit)
        }
    }

    private func changeName(_ change: FactoryChange) -> String {
        let key = change.path.split(separator: "/").dropFirst(2).joined(separator: ".")
        let intake = model.form?.searches.first?.key ?? "github.search"
        let name = Strings.Factories.fieldName(key == "intake" ? intake : key)
        return name.hasPrefix("factories.field.") ? key : name
    }

    private var sentences: [(title: String, value: String)] {
        let searches = (model.form?.searches ?? []).map { "\($0.query)  (\($0.every))" }
        let how: String =
            switch model.draft.mode {
            case .focus: model.applies("run.ynh.focus")
            case .prompt: model.draft.prompt
            case .ticket: Strings.Factories.howTicket
            }
        let agent = [
            model.applies("run.ynh.harness"), model.applies("run.ynh.vendor"), model.applies("run.ynh.model"),
            model.applies("run.ynh.effort"),
        ]
        let executor = model.field("run.executor") == nil ? "executor" : "run.executor"
        let outcomes = Self.events.compactMap { event -> String? in
            let value = model.applies("when.\(event)")
            guard !value.isEmpty else { return nil }
            let title = Self.reactions(for: event, adopts: model.adopts).first { $0.value == value }?.title ?? value
            return "\(Strings.Factories.fieldName("when.\(event)")) → \(title)"
        }
        let rows = [
            (Strings.Factories.sectionTickets, searches.joined(separator: "\n")),
            (Strings.Factories.sectionAgent, agent.filter { !$0.isEmpty }.joined(separator: " · ")),
            (Strings.Factories.howTitle, how),
            (
                Strings.Factories.sectionSandbox,
                [model.applies(executor), model.applies("run.image")].filter { !$0.isEmpty }.joined(separator: " · ")
            ),
            (Strings.Factories.fieldName("run.env"), model.lines("run.env").joined(separator: ", ")),
            (
                Strings.Factories.limits,
                ["attempts", "stop.max_open_proposals"].compactMap { name in
                    let value = model.applies(name)
                    return value.isEmpty ? nil : "\(Strings.Factories.fieldName(name)): \(value)"
                }.joined(separator: "\n")
            ),
            (Strings.Factories.fieldName("pr.allowed_paths"), model.lines("pr.allowed_paths").joined(separator: ", ")),
            (Strings.Factories.sectionOutcomes, outcomes.joined(separator: "\n")),
        ]
        return rows.filter { !$0.1.isEmpty }
    }
}
