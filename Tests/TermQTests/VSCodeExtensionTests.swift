import XCTest

@testable import TermQ

@MainActor
final class VSCodeExtensionTests: XCTestCase {
    private func defaults() -> UserDefaults {
        let name = "VSCodeExtensionTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
        return UserDefaults(suiteName: name)!
    }

    func test_installedVersion_readsItsOwnLine() {
        let listing = "ms.python@1.0.0\neyelock.termq-vscode@0.2.0\n"

        XCTAssertEqual(VSCodeExtension.installedVersion(in: listing), "0.2.0")
        XCTAssertNil(VSCodeExtension.installedVersion(in: "ms.python@1.0.0\n"))
    }

    func test_status_offersOnlyANewerExtension() {
        XCTAssertEqual(VSCodeExtension.status(installed: nil, bundled: "0.2.0"), .notInstalled)
        XCTAssertEqual(VSCodeExtension.status(installed: "0.2.0", bundled: "0.2.0"), .current("0.2.0"))
        XCTAssertEqual(VSCodeExtension.status(installed: "0.10.0", bundled: "0.9.0"), .current("0.10.0"))
        XCTAssertEqual(
            VSCodeExtension.status(installed: "0.9.0", bundled: "0.10.0"),
            .updateAvailable(installed: "0.9.0", bundled: "0.10.0"))
    }

    func test_status_withoutVSCodeIsUnavailable() async {
        let sut = VSCodeExtension(
            bundled: .init(vsix: URL(fileURLWithPath: "/tmp/x.vsix"), version: "1.0.0"),
            locateCLI: { nil },
            commandRunner: LiveYNHCommandRunner(),
            defaults: defaults())

        await sut.refresh()

        XCTAssertEqual(sut.status, .unavailable)
        XCTAssertNil(sut.updateToOffer)
    }

    /// A script stands in for `code`, listing an old version.
    func test_updateToOffer_isNotRepeatedOnceDeclined() async throws {
        let script = FileManager.default.temporaryDirectory
            .appendingPathComponent("code-\(UUID().uuidString).sh")
        try "#!/bin/sh\necho eyelock.termq-vscode@0.1.0\n".write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        addTeardownBlock { try? FileManager.default.removeItem(at: script) }
        let sut = VSCodeExtension(
            bundled: .init(vsix: URL(fileURLWithPath: "/tmp/x.vsix"), version: "0.2.0"),
            locateCLI: { script.path },
            commandRunner: LiveYNHCommandRunner(),
            defaults: defaults())

        await sut.refresh()
        XCTAssertEqual(sut.updateToOffer, "0.2.0")
        sut.decline("0.2.0")

        XCTAssertNil(sut.updateToOffer)
    }
}
