import XCTest
@testable import GitTreeCore

final class SSHAskPassTests: XCTestCase {
    func testAskPassReturnsPasswordAndRejectsHostKeyPrompt() throws {
        let script = try XCTUnwrap(SSHAskPass.path())
        let fakeDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeFakeAskPass-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: fakeDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: fakeDirectory) }
        let fake = fakeDirectory.appendingPathComponent("osascript")
        try """
        #!/bin/sh
        cat >/dev/null
        printf 's3cret\n'
        """.write(to: fake, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)

        let environment = ProcessInfo.processInfo.environment.merging([
            "PATH": fakeDirectory.path + ":/usr/bin:/bin"
        ]) { _, new in new }

        let passphrase = try run(script: script, prompt: "Enter passphrase for key '/tmp/key':", environment: environment)
        XCTAssertEqual(passphrase.trimmingCharacters(in: .whitespacesAndNewlines), "s3cret")

        let hostKey = try run(script: script, prompt: "Are you sure you want to continue connecting (yes/no)?", environment: environment)
        XCTAssertTrue(hostKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

        let enabled = SSHAskPass.environment(enabled: true)
        XCTAssertEqual(enabled["SSH_ASKPASS"], script)
        XCTAssertEqual(enabled["SSH_ASKPASS_REQUIRE"], "force")
        XCTAssertTrue(SSHAskPass.environment(enabled: false).isEmpty)
    }

    private func run(script: String, prompt: String, environment: [String: String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [script, prompt]
        process.environment = environment
        let output = Pipe()
        process.standardOutput = output
        process.standardError = Pipe()
        try process.run()
        process.waitUntilExit()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        return String(decoding: data, as: UTF8.self)
    }
}
