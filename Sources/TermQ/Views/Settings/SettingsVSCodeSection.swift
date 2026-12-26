import SwiftUI

/// Settings for the VS Code extension. Absent when there is nothing to offer.
struct SettingsVSCodeSection: View {
    @ObservedObject private var vscode = VSCodeExtension.shared
    @State private var failed = false

    var body: some View {
        if vscode.status != .unavailable {
            Section {
                LabeledContent(statusText) {
                    if vscode.isInstalling {
                        ProgressView().controlSize(.small)
                    } else {
                        actions
                    }
                }
                if failed {
                    Text(Strings.VSCode.failed).foregroundStyle(.red)
                }
            } header: {
                Text(Strings.VSCode.section)
            } footer: {
                Text(Strings.VSCode.explanation)
            }
        }
    }

    private var statusText: String {
        switch vscode.status {
        case .unavailable, .notInstalled: return Strings.VSCode.notInstalled
        case .current(let version): return Strings.VSCode.installed(version)
        case .updateAvailable(let installed, _): return Strings.VSCode.updateAvailable(installed)
        }
    }

    @ViewBuilder
    private var actions: some View {
        switch vscode.status {
        case .unavailable:
            EmptyView()
        case .notInstalled:
            Button(Strings.VSCode.install) { install(thenShowWalkthrough: true) }
        case .current:
            Button(Strings.VSCode.walkthrough) { VSCodeLink.openWalkthrough() }
        case .updateAvailable:
            Button(Strings.VSCode.update) { install(thenShowWalkthrough: false) }
        }
    }

    private func install(thenShowWalkthrough: Bool) {
        Task {
            failed = !(await vscode.install())
            if !failed, thenShowWalkthrough { VSCodeLink.openWalkthrough() }
        }
    }
}
