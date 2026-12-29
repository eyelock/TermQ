import SwiftUI

// MARK: - YNF Section

/// The factory tool's card, the counterpart of the ynh card in Settings > Harnesses.
extension ToolsTabContent {
    var ynfSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: "gearshape.2")
                        .font(.title2)
                        .foregroundColor(.secondary)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: "ynf")
                            .font(.headline)
                        Text(Strings.Settings.Ynf.description)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    Spacer()

                    if case .ready = ynfDetector.status {
                        installedBadge
                    } else {
                        notInstalledBadge
                    }
                }

                Divider()

                Toggle(Strings.Settings.Ynf.enableTab, isOn: $factoryTabEnabled)
                    .help(Strings.Settings.Ynf.enableTabHelp)

                ynfDetails

                HStack {
                    Spacer()
                    Button {
                        Task { await ynfDetector.detect() }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.clockwise")
                            Text(Strings.Settings.Ynh.redetect)
                        }
                        .font(.caption)
                    }
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text(Strings.Settings.Ynf.sectionTitle)
        }
        .onAppear {
            Task { await ynfDetector.detect() }
        }
    }

    @ViewBuilder
    private var ynfDetails: some View {
        switch ynfDetector.status {
        case .missing:
            Link(
                Strings.Settings.Ynf.docsLinkLabel,
                destination: URL(string: "https://eyelock.github.io/ynf")!
            )
            .font(.caption)

        case .ready(let path):
            VStack(alignment: .leading, spacing: 4) {
                if let version = ynfDetector.version {
                    ynfRow(label: Strings.Settings.Ynh.versionLabel, value: version)
                }
                ynfRow(label: Strings.Settings.Ynh.pathLabel, value: path)
            }
        }
    }

    private func ynfRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .foregroundColor(.secondary)
            Text(value)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
        }
        .font(.caption)
    }
}
