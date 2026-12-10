import XCTest
@testable import GitTreeCore

final class PushOptionsTests: XCTestCase {
    func testPushTagsTogetherWithBranch() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreePushTags-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let repoDir = root.appendingPathComponent("repo")
        let bareDir = root.appendingPathComponent("remote.git")
        try FileManager.default.createDirectory(at: repoDir, withIntermediateDirectories: true)
        try await GitRepositoryFactory.initialize(path: repoDir.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: repoDir.path)
        _ = try await repo.run(["config", "user.name", "Push User"])
        _ = try await repo.run(["config", "user.email", "push@example.com"])
        try "base\n".write(to: repoDir.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["file.txt"])
        _ = try await repo.commit(message: "base")
        _ = try await repo.run(["tag", "v1.0.0"])
        let bare = try await GitRunner.shared.run(["init", "--bare", bareDir.path], cwd: nil, timeout: 60)
        XCTAssertEqual(bare.exitCode, 0)
        _ = try await repo.run(["remote", "add", "origin", bareDir.path])

        let result = try await repo.push(PushOptions(remote: "origin", branch: "main", tags: true))
        XCTAssertTrue(result.ok, result.message)
        let refs = try await GitRunner.shared.run(["--git-dir", bareDir.path, "for-each-ref", "--format=%(refname)"], cwd: nil, timeout: 30)
        let names = refs.stdoutText
        XCTAssertTrue(names.contains("refs/heads/main"))
        XCTAssertTrue(names.contains("refs/tags/v1.0.0"))
    }

    func testPushAllBranches() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreePushAll-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let repoDir = root.appendingPathComponent("repo")
        let bareDir = root.appendingPathComponent("remote.git")
        try FileManager.default.createDirectory(at: repoDir, withIntermediateDirectories: true)
        try await GitRepositoryFactory.initialize(path: repoDir.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: repoDir.path)
        _ = try await repo.run(["config", "user.name", "Push User"])
        _ = try await repo.run(["config", "user.email", "push@example.com"])
        try "base\n".write(to: repoDir.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["file.txt"])
        _ = try await repo.commit(message: "base")
        _ = try await repo.run(["branch", "feature"])
        let bare = try await GitRunner.shared.run(["init", "--bare", bareDir.path], cwd: nil, timeout: 60)
        XCTAssertEqual(bare.exitCode, 0)
        _ = try await repo.run(["remote", "add", "origin", bareDir.path])
        let result = try await repo.push(PushOptions(remote: "origin", all: true))
        XCTAssertTrue(result.ok, result.message)
        let refs = try await GitRunner.shared.run(["--git-dir", bareDir.path, "for-each-ref", "--format=%(refname)"], cwd: nil, timeout: 30)
        XCTAssertTrue(refs.stdoutText.contains("refs/heads/main"))
        XCTAssertTrue(refs.stdoutText.contains("refs/heads/feature"))
    }
}
