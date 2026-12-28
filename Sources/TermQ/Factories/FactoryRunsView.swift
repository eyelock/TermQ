import AppKit
import SwiftUI

/// Runs a lane once, and says what that run needs.
struct FactoryRunControls: View {
    let lane: FactoryLane
    let runs: [FactoryRun]
    @ObservedObject var store: FactoryStore
    /// Opens a terminal running the command; nil when the factory names no
    /// repository ynf could be working on for it.
    let onRun: ((String) -> Void)?
    /// The config file the run reads; nil for ynf's default.
    let config: String?
    @ObservedObject private var variables = GlobalEnvironmentManager.shared
    @State private var isStarting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                if let onRun,
                    let command = FactoryCommand.sweep(lane: lane.name, now: store.searchesNow, config: config)
                {
                    Button {
                        guard !isStarting else { return }
                        isStarting = true
                        Task {
                            if let found = await store.runCommand(lane: lane.name, config: config) { onRun(found) }
                            isStarting = false
                        }
                    } label: {
                        Label(Strings.Factories.runNow, systemImage: "play.fill")
                    }
                    .disabled(isStarting || !lane.enabled || runs.contains { $0.state == "running" })
                    .help(command)
                }
                if let command = FactoryCommand.sweep(lane: lane.name, now: store.searchesNow, config: config) {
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
    }
}

/// Tickets: where each stands and what can be done about it.
struct FactoryRunList: View {
    let runs: [FactoryRun]
    @ObservedObject var store: FactoryStore
    @State private var log: Log?

    private struct Log: Identifiable {
        let id: String
        let text: String
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(runs) { run in row(run) }
        }
        .sheet(item: $log) { log in sheet(log) }
    }

    private func row(_ run: FactoryRun) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                if run.isTyped {
                    Text(Strings.Factories.typedTask).help(run.ticket.key)
                } else {
                    link(run.ticket.key, run.ticketURL)
                }
                Text(verbatim: run.repo).font(.caption)
                Text(verbatim: run.lane).font(.caption).foregroundColor(.secondary)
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
                        .disabled(store.retrying.contains(run.id))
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
