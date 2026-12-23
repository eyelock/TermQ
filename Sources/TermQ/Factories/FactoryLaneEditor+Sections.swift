import SwiftUI

// MARK: - Shared rows

extension FactoryLaneEditor {
    func binding(_ name: String) -> Binding<String> {
        Binding(get: { model.text(name) }, set: { model.set(name, $0) })
    }

    func row<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title).frame(width: 190, alignment: .trailing).multilineTextAlignment(.trailing)
            VStack(alignment: .leading, spacing: 4) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    /// A setting typed or picked.
    func combo(_ name: String, _ options: [String]) -> some View {
        row(Strings.Factories.fieldName(name)) {
            FactoryCombo(
                title: Strings.Factories.fieldName(name), text: binding(name), options: options,
                prompt: model.inherited(name))
        }
    }

    /// A setting with a fixed set of values.
    func choice(_ name: String, _ options: [(value: String, title: String)]) -> some View {
        let inherited = model.inherited(name)
        let current = model.text(name)
        let title = options.first { $0.value == inherited }?.title ?? inherited
        return row(Strings.Factories.fieldName(name)) {
            Picker(Strings.Factories.fieldName(name), selection: binding(name)) {
                Text(verbatim: inherited.isEmpty ? Strings.Factories.notSet : Strings.Factories.inherited(title)).tag(
                    "")
                ForEach(options, id: \.value) { Text(verbatim: $0.title).tag($0.value) }
                if !current.isEmpty, !options.contains(where: { $0.value == current }) {
                    Text(verbatim: current).tag(current)
                }
            }
            .labelsHidden()
            .fixedSize()
        }
    }

    func plain(_ values: [String]) -> [(value: String, title: String)] {
        values.map { ($0, $0) }
    }

    @ViewBuilder
    func tokens(_ name: String, _ options: [String] = []) -> some View {
        if model.field(name).map({ model.form?.isLocked($0) == true }) == true {
            // An entry a list here can't hold: left to the file.
            Text(verbatim: model.applies(name)).font(.system(.body, design: .monospaced)).textSelection(.enabled)
            note(Strings.Factories.editInFile)
        } else {
            FactoryTokenList(
                title: Strings.Factories.fieldName(name), values: model.lines(name), options: options
            ) {
                model.setList(name, $0)
            }
        }
    }
}
