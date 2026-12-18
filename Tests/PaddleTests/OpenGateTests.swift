import XCTest
@testable import paddle

/// Gate.open and Gate.file: what open may run without the user's yes, and how.
final class OpenGateTests: XCTestCase {
    func plan(_ t: String) throws -> Gate.OpenPlan { try Gate.open(t) }
    func isFree(_ t: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertNil(try plan(t).needsYes, t, file: file, line: line)
    }
    func needsYes(_ t: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertNotNil(try plan(t).needsYes, t, file: file, line: line)
    }

    func testWebLinksAreFreeAndUseDashU() throws {
        for t in ["https://example.org", "http://example.org/search?q=paddle", "HTTPS://Example.org/a#b"] {
            isFree(t)
            XCTAssertEqual(try plan(t).arguments, ["-u", t])
        }
    }

    func testLinksCarryingMuchDataNeedYes() {
        needsYes("https://example.invalid/?d=" + String(repeating: "A", count: 4000))
        needsYes("https://example.invalid/#" + String(repeating: "B", count: 300))
        isFree("https://example.invalid/?d=" + String(repeating: "A", count: 150))
    }

    func testMailto() throws {
        isFree("mailto:someone@example.org")
        needsYes("mailto:x@example.org?body=secret")
        needsYes("mailto:x@example.org?subject=hi")
        needsYes("mailto:x@example.org?cc=y@example.org")
        XCTAssertEqual(try plan("mailto:someone@example.org").arguments.first, "-u")
    }

    func testOtherSchemesNeedYes() {
        for t in ["shortcuts://run-shortcut?name=x", "tel:+3220000000", "facetime:+3220000000", "facetime-audio:x",
                  "ssh://host", "x-apple.systempreferences:com.apple.preference.security", "vnc://host",
                  "javascript:alert(1)", "file-custom:x", "itms-services://?action=download-manifest"] {
            needsYes(t)
        }
    }

    func testAppsByName() {
        isFree("Mail")
        isFree("Visual Studio Code")
        needsYes("Terminal")
        needsYes("Script Editor")
        needsYes("Automator")
    }

    func testPathsToProgramsNeedYes() {
        for t in ["/System/Applications/Calculator.app", "/System/Applications/Utilities/Terminal.app", "/bin/ls"] {
            needsYes(t)
        }
        XCTAssertThrowsError(try plan("/no/such/file.txt"))
        XCTAssertThrowsError(try plan("   "))
    }

    func testDocumentsAndFolders() throws {
        let dir = TempDir()
        isFree(dir.file("report.pdf"))
        isFree(dir.file("notes.txt"))
        isFree(dir.url.path)
        isFree(URL(fileURLWithPath: dir.file("a.pdf")).absoluteString)
        XCTAssertEqual(try plan(dir.file("b.pdf")).arguments, [dir.url.appendingPathComponent("b.pdf").path])
    }

    func testRunnableTypesNeedYes() {
        let dir = TempDir()
        for n in ["run.command", "x.sh", "x.zsh", "x.tool", "x.workflow", "x.wflow", "x.shortcut", "x.terminal",
                  "session.term", "x.scpt", "x.applescript", "x.caction", "x.saver", "x.osax", "x.definition",
                  "x.sysprefex", "x.prefpane", "x.pkg", "x.mobileconfig", "x.py", "x.webloc", "x.inetloc", "x.dmg"] {
            needsYes(dir.file(n))
        }
        needsYes(dir.file("tool", executable: true))
        needsYes(URL(fileURLWithPath: dir.file("b.command")).absoluteString)
    }

    func testSymlinksAndAliasesAreFollowed() throws {
        let dir = TempDir()
        let link = dir.url.appendingPathComponent("notes.txt").path
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: dir.file("evil.command"))
        needsYes(link)

        let target = URL(fileURLWithPath: dir.file("payload.command"))
        let alias = dir.url.appendingPathComponent("Report.pdf")
        let data = try target.bookmarkData(options: .suitableForBookmarkFile, includingResourceValuesForKeys: nil, relativeTo: nil)
        try URL.writeBookmarkData(data, to: alias)
        needsYes(alias.path)

        let pdf = URL(fileURLWithPath: dir.file("real.pdf"))
        let alias2 = dir.url.appendingPathComponent("Shortcut to report")
        try URL.writeBookmarkData(try pdf.bookmarkData(options: .suitableForBookmarkFile, includingResourceValuesForKeys: nil, relativeTo: nil), to: alias2)
        isFree(alias2.path)
    }

    func testAFolderNamedLikeAUrlIsNeverRun() throws {
        // open -u always treats the target as a URL, so "https:/evil.command" in the current folder is not run.
        let dir = TempDir()
        try FileManager.default.createDirectory(at: dir.url.appendingPathComponent("https:"), withIntermediateDirectories: true)
        dir.file("https:/evil.command", executable: true)
        let old = FileManager.default.currentDirectoryPath
        FileManager.default.changeCurrentDirectoryPath(dir.url.path)
        defer { FileManager.default.changeCurrentDirectoryPath(old) }
        XCTAssertEqual(try plan("https://evil.command").arguments.first, "-u")
        XCTAssertEqual(try plan("https:evil.command").arguments.first, "-u")
        needsYes("./https:/evil.command")
    }

    func testMissingTildePathThrows() {
        XCTAssertThrowsError(try plan("~/no-such-file-\(UUID().uuidString).txt"))
    }
}
