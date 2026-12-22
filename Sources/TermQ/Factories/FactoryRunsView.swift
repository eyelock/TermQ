import AppKit
import SwiftUI

/// A lane's tickets: where each stands and what can be done about it.
struct FactoryRunsView: View {
    let lane: String
    let runs: [FactoryRun]
    @ObservedObject var store: FactoryStore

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
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(FactoryCommand.sweep(lane: lane), forType: .string)
            } label: {
                Label(Strings.Factories.copyRunCommand, systemImage: "doc.on.doc")
            }
            .help(FactoryCommand.sweep(lane: lane))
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
