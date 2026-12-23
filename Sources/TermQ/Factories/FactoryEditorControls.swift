import SwiftUI

/// A field that takes anything typed and also offers what TermQ knows.
struct FactoryCombo: View {
    let title: String
    @Binding var text: String
    let options: [String]
    var prompt = ""

    var body: some View {
        HStack(spacing: 4) {
            TextField(title, text: $text, prompt: Text(verbatim: prompt))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
            if !options.isEmpty {
                Menu {
                    ForEach(options, id: \.self) { option in
                        Button(option) { text = option }
                    }
                } label: {
                    Image(systemName: "chevron.down")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel(title)
            }
        }
    }
}

/// A titled group of controls, with a line saying what it is for.
struct FactoryCard<Content: View>: View {
    let title: String
    var hint: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            if let hint { Text(hint).font(.caption).foregroundColor(.secondary) }
            VStack(alignment: .leading, spacing: 10) { content }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
        }
    }
}

/// A list built by adding entries, picked or typed, and removing them.
struct FactoryTokenList: View {
    let title: String
    let values: [String]
    let options: [String]
    let update: ([String]) -> Void
    @State private var typed = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(values, id: \.self) { value in
                HStack {
                    Text(verbatim: value).font(.system(.body, design: .monospaced))
                    Spacer()
                    Button {
                        update(values.filter { $0 != value })
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(Strings.Factories.remove) \(value)")
                }
            }
            HStack(spacing: 6) {
                FactoryCombo(
                    title: title, text: $typed, options: options.filter { !values.contains($0) }, prompt: title)
                Button(Strings.Factories.add) {
                    let new = typed.trimmingCharacters(in: .whitespaces)
                    if !new.isEmpty, !values.contains(new) { update(values + [new]) }
                    typed = ""
                }
                .disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }
}
