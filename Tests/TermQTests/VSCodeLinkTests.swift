import XCTest

@testable import TermQ

final class VSCodeLinkTests: XCTestCase {
    func test_url_namesTheExtensionAndCard() throws {
        let id = UUID()

        let url = try XCTUnwrap(VSCodeLink.url(forCard: id))

        XCTAssertEqual(url.absoluteString, "vscode://eyelock.termq-vscode/card?id=\(id.uuidString)")
    }
}
