import SwiftUI
import TermQShared

/// A searchable list of the harnesses a lane can name: the repository's own,
/// then the installed ones, each saying where it comes from.
struct FactoryHarnessPicker: View {
    @ObservedObject var model: FactoryLaneEditorModel
    @State private var isShown = false
    @State private var search = ""

    var body: some View {
        Button(Strings.Factories.choose) { isShown = true }
            .popover(isPresented: $isShown, arrowEdge: .bottom) { list }
    }

    private func matches(_ texts: [String?]) -> Bool {
        search.isEmpty || texts.compactMap { $0 }.contains { $0.localizedCaseInsensitiveContains(search) }
    }

    private var list: some View {
        VStack(spacing: 0) {
            TextField(Strings.Factories.search, text: $search)
                .textFieldStyle(.roundedBorder)
                .padding(10)
            List {
                Section(Strings.Factories.inRepository) {
                    let found = model.sources.harnesses.filter { matches([$0.name, $0.path, $0.summary]) }
                    if found.isEmpty { Text(Strings.Factories.noneFound).foregroundColor(.secondary) }
                    ForEach(found) { harness in
                        entry(harness.name, harness.path, harness.summary, focuses: harness.focuses.count) {
                            model.choose(harness.path)
                        }
                    }
                }
                Section(model.image.isEmpty ? Strings.Factories.yoursCopied : Strings.Factories.yoursInImage) {
                    ForEach(installed, id: \.harness.id) { item in
                        entry(
                            item.harness.name, "\(item.harness.id) · \(item.harness.path)",
                            item.harness.description, focuses: item.choice.focuses.count
                        ) {
                            if model.image.isEmpty {
                                model.chooseCopy(of: item.harness)
                            } else {
                                model.choose(item.harness.id)
                            }
                        }
                        .disabled(model.image.isEmpty && model.sources.root == nil)
                    }
                }
            }
        }
        .frame(width: 480, height: 440)
    }

    /// The installed harnesses ynh will still run, with what each offers.
    private var installed: [(harness: Harness, choice: FactoryHarnessChoice)] {
        model.sources.installed
            .filter { matches([$0.name, $0.id, $0.description]) }
            .compactMap { harness in
                FactoryHarnessChoice.read(folder: URL(fileURLWithPath: harness.path), as: harness.id)
                    .map { (harness, $0) }
            }
    }

    private func entry(
        _ name: String, _ origin: String, _ summary: String?, focuses: Int, pick: @escaping () -> Void
    ) -> some View {
        Button {
            pick()
            isShown = false
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(verbatim: name).fontWeight(.medium)
                    Spacer()
                    Text(Strings.Factories.focusCount(focuses)).font(.caption).foregroundColor(.secondary)
                }
                Text(verbatim: origin).font(.caption).foregroundColor(.secondary).lineLimit(1)
                    .truncationMode(.middle)
                if let summary { Text(verbatim: summary).font(.caption).lineLimit(2) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
