import XCTest

@testable import TermQ

final class PluginContentsTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    private func write(_ path: String, _ text: String = "x") throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    private func plugin(
        _ source: PluginSourceSpec, _ found: MarketplaceFetcher.PluginContents
    )
        -> MarketplacePlugin
    {
        MarketplacePlugin(
            id: UUID(), name: "p", tags: [], source: source, picks: found.picks, skillsState: .eager,
            contentPath: found.contentPath)
    }

    func testManifestListedSkillIsPickedFromItsParentFolder() throws {
        try write(".claude-plugin/plugin.json", #"{"skills":["./.agents/skills/guide"]}"#)
        try write(".agents/skills/guide/SKILL.md")
        try write(".agents/skills/dev/SKILL.md")

        let found = MarketplaceFetcher.contents(ofPlugin: nil, in: root)
        XCTAssertEqual(found, .init(picks: ["guide"], contentPath: ".agents/skills"))

        let p = plugin(PluginSourceSpec(type: .url, url: "https://example.com/r.git"), found)
        XCTAssertEqual(p.includeSource(marketplaceURL: "u", folder: nil).path, ".agents/skills")
        // Selecting everything must still name the pick, or the sibling dev skill comes too.
        XCTAssertEqual(p.pickList(selected: ["guide"], available: ["guide"]), ["guide"])
    }

    func testSingleSkillFolderSource() throws {
        try write(".agents/skills/guide/SKILL.md")

        let found = MarketplaceFetcher.contents(ofPlugin: ".agents/skills/guide", in: root)

        XCTAssertEqual(found, .init(picks: ["guide"], contentPath: ".agents/skills"))
    }

    func testMixedKindsArePickedFromTheFolderHoldingThem() throws {
        try write(
            ".claude-plugin/plugin.json",
            #"{"skills":["./.agents/skills/a"],"agents":["./.agents/agents/b.md","../escape.md"]}"#)
        try write(".agents/skills/a/SKILL.md")
        try write(".agents/agents/b.md")

        let found = MarketplaceFetcher.contents(ofPlugin: nil, in: root)

        XCTAssertEqual(found, .init(picks: ["agents/b.md", "skills/a"], contentPath: ".agents"))
    }

    func testOwnArtifactsKeepTheSourcePathAndOmitPicksWhenAllSelected() throws {
        try write(".agents/skills/a/SKILL.md")

        let found = MarketplaceFetcher.contents(ofPlugin: ".agents", in: root)

        XCTAssertEqual(found, .init(picks: ["skills/a"]))
        let p = plugin(PluginSourceSpec(type: .gitSubdir, url: "u", path: ".agents"), found)
        XCTAssertEqual(p.pickList(selected: ["skills/a"], available: ["skills/a"]), [])
    }

    func testRelativeSourceResolvesContentPathInsideTheMarketplace() {
        let p = plugin(
            PluginSourceSpec(type: .relative, url: "./plugins/x"),
            .init(picks: ["a"], contentPath: "plugins/x/custom"))

        let source = p.includeSource(marketplaceURL: "https://example.com/m", folder: "tools")

        XCTAssertEqual(source.url, "https://example.com/m")
        XCTAssertEqual(source.path, "tools/plugins/x/custom")
    }
}
