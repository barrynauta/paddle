import XCTest
@testable import paddle

/// Waking up the pages of Chrome and Electron apps, with a stand-in for the app.
final class WebAccessTests: XCTestCase {
    final class Apps {
        var on: Set<String> = []
        var calls: [String] = []
        var gone: Set<pid_t> = []
        var exits = 0
        /// deaf: the flag never reads as on, as in Electron.
        func hands(deaf: Bool = false) -> WebAccess.Hands {
            WebAccess.Hands(isOn: { pid, f in !deaf && self.on.contains("\(pid) \(f)") },
                            set: { pid, f, v in
                                self.calls.append("\(pid) \(f) \(v)")
                                if v { self.on.insert("\(pid) \(f)") } else { self.on.remove("\(pid) \(f)") }
                            },
                            isRunning: { !self.gone.contains($0.pid) },
                            atExit: { self.exits += 1 })
        }
    }

    func launch(_ pid: pid_t, _ t: TimeInterval = 0) -> WebAccess.Launch { .init(pid: pid, date: Date(timeIntervalSince1970: t)) }

    func testWhichFlag() throws {
        for id in ["com.google.Chrome", "com.google.Chrome.beta", "com.brave.Browser", "com.microsoft.edgemac"] {
            XCTAssertEqual(WebAccess.flag(bundle: id, url: nil), WebAccess.chromium, id)
        }
        for id in ["com.apple.Safari", "com.google.chromecast", "com.apple.finder", nil] {
            XCTAssertNil(WebAccess.flag(bundle: id, url: URL(fileURLWithPath: "/System/Applications/Calculator.app")), id ?? "nil")
        }
        let dir = TempDir()
        let app = dir.url.appendingPathComponent("Some.app")
        XCTAssertNil(WebAccess.flag(bundle: "org.example.some", url: app))
        try FileManager.default.createDirectory(at: app.appendingPathComponent("Contents/Frameworks/Electron Framework.framework"),
                                                withIntermediateDirectories: true)
        XCTAssertEqual(WebAccess.flag(bundle: "org.example.some", url: app), WebAccess.electron)
    }

    func testOnlyTheAppBeingReadAndOnlyOnce() {
        let apps = Apps(), web = WebAccess(hands: apps.hands())
        XCTAssertTrue(web.wake(launch(1), flag: WebAccess.chromium))
        XCTAssertFalse(web.wake(launch(1), flag: WebAccess.chromium))
        XCTAssertEqual(apps.calls, ["1 AXEnhancedUserInterface true"])
        // The same pid as another run of an app is another app.
        web.restore()
        XCTAssertTrue(web.wake(launch(1, 99), flag: WebAccess.chromium))
    }

    func testRestoresOnlyWhatPaddleSet() {
        let apps = Apps()
        apps.on = ["2 AXEnhancedUserInterface"]  // VoiceOver had it on
        let web = WebAccess(hands: apps.hands())
        XCTAssertTrue(web.wake(launch(1), flag: WebAccess.chromium))
        XCTAssertFalse(web.wake(launch(2), flag: WebAccess.chromium))
        web.restore()
        web.restore()
        XCTAssertEqual(apps.calls, ["1 AXEnhancedUserInterface true", "1 AXEnhancedUserInterface false"])
        XCTAssertEqual(apps.on, ["2 AXEnhancedUserInterface"])
    }

    func testAFlagThatNeverReadsAsOnIsStillTakenBack() {
        let apps = Apps(), web = WebAccess(hands: apps.hands(deaf: true))
        XCTAssertTrue(web.wake(launch(1), flag: WebAccess.electron))
        web.restore()
        XCTAssertEqual(apps.calls, ["1 AXManualAccessibility true", "1 AXManualAccessibility false"])
    }

    func testNothingIsSetInAnAppThatTookOverThePid() {
        let apps = Apps(), web = WebAccess(hands: apps.hands())
        _ = web.wake(launch(1), flag: WebAccess.chromium)
        apps.gone = [1]
        web.restore()
        XCTAssertEqual(apps.calls.count, 1)
        XCTAssertEqual(apps.exits, 1)
    }

    func testWaitsUntilThePageStopsGrowing() {
        var looks = [(5, false), (5, false), (20, true), (90, true), (90, true), (91, true)]
        var n = 0
        WebAccess.wait(for: 5, pause: 0.001) { n += 1; return looks.removeFirst() }
        XCTAssertEqual(n, 5)  // the same size without a page is not enough
    }

    func testGivesUpWhenNoPageComes() {
        let start = Date()
        WebAccess.wait(for: 0.1, pause: 0.01) { (5, false) }
        XCTAssertLessThan(Date().timeIntervalSince(start), 2)
    }
}
