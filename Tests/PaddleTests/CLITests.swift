import XCTest

/// The paddle command line, run as a real process with PADDLE_HOME in a temp folder.
final class CLITests: XCTestCase {
    func testSelftestPasses() {
        let home = TempDir()
        let r = runPaddle(["selftest"], home: home.url, timeout: 60)
        XCTAssertEqual(r.status, 0, r.out)
        XCTAssertTrue(r.out.contains("All checks passed."))
        XCTAssertFalse(r.out.contains("FAIL"))
    }

    func testVersion() {
        let r = runPaddle(["version"], home: TempDir().url)
        XCTAssertTrue(r.out.hasPrefix("paddle "))
    }

    func testStopStartStatusAndLog() throws {
        let home = TempDir()
        XCTAssertTrue(runPaddle(["status"], home: home.url).out.hasPrefix("running"))
        let stop = runPaddle(["stop"], home: home.url)
        XCTAssertEqual(stop.status, 0, stop.out)
        XCTAssertTrue(FileManager.default.fileExists(atPath: home.url.appendingPathComponent(".config/paddle/stopped").path))
        XCTAssertTrue(runPaddle(["status"], home: home.url).out.hasPrefix("stopped"))
        XCTAssertEqual(runPaddle(["start"], home: home.url).status, 0)
        XCTAssertTrue(runPaddle(["status"], home: home.url).out.hasPrefix("running"))

        let log = home.url.appendingPathComponent("Library/Logs/paddle/actions.log")
        let attrs = try FileManager.default.attributesOfItem(atPath: log.path)
        XCTAssertEqual((attrs[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        let text = runPaddle(["log"], home: home.url).out
        XCTAssertTrue(text.contains("stopped by the user"))
        XCTAssertTrue(text.contains("started by the user"))
    }

    func testStopFailsLoudlyWhenTheSwitchCannotBeWritten() throws {
        let home = TempDir()
        // A file where the config folder should be: the stop switch cannot be created.
        FileManager.default.createFile(atPath: home.url.appendingPathComponent(".config").path, contents: Data())
        let r = runPaddle(["stop"], home: home.url)
        XCTAssertNotEqual(r.status, 0)
        XCTAssertTrue(r.out.contains("Could not stop"))
    }

    func testLogEscapesOldUnescapedLines() throws {
        let home = TempDir()
        let dir = home.url.appendingPathComponent("Library/Logs/paddle")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try "2026-12-18T10:00:00Z refused pressing \u{1b}]0;pwned\u{07} button\n".write(to: dir.appendingPathComponent("actions.log"), atomically: true, encoding: .utf8)
        let out = runPaddle(["log"], home: home.url).out
        XCTAssertFalse(out.contains("\u{1b}"))
        XCTAssertTrue(out.contains("\\u{1b}"))
    }

    func testCallRefusesWhenStopped() {
        let home = TempDir()
        _ = runPaddle(["stop"], home: home.url)
        let r = runPaddle(["call", "open", #"{"target":"tel:+3220000000"}"#], home: home.url)
        XCTAssertNotEqual(r.status, 0)
        XCTAssertTrue(r.out.contains("Paddle is stopped"))
    }
}
