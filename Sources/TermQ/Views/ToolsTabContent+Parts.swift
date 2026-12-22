extension ToolsTabContent {
    /// The groups of tools this view shows: Settings spreads them over its
    /// Integrations, Git & Stacks, Harnesses and Factories sections.
    enum Part: CaseIterable {
        case mcp, cli, tmux, gh, stackProviders, ynh, ynf
    }
}
