import XCTest

@testable import TermQ

@MainActor
final class YNFDetectorTests: XCTestCase {
    private var dir: URL!

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("ynf-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func fakeYnf(_ name: String, _ script: String) throws -> String {
        let url = dir.appendingPathComponent(name)
        try "#!/bin/sh\n\(script)\n".write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url.path
    }

    func testMissingWhenNoCandidateExists() async {
        let detector = YNFDetector(candidates: [dir.appendingPathComponent("none").path])
        await detector.detect()
        XCTAssertEqual(detector.status, .missing)
        XCTAssertNil(detector.version)
    }

    /// ynf takes --format before the command and refuses it after.
    func testReadsTheVersionWithTheGlobalFlagFirst() async throws {
        let path = try fakeYnf(
            "ynf", #"[ "$*" = "--format json version" ] && echo '{"version": "0.5.0+abc"}' || exit 2"#)
        let detector = YNFDetector(candidates: [dir.appendingPathComponent("none").path, path])
        await detector.detect()
        XCTAssertEqual(detector.status, .ready(ynfPath: path))
        XCTAssertEqual(detector.version, "0.5.0+abc")
    }

    func testABinaryThatCannotSayItsVersionIsStillInstalled() async throws {
        let path = try fakeYnf("ynf", "exit 1")
        let detector = YNFDetector(candidates: [path])
        await detector.detect()
        XCTAssertEqual(detector.status, .ready(ynfPath: path))
        XCTAssertNil(detector.version)
    }

    func testRedetectNoticesARemoval() async throws {
        let path = try fakeYnf("ynf", #"echo '{"version": "0.5.0"}'"#)
        let detector = YNFDetector(candidates: [path])
        await detector.detect()
        try FileManager.default.removeItem(atPath: path)
        await detector.detect()
        XCTAssertEqual(detector.status, .missing)
        XCTAssertNil(detector.version)
    }
}
