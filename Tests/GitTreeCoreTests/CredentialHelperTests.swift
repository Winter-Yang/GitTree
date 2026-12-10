import XCTest
@testable import GitTreeCore

final class CredentialHelperTests: XCTestCase {
    func testAskPassReturnsUsernameAndPassword() throws {
        let credential = GitCredential(host: "example.com", username: "alice", password: "s3cret!")
        let environment = GitAskPass.environment(for: credential)
        let script = try XCTUnwrap(environment["GIT_ASKPASS"])
        XCTAssertEqual(environment["GITTREE_GIT_USERNAME"], "alice")
        XCTAssertEqual(environment["GITTREE_GIT_PASSWORD"], "s3cret!")

        let username = try run(script: script, prompt: "Username for 'https://example.com': ", environment: environment)
        XCTAssertEqual(username.trimmingCharacters(in: .whitespacesAndNewlines), "alice")
        let password = try run(script: script, prompt: "Password for 'https://alice@example.com': ", environment: environment)
        XCTAssertEqual(password.trimmingCharacters(in: .whitespacesAndNewlines), "s3cret!")
        let leaked = try run(script: script, prompt: "Password for 'https://evil.example.net': ", environment: environment)
        XCTAssertEqual(leaked.trimmingCharacters(in: .whitespacesAndNewlines), "")
        let suffixLeak = try run(script: script, prompt: "Password for 'https://notexample.com': ", environment: environment)
        XCTAssertEqual(suffixLeak.trimmingCharacters(in: .whitespacesAndNewlines), "")
    }

    func testAskPassMatchesHostWithPort() throws {
        let credential = GitCredential(host: "127.0.0.1:18080", username: "alice", password: "s3cret!")
        let environment = GitAskPass.environment(for: credential)
        let script = try XCTUnwrap(environment["GIT_ASKPASS"])
        let value = try run(script: script, prompt: "Password for 'http://alice@127.0.0.1:18080': ", environment: environment)
        XCTAssertEqual(value.trimmingCharacters(in: .whitespacesAndNewlines), "s3cret!")
    }

    private func run(script: String, prompt: String, environment: [String: String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [script, prompt]
        process.environment = ProcessInfo.processInfo.environment.merging(environment) { _, new in new }
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return String(decoding: data, as: UTF8.self)
    }
}