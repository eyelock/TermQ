import AppKit
import SwiftUI

/// Everything a factory's files say, one block per lane. Read-only: the files
/// are edited in the repository.
struct FactoryDetailView: View {
    let factory: Factory
    let onDismiss: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                ForEach(factory.problems) { problem in problemView(problem) }
                summary
                Divider()
                Text(Strings.Factories.lanes).font(.title2).fontWeight(.semibold)
                if factory.lanes.isEmpty {
                    Text(Strings.Factories.noLanes).foregroundColor(.secondary)
                }
                ForEach(factory.lanes) { lane in FactoryLaneView(lane: lane) }
            }
            .padding(24)
            .frame(maxWidth: 820, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: SidebarTab.factories.icon)
                .font(.title2)
                .foregroundColor(.secondary)
            Text(factory.name).font(.title).fontWeight(.bold)
            Spacer()
            Button {
                NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: factory.configPath)
            } label: {
                Label(Strings.Harnesses.revealInFinder, systemImage: "folder")
            }
            Button(action: onDismiss) {
                Image(systemName: "xmark")
            }
            .buttonStyle(.plain)
            .foregroundColor(.secondary)
            .keyboardShortcut(.cancelAction)
            .help(Strings.Harnesses.closeDetail)
            .accessibilityLabel(Strings.Harnesses.closeDetail)
        }
    }

    private var summary: some View {
        FactoryFields {
            FactoryField(Strings.Factories.worksOn, factory.repos.map(FactoryText.shortRepo))
            FactoryField(Strings.RemotePRs.runHarnessLabel, factory.harnessNames)
            FactoryField(Strings.Harnesses.detailPath, [factory.path], monospaced: true)
        }
    }

    private func problemView(_ problem: FactoryProblem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(Strings.Factories.unreadable(problem.file), systemImage: "exclamationmark.triangle.fill")
                .fontWeight(.medium)
                .foregroundColor(.orange)
            Text(verbatim: problem.reason)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct FactoryLaneView: View {
    let lane: FactoryLane

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                FactoryLaneDot(enabled: lane.enabled)
                Text(lane.name).font(.headline)
                Text(lane.enabled ? Strings.Factories.laneOn : Strings.Factories.laneOff)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            FactoryFields {
                FactoryField(Strings.Factories.tickets, lane.intake.map(intakeLine), monospaced: true)
                FactoryField(
                    Strings.RemotePRs.runVendorLabel,
                    lane.usesYnh ? [lane.vendor ?? Strings.Factories.vendorUnset] : [])
                FactoryField(Strings.Factories.model, [lane.model])
                FactoryField(Strings.RemotePRs.runFocusLabel, [lane.focus])
                FactoryField(Strings.RemotePRs.runProfileLabel, [lane.profile])
                FactoryField(
                    Strings.Factories.runsIn, [[lane.executor, lane.image].compactMap { $0 }.joined(separator: " · ")])
                FactoryField(Strings.Factories.environment, lane.env, monospaced: true)
                FactoryField(
                    Strings.Factories.network,
                    lane.allowedHosts.isEmpty ? [Strings.Factories.networkModelOnly] : lane.allowedHosts)
            }
            Divider()
            FactoryFields {
                FactoryField(Strings.Factories.attempts, ["\(lane.attempts)"])
                FactoryField(Strings.Factories.openProposals, [lane.maxOpenProposals.map { "\($0)" }])
                FactoryField(Strings.Factories.budgets, lane.budgets, monospaced: true)
                FactoryField(Strings.Factories.allowedPaths, lane.allowedPaths, monospaced: true)
                FactoryField(Strings.Factories.protectedPaths, lane.protectedPaths, monospaced: true)
            }
            Divider()
            FactoryFields {
                FactoryField(
                    Strings.Factories.pullRequests, [lane.draft ? Strings.Actions.draft : Strings.Factories.ready])
                FactoryField(
                    Strings.Factories.outcomes, lane.outcomes.map { "\($0.name) → \($0.reaction)" }, monospaced: true)
                FactoryField(Strings.Factories.labels, lane.labels.map(labelLine), monospaced: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.2)))
    }

    private func intakeLine(_ intake: FactoryLane.Intake) -> String {
        [
            intake.query.isEmpty ? intake.source.rawValue : "\(intake.source.rawValue): \(intake.query)",
            intake.every.map(Strings.Factories.every),
        ]
        .compactMap { $0 }.joined(separator: "\n")
    }

    private func labelLine(_ change: FactoryLane.LabelChange) -> String {
        let marks = change.add.map { "+\($0)" } + change.remove.map { "−\($0)" }
        return "\(change.event)  \(marks.joined(separator: "  "))"
    }
}

/// Label and value rows with the labels lined up.
private struct FactoryFields<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 14, verticalSpacing: 7) { content }
    }
}

/// One row, with a line per value. Nothing is shown without a value.
private struct FactoryField: View {
    let label: String
    let values: [String]
    let monospaced: Bool

    init(_ label: String, _ values: [String?], monospaced: Bool = false) {
        self.label = label
        self.values = values.compactMap { $0 }
        self.monospaced = monospaced
    }

    var body: some View {
        if !values.isEmpty {
            GridRow {
                Text(label)
                    .foregroundColor(.secondary)
                    .frame(width: 170, alignment: .trailing)
                    .multilineTextAlignment(.trailing)
                Text(verbatim: values.joined(separator: "\n"))
                    .font(monospaced ? .system(.callout, design: .monospaced) : .body)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
