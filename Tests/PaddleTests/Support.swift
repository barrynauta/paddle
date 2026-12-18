import Foundation
import XCTest

/// A temporary folder, removed after the test.
final class TempDir {
    let url: URL
    init() {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("paddle-test-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    deinit { try? FileManager.default.removeItem(at: url) }

    @discardableResult
    func file(_ name: String, executable: Bool = false, contents: String = "x\n") -> String {
        let p = url.appendingPathComponent(name).path
        FileManager.default.createFile(atPath: p, contents: Data(contents.utf8),
                                       attributes: [.posixPermissions: executable ? 0o755 : 0o644])
        return p
    }
}

/// The built paddle binary, next to the test bundle.
var paddleBinary: URL {
    let products = Bundle(for: TempDir.self).bundleURL.deletingLastPathComponent()
    return products.appendingPathComponent("paddle")
}

/// Runs the paddle binary with PADDLE_HOME set, so the stop switch and the log stay in a temp folder.
func runPaddle(_ args: [String], home: URL, stdin: String = "", timeout: TimeInterval = 15) -> (status: Int32, out: String) {
    let p = Process()
    p.executableURL = paddleBinary
    p.arguments = args
    p.environment = ["PADDLE_HOME": home.path, "PATH": "/usr/bin:/bin", "HOME": home.path]
    let inPipe = Pipe(), outPipe = Pipe()
    p.standardInput = inPipe
    p.standardOutput = outPipe
    p.standardError = FileHandle.nullDevice
    try! p.run()
    inPipe.fileHandleForWriting.write(Data(stdin.utf8))
    try? inPipe.fileHandleForWriting.close()
    let deadline = Date().addingTimeInterval(timeout)
    while p.isRunning && Date() < deadline { usleep(20_000) }
    if p.isRunning { p.terminate() }
    let out = String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    return (p.terminationStatus, out)
}
