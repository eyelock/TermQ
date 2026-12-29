import SwiftUI

/// Edits one lane of `lanes.yaml`, a section at a time, ending in what it will
/// do. ynf writes the file: only the lines that changed, and nothing that would
/// make it wrong.
struct FactoryLaneEditor: View {
    let onDone: () -> Void

    /// Whether the summary shows the lane's YAML.
    @State var showsYaml = false
    @StateObject var model: FactoryLaneEditorModel
    @State var section = Section.tickets
    @State private var confirmsRemoval = false

    enum Section: CaseIterable, Identifiable {
        case tickets, agent, sandbox, limits, outcomes, summary

        var id: Self { self }

        var title: String {
            switch self {
            case .tickets: Strings.Factories.sectionTickets
            case .agent: Strings.Factories.sectionAgent
            case .sandbox: Strings.Factories.sectionSandbox
            case .limits: Strings.Factories.limits
            case .outcomes: Strings.Factories.sectionOutcomes
            case .summary: Strings.Factories.sectionSummary
            }
        }

        var icon: String {
            switch self {
            case .tickets: "ticket"
            case .agent: "puzzlepiece.extension"
            case .sandbox: "shippingbox"
            case .limits: "gauge.with.dots.needle.33percent"
            case .outcomes: "arrow.triangle.branch"
            case .summary: "checklist"
            }
        }
    }

    init(factory: Factory, lane: String, store: FactoryStore, onDone: @escaping () -> Void) {
        self.onDone = onDone
        _model = StateObject(wrappedValue: FactoryLaneEditorModel(factory: factory, lane: lane, store: store))
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(spacing: 0) {
                content
                Divider()
                footer.padding(14)
            }
        }
        .frame(width: 900, height: 660)
        .interactiveDismissDisabled(model.isSaving)
        .task { await model.load() }
        .confirmationDialog(Strings.Factories.removeLaneConfirm(model.lane), isPresented: $confirmsRemoval) {
            Button(Strings.Factories.remove, role: .destructive) { save(removing: true) }
            Button(Strings.Common.cancel, role: .cancel) {}
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(Strings.Factories.editTitle(model.lane))
                .font(.headline)
                .lineLimit(2)
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
            ForEach(Section.allCases) { item in
                Button {
                    section = item
                } label: {
                    Label(item.title, systemImage: item.icon)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(
                            section == item ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 7)
                        )
                        .foregroundColor(section == item ? .white : .primary)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(section == item ? .isSelected : [])
            }
            Spacer()
            Button(Strings.Factories.removeLane, role: .destructive) { confirmsRemoval = true }
                .disabled(model.form == nil || model.isSaving)
                .padding(.horizontal, 10)
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 6)
        .frame(width: 200)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    @ViewBuilder
    private var content: some View {
        if !model.notices.isEmpty {
            scroll {
                FactoryCard(title: Strings.Factories.editNotices) {
                    ForEach(model.notices, id: \.self) { Text(verbatim: $0).textSelection(.enabled) }
                }
            }
        } else if model.form != nil {
            scroll {
                switch section {
                case .tickets: tickets
                case .agent: agent
                case .sandbox: sandbox
                case .limits: limits
                case .outcomes: outcomes
                case .summary: summary
                }
            }
            .id(section)
            .disabled(model.isSaving)
        } else if model.failure == nil {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Spacer().frame(maxWidth: .infinity)
        }
    }

    private func scroll<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) { content() }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let failure = model.failure {
                Text(verbatim: failure)
                    .font(.caption)
                    .foregroundColor(.orange)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if model.notices.isEmpty {
                    Button(Strings.Factories.validate) {
                        section = .summary
                        showsYaml = false
                        Task { await model.validate() }
                    }
                    .disabled(model.form == nil || model.isSaving || model.isChecking)
                }
                Spacer()
                if model.notices.isEmpty {
                    Button(Strings.Common.cancel, action: onDone)
                        .keyboardShortcut(.cancelAction)
                        .disabled(model.isSaving)
                    if section == .summary {
                        Button(Strings.Common.save) { save(removing: false) }
                            .keyboardShortcut("s")
                            .buttonStyle(.borderedProminent)
                            .disabled(!model.canSave)
                    } else {
                        Button(Strings.Factories.next) {
                            let all = Section.allCases
                            if let index = all.firstIndex(of: section) { section = all[index + 1] }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                } else {
                    Button(Strings.Common.ok, action: onDone).keyboardShortcut(.defaultAction)
                }
            }
        }
    }

    private func save(removing: Bool) {
        Task {
            if await model.save(removing: removing) { onDone() }
        }
    }
}
