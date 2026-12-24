import Foundation
import XCTest

@testable import TermQ

/// The sidebar tabs' ⌃⌘ shortcuts: their keys, when each tab is available,
/// and what picking one does.
@MainActor
final class SidebarTabTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() async throws {
        suiteName = "SidebarTabTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    /// Factories can't have its first letter: ⌃⌘F is Wheelhouse focus mode.
    func test_shortcutKeys_areDistinctFirstLettersButForFactories() {
        let keys = SidebarTab.allCases.map(\.shortcutKey)
        XCTAssertEqual(Set(keys).count, keys.count)
        XCTAssertFalse(keys.contains("f"))
        XCTAssertFalse(keys.contains("m"), "⌃⌘M opens Settings > Marketplaces")
        for tab in SidebarTab.allCases where tab != .factories {
            XCTAssertEqual(tab.shortcutKey, Character(tab.label.prefix(1).lowercased()))
        }
    }

    private func available(
        harness: Bool = false, ynhMissing: Bool = false, factory: Bool = false, wheelhouse: Bool = false
    ) -> [SidebarTab] {
        SidebarTab.allCases.filter {
            $0.isAvailable(
                harnessTabEnabled: harness, ynhMissing: ynhMissing, factoryTabEnabled: factory,
                wheelhouseTabEnabled: wheelhouse)
        }
    }

    func test_eachTab_followsItsOwnSetting() {
        XCTAssertEqual(available(), [.repositories])
        XCTAssertEqual(available(harness: true), [.repositories, .harnesses])
        XCTAssertEqual(available(factory: true), [.repositories, .factories])
        XCTAssertEqual(available(wheelhouse: true), [.repositories, .wheelhouses])
        XCTAssertEqual(
            available(harness: true, factory: true, wheelhouse: true),
            [.repositories, .harnesses, .factories, .wheelhouses])
    }

    func test_harnesses_needYnh_theOthersDoNot() {
        XCTAssertEqual(
            available(harness: true, ynhMissing: true, factory: true, wheelhouse: true),
            [.repositories, .factories, .wheelhouses])
    }

    /// Marketplaces was a tab until it moved to Settings.
    func test_aStoredMarketplacesTab_opensRepositories() {
        defaults.set("marketplaces", forKey: "sidebar.selectedTab")
        XCTAssertEqual(SidebarState(defaults: defaults).selectedTab, .repositories)
    }

    func test_activatingAnotherTab_leavesWheelhouseFocusMode() {
        let sidebar = SidebarState(defaults: defaults)
        let stage = WheelhouseStage(defaults: defaults)
        stage.focusMode = true
        SidebarTabCommands.activate(.repositories, sidebar: sidebar, stage: stage)
        XCTAssertFalse(stage.focusMode)
        XCTAssertEqual(sidebar.selectedTab, .repositories)
    }

    func test_activatingWheelhouses_keepsFocusMode() {
        let sidebar = SidebarState(defaults: defaults)
        let stage = WheelhouseStage(defaults: defaults)
        stage.focusMode = true
        SidebarTabCommands.activate(.wheelhouses, sidebar: sidebar, stage: stage)
        XCTAssertTrue(stage.focusMode)
        XCTAssertEqual(sidebar.selectedTab, .wheelhouses)
    }
}
