import XCTest
@testable import GitTreeCore

final class CloneConnectionTests: XCTestCase {
    func testRemoteConnectionCountsBranches() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeRemoteTest-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let repoDir = root.appendingPathComponent("repo")
        try FileManager.default.createDirectory(at: repoDir, withIntermediateDirectories: true)
        try await GitRepositoryFactory.initialize(path: repoDir.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: repoDir.path)
        _ = try await repo.run(["config", "user.name", "Remote User"])
        _ = try await repo.run(["config", "user.email", "remote@example.com"])
        try "x\n".write(to: repoDir.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["file.txt"])
        _ = try await repo.commit(message: "base")
        _ = try await repo.run(["branch", "feature"])

        let count = try await GitCloneService.testRemote(repoDir.path)
        XCTAssertEqual(count, 2)

        let emptyDir = root.appendingPathComponent("empty")
        try FileManager.default.createDirectory(at: emptyDir, withIntermediateDirectories: true)
        let initResult = try await GitRunner.shared.run(["init", "--bare", emptyDir.path], cwd: nil, timeout: 60)
        XCTAssertEqual(initResult.exitCode, 0)
        let emptyCount = try await GitCloneService.testRemote(emptyDir.path)
        XCTAssertEqual(emptyCount, 0)
    }

    func testRemoteConnectionFailsForInvalidURL() async {
        do {
            _ = try await GitCloneService.testRemote("/tmp/does-not-exist-\(UUID().uuidString)")
            XCTFail("expected failure")
        } catch {
            XCTAssertTrue(true)
        }
    }
}
