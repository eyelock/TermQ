import SwiftUI
import TermQShared

extension FactoryLaneEditor {
    /// The vendors ynf accepts; `ynh` knows more than these.
    static let vendors = ["claude", "codex", "cursor", "opencode"]

    /// ynh resolves these to the vendor's own model.
    static let modelWords = ["fast", "balanced", "deep"]

    // MARK: - Agent

    @ViewBuilder
    var agent: some View {
        FactoryCard(title: Strings.Factories.fieldName("run.ynh.harness")) {
            harnessRows
        }
        FactoryCard(title: Strings.Factories.howTitle) {
            Picker(Strings.Factories.howTitle, selection: $model.draft.mode) {
                Text(Strings.Factories.howFocus).tag(FactoryAgentDraft.Mode.focus)
                Text(Strings.Factories.howPrompt).tag(FactoryAgentDraft.Mode.prompt)
                Text(Strings.Factories.howTicket).tag(FactoryAgentDraft.Mode.ticket)
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()
            switch model.draft.mode {
            case .focus: focusRows
            case .prompt: promptRows
            case .ticket: combo("run.ynh.profile", model.harness?.profiles ?? [])
            }
        }
        FactoryCard(title: Strings.Factories.modelTitle) {
            let known = model.sources.vendors.filter(Self.vendors.contains)
            choice("run.ynh.vendor", plain(known.isEmpty ? Self.vendors : known))
            row(Strings.Factories.fieldName("run.ynh.model")) {
                let vendor = model.applies("run.ynh.vendor")
                FactoryCombo(
                    title: Strings.Factories.fieldName("run.ynh.model"), text: binding("run.ynh.model"),
                    options: Self.modelWords
                        + (model.sources.models[vendor.isEmpty ? Factory.ynfDefaultVendor : vendor] ?? [])
                        .subtracting(Self.modelWords).sorted(),
                    prompt: model.inherited("run.ynh.model").isEmpty
                        ? Strings.Factories.vendorsDefault : model.inherited("run.ynh.model"))
                note(Strings.Factories.helpModel)
            }
            choice("run.ynh.effort", plain(["low", "medium", "high"]))
        }
        DisclosureGroup(Strings.Factories.advanced) { agentAdvanced.padding(.top, 10) }
    }

    @ViewBuilder
    private var harnessRows: some View {
        let named = model.applies("run.ynh.harness")
        row(Strings.Factories.fieldName("run.ynh.harness")) {
            HStack(spacing: 8) {
                Text(verbatim: model.harness?.name ?? (named.isEmpty ? "—" : named)).fontWeight(.medium)
                FactoryHarnessPicker(model: model)
            }
            if model.isCopying, let source = model.draft.copySource {
                note(Strings.Factories.copyFrom(source.path))
                HStack {
                    Text(Strings.Factories.copyTo).font(.caption)
                    TextField(
                        Strings.Factories.copyTo,
                        text: Binding(get: { model.draft.copyPath }, set: { model.moveCopy(to: $0) })
                    )
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                }
                if let root = model.sources.root {
                    note(root.appendingPathComponent(model.draft.copyPath).path)
                }
                if !model.isCopyPathSafe { note(Strings.Factories.copyOutside) }
            } else if let installed = model.sources.installed.first(where: { $0.id == named }) {
                note(Strings.Factories.harnessById(installed.id))
            } else if named.isEmpty && !model.image.isEmpty {
                note(Strings.Factories.harnessInImage(model.image))
                if model.harness != nil { note(Strings.Factories.harnessShownFromFactory) }
            } else if model.sources.root == nil {
                note(Strings.Factories.harnessNoRepository)
            } else if model.harness == nil {
                note(Strings.Factories.harnessNotFound)
            } else {
                note(Strings.Factories.harnessFolder(named.isEmpty ? "." : named))
            }
        }
    }

    @ViewBuilder
    private var focusRows: some View {
        let focuses = model.harness?.focuses ?? [:]
        combo("run.ynh.focus", focuses.keys.sorted())
        let name = model.applies("run.ynh.focus")
        if let focus = focuses[name] {
            row(Strings.Factories.prompt) {
                Text(verbatim: focus.prompt ?? "")
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            row(Strings.Factories.fieldName("run.ynh.profile")) {
                // The lane's own profile wins over the focus's.
                let own = model.applies("run.ynh.profile")
                Text(verbatim: own.isEmpty ? focus.profile ?? Strings.Factories.none : own)
                    .foregroundColor(.secondary)
                if !own.isEmpty, own != focus.profile { note(Strings.Factories.profileOverrides) }
            }
        } else if !name.isEmpty, model.harness != nil {
            note(Strings.Factories.focusMissing(name))
        }
    }

    @ViewBuilder
    private var promptRows: some View {
        row(Strings.Factories.promptName) {
            TextField("", text: $model.draft.promptName, prompt: Text(verbatim: "tidy-docs"))
                .textFieldStyle(.roundedBorder)
            note(Strings.Factories.promptNameHint)
        }
        row(Strings.Factories.prompt) {
            LargeTextInput(label: "", text: $model.draft.prompt, minLines: 6, maxLines: 10)
        }
        row(Strings.Factories.fieldName("run.ynh.profile")) {
            FactoryCombo(
                title: Strings.Factories.fieldName("run.ynh.profile"), text: $model.draft.profile,
                options: model.harness?.profiles ?? [])
        }
        if model.promptFolder == nil { note(Strings.Factories.promptNeedsHarness) }
    }

    // MARK: - Agent, advanced

    private var agentAdvanced: some View {
        VStack(alignment: .leading, spacing: 14) {
            choice("run.runner", plain(["ynh", "command"]))
            helped("run.ynh.harness", Strings.Factories.helpHarness)
            choice("run.ynh.auto_approve", plain(["edits", "all"]))
            note(Strings.Factories.helpAutoApprove)
            choice("run.ynh.telemetry_relay", yesNo)
            note(Strings.Factories.helpTelemetry)
            vendorRows
            sensorRows
            if model.applies("run.runner") == "command" {
                helped("run.command.argv", Strings.Factories.helpArgv)
                helped("run.command.image", Strings.Factories.helpCommandImage)
                helped("run.command.result_file", Strings.Factories.helpResultFile)
            }
        }
    }

    /// A setting typed in, with what it is for under it.
    func helped(_ name: String, _ help: String) -> some View {
        row(Strings.Factories.fieldName(name)) {
            let locked = model.field(name).map { model.form?.isLocked($0) == true } ?? false
            if model.field(name)?.kind == .lines {
                LargeTextInput(label: "", text: binding(name), placeholder: model.inherited(name), maxLines: 4)
                    .disabled(locked)
            } else {
                TextField(
                    Strings.Factories.fieldName(name), text: binding(name),
                    prompt: Text(verbatim: model.inherited(name))
                )
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .font(.system(.body, design: .monospaced))
                .disabled(locked)
            }
            note(locked ? Strings.Factories.editInFile : help)
        }
    }

    private func mapping(_ name: String) -> [String: FactoryValue] {
        if case .object(let object) = FactoryValue.typed(model.applies(name)) { return object }
        return [:]
    }

    private func store(_ object: [String: FactoryValue], as name: String) {
        model.set(name, object.isEmpty ? "" : FactoryValue.object(object).inline)
    }

    private var vendorRows: some View {
        let allowed = mapping("run.ynh.vendors")
        return row(Strings.Factories.fieldName("run.ynh.vendors")) {
            note(Strings.Factories.helpVendors)
            ForEach(Self.vendors, id: \.self) { vendor in
                vendorRow(vendor, allowed)
            }
        }
    }

    @ViewBuilder
    private func vendorRow(_ vendor: String, _ allowed: [String: FactoryValue]) -> some View {
        Toggle(
            vendor,
            isOn: Binding(
                get: { allowed[vendor] != nil },
                set: { on in
                    var changed = allowed
                    changed[vendor] = on ? .object([:]) : nil
                    store(changed, as: "run.ynh.vendors")
                }))
        if let entry = allowed[vendor] {
            FactoryTokenList(
                title: Strings.Factories.fieldName("run.env"), values: variables(of: entry),
                options: model.sources.variables
            ) { new in
                var changed = allowed
                changed[vendor] = .object(new.isEmpty ? [:] : ["env": .array(new.map { .string($0) })])
                store(changed, as: "run.ynh.vendors")
            }
            .padding(.leading, 20)
        }
    }

    private func variables(of entry: FactoryValue) -> [String] {
        guard case .array(let values)? = entry[["env"]] else { return [] }
        return values.map(\.inline)
    }

    private var sensorRows: some View {
        let scoped = mapping("run.ynh.sensor_scope")
        let sensors = model.harness?.sensors ?? [:]
        return row(Strings.Factories.fieldName("run.ynh.sensor_scope")) {
            note(Strings.Factories.helpSensors)
            ForEach(scoped.keys.sorted(), id: \.self) { sensor in
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: sensor).font(.system(.body, design: .monospaced))
                    TextField(
                        sensor,
                        text: Binding(
                            get: { scoped[sensor]?.inline ?? "" },
                            set: { command in
                                var changed = scoped
                                changed[sensor] = .string(command)
                                store(changed, as: "run.ynh.sensor_scope")
                            })
                    )
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    Button {
                        var changed = scoped
                        changed[sensor] = nil
                        store(changed, as: "run.ynh.sensor_scope")
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(Strings.Factories.remove) \(sensor)")
                }
            }
            Menu(Strings.Factories.addCheck) {
                ForEach(sensors.keys.sorted().filter { scoped[$0] == nil }, id: \.self) { sensor in
                    Button(sensor) {
                        var changed = scoped
                        changed[sensor] = .string(sensors[sensor] ?? "")
                        store(changed, as: "run.ynh.sensor_scope")
                    }
                }
            }
            .fixedSize()
            .disabled(sensors.isEmpty)
        }
    }
}
