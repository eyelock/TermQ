import XCTest

/// Every language file must load as Foundation loads it. A stray character or
/// an unescaped quote silently drops everything after it.
final class LocalizationFilesTests: XCTestCase {
    func testEveryLanguageFileLoadsEveryEnglishKey() throws {
        let resources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/TermQ/Resources")
        func keys(_ language: String) -> Set<String> {
            let file = resources.appendingPathComponent("\(language).lproj/Localizable.strings")
            let loaded = NSDictionary(contentsOf: file) as? [String: String]
            return Set((loaded ?? [:]).keys)
        }
        let english = keys("en")
        XCTAssertGreaterThan(english.count, 1000)
        let languages = try FileManager.default.contentsOfDirectory(atPath: resources.path)
            .filter { $0.hasSuffix(".lproj") }.map { String($0.dropLast(6)) }.sorted()
        XCTAssertGreaterThan(languages.count, 30)
        for language in languages {
            let missing = english.subtracting(keys(language))
            XCTAssertTrue(missing.isEmpty, "\(language) does not load \(missing.count) keys")
        }
    }
}
