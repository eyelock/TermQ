import AppKit
import SwiftUI

/// A lane's tickets: where each stands and what can be done about it.
struct FactoryRunsView: View {
    let lane: FactoryLane
    let runs: [FactoryRun]
    @ObservedObject var store: FactoryStore
    /// Opens a terminal running the command; nil when the factory names no
    /// repository ynf could be working on for it.
    let onRun: ((String) -> Void)?
    @ObservedObject private var variables = GlobalEnvironmentManager.shared
    @State private var isStarting = false

    @State private var log: Log?

    private struct Log: Identifiable {
        let id: String
        let text: String
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let failure = store.runsFailure {
                Label {
                    Text(verbatim: failure).textSelection(.enabled)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                }
                .font(.caption)
                .foregroundColor(.orange)
            }
            ForEach(runs) { run in row(run) }
            HStack(spacing: 10) {
                if let onRun, let command = FactoryCommand.sweep(lane: lane.name, now: store.searchesNow) {
                    Button {
                        guard !isStarting else { return }
                        isStarting = true
                        Task {
                            if let found = await store.runCommand(lane: lane.name) { onRun(found) }
                            isStarting = false
                        }
                    } label: {
                        Label(Strings.Factories.runNow, systemImage: "play.fill")
                    }
                    .disabled(isStarting || !lane.enabled || runs.contains { $0.state == "running" })
                    .help(command)
                }
                if let command = FactoryCommand.sweep(lane: lane.name, now: store.searchesNow) {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(command, forType: .string)
                    } label: {
                        Label(Strings.Factories.copyRunCommand, systemImage: "doc.on.doc")
                    }
                    .help(command)
                }
            }
            if onRun != nil {
                Text(Strings.Factories.runSource).font(.caption).foregroundColor(.secondary)
                let missing = lane.missingVariables(from: Set(variables.variables.map(\.key)))
                if !missing.isEmpty {
                    Text(Strings.Factories.missingVariables(missing.joined(separator: ", ")))
                        .font(.caption)
                        .foregroundColor(.orange)
                }
            }
        }
        .sheet(item: $log) { log in sheet(log) }
    }

    private func row(_ run: FactoryRun) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                link(run.ticket.key, run.ticketURL)
                Text(verbatim: run.state)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundColor(run.canRetry ? .orange : .secondary)
                if let pr = run.pr { link("#\(pr)", run.pullRequestURL) }
                if let date = run.updatedDate {
                    Text(date, style: .relative).font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                if run.canRetry {
                    Button(Strings.Factories.retry) { Task { await store.retry(run) } }
                        .help(Strings.Factories.retryHelp)
                        .disabled(store.retrying.contains(run.key))
                }
                Button(Strings.Factories.showLog) {
                    Task { log = Log(id: run.ticket.key, text: await store.log(of: run)) }
                }
            }
            .controlSize(.small)
            if let account = run.account {
                Text(verbatim: account)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundColor(.secondary)
                    .lineLimit(4)
                    .textSelection(.enabled)
                    .help(account)
            }
        }
    }

    @ViewBuilder
    private func link(_ title: String, _ url: URL?) -> some View {
        if let url {
            Link(title, destination: url)
        } else {
            Text(verbatim: title)
        }
    }

    private func sheet(_ log: Log) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: log.id).font(.headline)
            ScrollView {
                Text(verbatim: log.text)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Spacer()
                Button(Strings.Common.close) { self.log = nil }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 760, height: 480)
    }
}
