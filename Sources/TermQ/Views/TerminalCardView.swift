import SwiftUI
import TermQCore

/// Max width for a badge/tag chip, so a single long unbroken value truncates
/// instead of forcing the card wider than its column.
private let chipMaxWidth: CGFloat = 150

struct TerminalCardView: View {
    @ObservedObject var card: TerminalCard
    let columnColor: Color
    var needsAttention: Bool = false
    var isProcessing: Bool = false
    var isOpenAsTab: Bool = false
    var hasActiveSession: Bool = false
    /// Reuse-in-place launch actions for a non-live card. Nil hides the launch
    /// section.
    var launchActions: CardLaunchActions?
    let onSelect: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void
    let onDuplicate: () -> Void
    let onToggleFavourite: () -> Void
    let onCloseSession: () -> Void
    let onRestartSession: () -> Void
    let onKillTerminal: () -> Void

    @State private var isHovering = false
    @State private var showDeleteConfirmation = false
    @ObservedObject private var tmuxManager = TmuxManager.shared

    /// Background color - tinted with column color when open as tab
    private var cardBackground: Color {
        if isOpenAsTab {
            return columnColor.opacity(0.15)
        }
        return Color(nsColor: .controlBackgroundColor)
    }

    /// Parse comma-separated badges into individual strings
    private var badges: [String] {
        card.badge
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Header with title and status
            HStack(spacing: 8) {
                Image(systemName: "terminal")
                    .foregroundColor(columnColor)

                Text(card.title)
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 0)

                // Status indicators
                HStack(spacing: 6) {
                    // Needs attention indicator (bell received)
                    if needsAttention {
                        Circle()
                            .fill(Color.orange)
                            .frame(width: 8, height: 8)
                            .help(Strings.Card.needsAttention)
                    }

                    // Processing indicator (recent output activity)
                    if isProcessing {
                        ProgressView()
                            .scaleEffect(0.5)
                            .frame(width: 12, height: 12)
                            .help(Strings.Card.processing)
                    }

                    Button {
                        onToggleFavourite()
                    } label: {
                        Image(systemName: card.isFavourite ? "star.fill" : "star")
                            .foregroundColor(card.isFavourite ? .yellow : .secondary.opacity(0.5))
                            .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .opacity(isHovering || card.isFavourite ? 1 : 0)
                    .help(card.isFavourite ? Strings.Card.unpin : Strings.Card.pin)

                    // Running status
                    if hasActiveSession && !isProcessing {
                        Circle()
                            .fill(.green)
                            .frame(width: 8, height: 8)
                            .help(Strings.Card.running)
                    }
                }
                .layoutPriority(2)
            }
            .frame(maxHeight: 22)

            // Special badges + User badges (special badges appear first)
            let resolvedBackend = SettingsStore.shared.effectiveBackend(card: card.backend)
            if isOpenAsTab || card.isWired || (hasActiveSession && !isOpenAsTab)
                || (resolvedBackend.usesTmux && tmuxManager.isAvailable) || !badges.isEmpty
            {
                FlowLayout(spacing: 4) {
                    // Open as tab indicator
                    if isOpenAsTab {
                        Text(Strings.Card.open)
                            .font(.caption2)
                            .fontWeight(.medium)
                            .lineLimit(1)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                Capsule()
                                    .fill(columnColor.opacity(0.3))
                            )
                            .foregroundColor(columnColor)
                    }

                    // Wired indicator - shows when LLM has called get for this terminal
                    if card.isWired {
                        Text(Strings.Card.wired)
                            .font(.caption2)
                            .fontWeight(.medium)
                            .lineLimit(1)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                Capsule()
                                    .fill(Color.green.opacity(0.3))
                            )
                            .foregroundColor(.green)
                            .help(Strings.Card.wiredHelp)
                    }

                    // LIVE indicator - shows when terminal has an active background session
                    if hasActiveSession && !isOpenAsTab {
                        Text(Strings.Card.live)
                            .font(.caption2)
                            .fontWeight(.bold)
                            .lineLimit(1)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                Capsule()
                                    .fill(Color.red.opacity(0.3))
                            )
                            .foregroundColor(.red)
                            .help(Strings.Card.liveHelp)
                    }

                    // TMUX badge - shows when terminal uses tmux backend AND tmux is available
                    // (cards with tmux backend fall back to direct if tmux is unavailable)
                    if SettingsStore.shared.effectiveBackend(card: card.backend).usesTmux && tmuxManager.isAvailable {
                        Text(Strings.Card.tmux)
                            .font(.caption2)
                            .fontWeight(.bold)
                            .lineLimit(1)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                Capsule()
                                    .fill(Color.purple.opacity(0.3))
                            )
                            .foregroundColor(.purple)
                            .help(Strings.Card.tmuxHelp)
                    }

                    // User badges (after special badges)
                    ForEach(badges, id: \.self) { badge in
                        Text(badge)
                            .font(.caption2)
                            .fontWeight(.medium)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: chipMaxWidth, alignment: .leading)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                Capsule()
                                    .fill(columnColor.opacity(0.2))
                            )
                            .foregroundColor(columnColor)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Description
            if !card.description.isEmpty {
                Text(card.description)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
                    .truncationMode(.tail)
            }

            // Working directory hint
            Text(shortenPath(card.workingDirectory))
                .font(.caption2)
                .foregroundColor(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)

            // Tags (at bottom since they can be verbose)
            if !card.tags.isEmpty {
                FlowLayout(spacing: 4) {
                    ForEach(card.tags) { tag in
                        TagView(tag: tag)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(cardBackground)
                .shadow(color: .black.opacity(isHovering ? 0.2 : 0.1), radius: isHovering ? 4 : 2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.accentColor.opacity(isHovering ? 0.5 : 0), lineWidth: 2)
        )
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovering = hovering
            }
        }
        .onTapGesture {
            onSelect()
        }
        .contextMenu {
            Button {
                onSelect()
            } label: {
                Label(Strings.Card.open, systemImage: "macwindow")
            }
            if VSCodeLink.isAvailable {
                Button {
                    VSCodeLink.open(cardId: card.id)
                } label: {
                    Label(Strings.Card.openInVSCode, systemImage: "chevron.left.forwardslash.chevron.right")
                }
            }

            // Launch family for a non-live card — mirrors the sidebar worktree
            // menu, keyed off whatever the card resolves back to.
            if !hasActiveSession, let actions = launchActions {
                let opts = CardLaunchResolver().resolve(card)
                Divider()
                if (opts.showsLaunchItem && opts.effectiveHarnessName != nil) || opts.canLaunchHarness {
                    LaunchMenuItems(
                        name: opts.effectiveHarnessName,
                        quickLaunch: opts.showsLaunchItem ? { actions.launchHarness(card) } : nil,
                        openSheet: opts.canLaunchHarness ? { actions.runWithFocus(card) } : nil,
                        focuses: opts.canLaunchHarness
                            ? opts.focuses.map { focusName in
                                LaunchMenuItems.Focus(name: focusName) { actions.quickLaunchFocus(card, focusName) }
                            } : [])
                    Divider()
                }
                // Fresh plain terminal at the card's directory — a new card, so
                // it never re-attaches to the card's (possibly stale) session.
                Button {
                    actions.quickTerminal(card)
                } label: {
                    Label(Strings.Sidebar.newTerminal, systemImage: LaunchMenuIcon.quickTerminal)
                }
                Divider()
            }

            Button(Strings.Card.edit) {
                onEdit()
            }
            Button(Strings.Card.duplicate) {
                onDuplicate()
            }
            Divider()
            Button(card.isFavourite ? Strings.Card.unpin : Strings.Card.pin) {
                onToggleFavourite()
            }
            if hasActiveSession {
                Divider()
                Button(Strings.Card.closeSession) {
                    onCloseSession()
                }
                Button(Strings.Card.restartSession) {
                    onRestartSession()
                }
                Button(Strings.Card.killTerminal, role: .destructive) {
                    onKillTerminal()
                }
            }
            Divider()
            Button(Strings.Card.delete, role: .destructive) {
                showDeleteConfirmation = true
            }
        }
        .alert(Strings.Delete.title, isPresented: $showDeleteConfirmation) {
            Button(Strings.Delete.cancel, role: .cancel) {}
            Button(Strings.Delete.confirm, role: .destructive) {
                onDelete()
            }
        } message: {
            Text(Strings.Delete.message(card.title))
        }
    }

    private func shortenPath(_ path: String) -> String {
        let home = NSHomeDirectory()
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }
}

struct TagView: View {
    let tag: Tag

    var body: some View {
        HStack(spacing: 2) {
            Text(tag.key)
                .fontWeight(.medium)
                .lineLimit(1)
            Text(":")
            Text(tag.value)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .font(.caption2)
        .frame(maxWidth: chipMaxWidth, alignment: .leading)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(
            Capsule()
                .fill(Color.accentColor.opacity(0.2))
        )
    }
}

/// Simple flow layout for tags
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let result = arrangeSubviews(proposal: proposal, subviews: subviews)
        return result.size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrangeSubviews(proposal: proposal, subviews: subviews)

        for (index, subview) in subviews.enumerated() where index < result.positions.count {
            let position = result.positions[index]
            subview.place(
                at: CGPoint(x: bounds.minX + position.x, y: bounds.minY + position.y), proposal: .unspecified)
        }
    }

    private func arrangeSubviews(proposal: ProposedViewSize, subviews: Subviews) -> (size: CGSize, positions: [CGPoint])
    {
        let maxWidth = proposal.width ?? .infinity
        var positions: [CGPoint] = []
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var lineHeight: CGFloat = 0
        var totalHeight: CGFloat = 0
        var totalWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)

            if currentX + size.width > maxWidth && currentX > 0 {
                currentX = 0
                currentY += lineHeight + spacing
                lineHeight = 0
            }

            positions.append(CGPoint(x: currentX, y: currentY))

            lineHeight = max(lineHeight, size.height)
            currentX += size.width + spacing
            totalWidth = max(totalWidth, currentX - spacing)
            totalHeight = currentY + lineHeight
        }

        return (CGSize(width: totalWidth, height: totalHeight), positions)
    }
}
