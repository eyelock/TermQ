import SwiftUI

/// Edits one lane of `lanes.yaml`. ynf writes the file: only the lines that
/// were changed, and nothing that would make it wrong.
struct FactoryLaneEditor: View {
    let factory: Factory
    let lane: String
    let store: FactoryStore
    let onDone: () -> Void

    @State private var form: FactoryLaneForm?
    /// Why the lane couldn't be read or saved.
    @State private var failure: String?
    /// What ynf says about a change it saved.
    @State private var notices: [String] = []
    @State private var isSaving = false
    @State private var confirmsRemoval = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(Strings.Factories.editTitle(lane))
                .font(.title2).fontWeight(.semibold)
                .padding(16)
            Divider()
            content
            Divider()
            footer.padding(16)
        }
        .frame(width: 720, height: 640)
        .interactiveDismissDisabled(isSaving)
        .task {
            do {
                form = try await store.form(lane: lane, in: factory)
            } catch {
                failure = Self.text(error)
            }
        }
        .confirmationDialog(Strings.Factories.removeLaneConfirm(lane), isPresented: $confirmsRemoval) {
            Button(Strings.Factories.remove, role: .destructive) { save(removing: true) }
            Button(Strings.Common.cancel, role: .cancel) {}
        }
    }

    @ViewBuilder
    private var content: some View {
        if !notices.isEmpty {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text(Strings.Factories.editNotices).fontWeight(.medium)
                    ForEach(notices, id: \.self) { Text(verbatim: $0).textSelection(.enabled) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
            }
        } else if let form {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(Strings.Factories.editHint).font(.caption).foregroundColor(.secondary)
                    ForEach(FactoryLaneField.Section.allCases, id: \.self) { section in
                        Divider()
                        Text(title(section)).font(.headline)
                        if section == .picksUp { searches }
                        ForEach(form.fields.filter { $0.section == section }) { field in
                            row(field, form)
                        }
                    }
                }
                .padding(16)
                .disabled(isSaving)
            }
        } else if failure == nil {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Spacer()
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let failure {
                Text(verbatim: failure)
                    .font(.caption)
                    .foregroundColor(.orange)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if notices.isEmpty {
                    Button(Strings.Factories.removeLane, role: .destructive) { confirmsRemoval = true }
                        .disabled(form == nil || isSaving)
                    Spacer()
                    Button(Strings.Common.cancel, action: onDone)
                        .keyboardShortcut(.cancelAction)
                        .disabled(isSaving)
                    Button(Strings.Common.save) { save(removing: false) }
                        .keyboardShortcut("s")
                        .buttonStyle(.borderedProminent)
                        .disabled(form?.changes.isEmpty != false || isSaving)
                } else {
                    Spacer()
                    Button(Strings.Common.ok, action: onDone).keyboardShortcut(.defaultAction)
                }
            }
        }
    }

    @ViewBuilder
    private var searches: some View {
        if let form {
            ForEach(form.searches) { search in
                let binding = searchBinding(search)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    label(search.key ?? "intake", named: search.key != nil)
                    TextField("", text: binding.query, axis: .vertical)
                        .lineLimit(1...6)
                        // Grows to show the whole query.
                        .fixedSize(horizontal: false, vertical: true)
                        .disabled(search.key == nil)
                        .accessibilityLabel(search.key.map(Strings.Factories.fieldName) ?? "intake")
                    Text(Strings.Factories.fieldName("every")).font(.callout).fixedSize()
                    TextField("", text: binding.every)
                        .frame(width: 60)
                        .disabled(search.key == nil)
                        .accessibilityLabel(Strings.Factories.fieldName("every"))
                    Button {
                        self.form?.searches.removeAll { $0.id == search.id }
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.plain)
                    .help(Strings.Factories.removeSearch)
                    .accessibilityLabel(Strings.Factories.removeSearch)
                }
                .textFieldStyle(.roundedBorder)
                .font(.system(.body, design: .monospaced))
            }
            Button {
                self.form?.searches.append(.init())
            } label: {
                Label(Strings.Factories.addSearch, systemImage: "plus")
            }
        }
    }

    private func searchBinding(_ search: FactoryLaneForm.Search) -> Binding<FactoryLaneForm.Search> {
        Binding(
            get: { form?.searches.first { $0.id == search.id } ?? search },
            set: { new in
                if let index = form?.searches.firstIndex(where: { $0.id == search.id }) {
                    form?.searches[index] = new
                }
            })
    }

    @ViewBuilder
    private func row(_ field: FactoryLaneField, _ form: FactoryLaneForm) -> some View {
        let text = Binding(
            get: { self.form?.texts[field.id] ?? "" },
            set: { self.form?.texts[field.id] = $0 })
        let inherited = form.inherited(field)
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            label(field.name)
            VStack(alignment: .leading, spacing: 2) {
                switch field.kind {
                case .choice(let choices):
                    Picker(Strings.Factories.fieldName(field.name), selection: text) {
                        Text(verbatim: inherited.isEmpty ? "—" : "— (\(inherited))").tag("")
                        // A value this list doesn't know is still shown.
                        ForEach(
                            choices + [text.wrappedValue].filter { !$0.isEmpty && !choices.contains($0) }, id: \.self
                        ) { Text(verbatim: $0).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                case .lines:
                    TextEditor(text: text)
                        .font(.system(.body, design: .monospaced))
                        .frame(height: CGFloat(max(2, text.wrappedValue.split(separator: "\n").count + 1)) * 17)
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.secondary.opacity(0.3)))
                        .accessibilityLabel(Strings.Factories.fieldName(field.name))
                        .disabled(form.isLocked(field))
                    if form.isLocked(field) {
                        Text(Strings.Factories.editInFile).font(.caption).foregroundColor(.orange)
                    }
                    if !inherited.isEmpty, text.wrappedValue.isEmpty {
                        Text(verbatim: inherited).font(.caption).foregroundColor(.secondary)
                    }
                case .text, .value:
                    TextField(Strings.Factories.fieldName(field.name), text: text, prompt: Text(verbatim: inherited))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.body, design: .monospaced))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// A setting's name, over the key `lanes.yaml` gives it.
    private func label(_ key: String, named: Bool = true) -> some View {
        VStack(alignment: .trailing, spacing: 1) {
            if named { Text(Strings.Factories.fieldName(key)).multilineTextAlignment(.trailing) }
            Text(verbatim: key)
                .font(.system(.caption2, design: .monospaced))
                .foregroundColor(.secondary)
        }
        .frame(width: 220, alignment: .trailing)
    }

    private func title(_ section: FactoryLaneField.Section) -> String {
        switch section {
        case .picksUp: Strings.Factories.picksUp
        case .doesTheWork: Strings.Factories.doesTheWork
        case .limits: Strings.Factories.limits
        case .happensNext: Strings.Factories.happensNext
        }
    }

    private func save(removing: Bool) {
        guard let form, !isSaving else { return }
        isSaving = true
        Task {
            do {
                let changes = removing ? [FactoryChange.unset(["lanes", lane])] : form.changes
                notices = try await store.save(changes, fingerprint: form.fingerprint, in: factory)
                failure = nil
                if notices.isEmpty { onDone() }
            } catch {
                failure = Self.text(error)
            }
            isSaving = false
        }
    }

    private static func text(_ error: Error) -> String {
        (error as? FactoryYnfReader.EditFailure).map(FactoryText.editFailure) ?? error.localizedDescription
    }
}
