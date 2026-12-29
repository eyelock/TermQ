import AppKit
import SwiftUI

extension FactoryLaneEditor {
    // MARK: - Tickets

    @ViewBuilder
    var tickets: some View {
        FactoryCard(title: Strings.Factories.kindTitle) {
            Picker(
                Strings.Factories.kindTitle,
                selection: Binding(get: { model.applies("kind") }, set: { model.setKind($0) })
            ) {
                Text(Strings.Factories.kindOriginate).tag("originate")
                Text(Strings.Factories.kindAdopt).tag("adopt")
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()
            note(model.adopts ? Strings.Factories.kindAdoptHint : Strings.Factories.kindOriginateHint)
        }
        ForEach(model.form?.searches ?? []) { search in
            searchCard(search)
        }
        Button {
            var new = FactoryLaneForm.Search()
            var query = FactorySearchQuery("is:open")
            query.type = model.adopts ? "pr" : "issue"
            query.repository = model.sources.repositories.first.map { FactoryRepositoryName($0).name }
            new.query = query.text
            model.form?.searches.append(new)
        } label: {
            Label(Strings.Factories.addSearch, systemImage: "plus")
        }
        eligibility
    }

    /// The rule a ticket has to pass, with the common conditions to add.
    private var eligibility: some View {
        FactoryCard(title: Strings.Factories.fieldName("guards.eligible"), hint: Strings.Factories.ruleHint) {
            LargeTextInput(
                label: "", text: binding("guards.eligible"), placeholder: model.inherited("guards.eligible"),
                minLines: 2, maxLines: 4)
            Menu(Strings.Factories.addCondition) {
                if model.adopts {
                    Button(Strings.Factories.conditionNotDraft) { addCondition("!facts.pr.draft") }
                    Button(Strings.Factories.conditionNotFork) { addCondition("!facts.pr.fork") }
                    Button(Strings.Factories.conditionCiFailed) { addCondition(#"facts.pr.ci == "failure""#) }
                } else {
                    Menu(Strings.Factories.conditionWithoutLabel) {
                        ForEach(knownLabels, id: \.self) { label in
                            Button(label) { addCondition("!" + hasLabel(label)) }
                        }
                    }
                    .disabled(knownLabels.isEmpty)
                    Menu(Strings.Factories.conditionWithLabel) {
                        ForEach(knownLabels, id: \.self) { label in
                            Button(label) { addCondition(hasLabel(label)) }
                        }
                    }
                    .disabled(knownLabels.isEmpty)
                }
            }
            .fixedSize()
        }
    }

    var knownLabels: [String] {
        Set(model.labels.values.flatMap { $0 }).sorted()
    }

    private func hasLabel(_ label: String) -> String {
        "facts.ticket.labels.exists(l, l == \(FactoryValue.array([.string(label)]).quotedEntry))"
    }

    private func addCondition(_ condition: String) {
        let rule = model.applies("guards.eligible")
        model.set("guards.eligible", FactoryLaneCheck.adding(condition, to: rule))
    }

    private func searchBinding(_ search: FactoryLaneForm.Search) -> Binding<FactoryLaneForm.Search> {
        Binding(
            get: { model.form?.searches.first { $0.id == search.id } ?? search },
            set: { new in
                if let index = model.form?.searches.firstIndex(where: { $0.id == search.id }) {
                    model.form?.searches[index] = new
                }
            })
    }

    private func searchCard(_ search: FactoryLaneForm.Search) -> some View {
        let item = searchBinding(search)
        return FactoryCard(title: Strings.Factories.fieldName(search.key ?? "github.search")) {
            if search.key == "github.search" {
                githubSearch(item)
            } else {
                queryField(item).disabled(search.key == nil)
            }
            row(Strings.Factories.fieldName("every")) {
                FactoryCombo(
                    title: Strings.Factories.fieldName("every"), text: item.every,
                    options: ["5m", "15m", "1h", "6h", "1d"]
                )
                .frame(width: 140)
            }
            Button(Strings.Factories.removeSearch, role: .destructive) {
                model.form?.searches.removeAll { $0.id == search.id }
            }
        }
    }

    /// The whole query, however long.
    private func queryField(_ item: Binding<FactoryLaneForm.Search>) -> some View {
        LargeTextInput(label: "", text: item.query, minLines: 2, maxLines: 4)
    }

    /// One part of a search's query, as a picker sets it.
    private func part<Value>(
        _ item: Binding<FactoryLaneForm.Search>, _ path: WritableKeyPath<FactorySearchQuery, Value>
    ) -> Binding<Value> {
        Binding(
            get: { FactorySearchQuery(item.wrappedValue.query)[keyPath: path] },
            set: {
                var changed = FactorySearchQuery(item.wrappedValue.query)
                changed[keyPath: path] = $0
                item.wrappedValue.query = changed.text
            })
    }

    @ViewBuilder
    private func githubSearch(_ item: Binding<FactoryLaneForm.Search>) -> some View {
        let query = FactorySearchQuery(item.wrappedValue.query)
        let repository = model.repository(named: query.repository ?? "")
        // Shown with its server when it isn't github.com; the query never has it.
        let full = repository.host == "github.com" ? repository.name : "\(repository.host)/\(repository.name)"
        row(Strings.Factories.repository) {
            FactoryCombo(
                title: Strings.Factories.repository,
                text: Binding(
                    get: { full },
                    set: {
                        part(item, \.repository).wrappedValue = $0.isEmpty ? nil : FactoryRepositoryName($0).name
                    }),
                options: model.sources.repositories)
            Toggle(Strings.Factories.openOnly, isOn: part(item, \.openOnly))
        }
        row(Strings.Factories.withLabels) {
            FactoryTokenList(
                title: Strings.Factories.label, values: query.labels, options: model.labels[full] ?? []
            ) { part(item, \.labels).wrappedValue = $0 }
            if model.labels[full]?.isEmpty == true { note(Strings.Factories.noLabels) }
        }
        .task(id: full) {
            if repository.name.contains("/") { await model.loadLabels(of: full) }
        }
        row(Strings.Factories.fieldName("github.search")) {
            queryField(item)
            Button {
                if let page = repository.searchPage(item.wrappedValue.query, pullRequests: model.adopts) {
                    NSWorkspace.shared.open(page)
                }
            } label: {
                Label(Strings.Factories.openSearch, systemImage: "arrow.up.right.square")
            }
        }
    }
}
