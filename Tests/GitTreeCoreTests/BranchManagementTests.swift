import XCTest
@testable import GitTreeCore

final class BranchManagementTests: XCTestCase {
    private func prepare() async throws -> (URL, GitRepository) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeBranch-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try await GitRepositoryFactory.initialize(path: dir.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: dir.path)
        _ = try await repo.run(["config", "user.name", "Branch User"])
        _ = try await repo.run(["config", "user.email", "branch@example.com"])
        try "base\n".write(to: dir.appendingPathComponent("base.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["base.txt"])
        _ = try await repo.commit(message: "base")
        return (dir, repo)
    }

    func testRenameBranch() async throws {
        let (dir, repo) = try await prepare()
        defer { try? FileManager.default.removeItem(at: dir) }
        try await repo.createBranch(name: "old-name", startPoint: "HEAD", checkout: false)
        try await repo.renameBranch("old-name", "new-name")
        let branches = try await repo.branches()
        XCTAssertFalse(branches.contains { $0.name == "old-name" })
        XCTAssertTrue(branches.contains { $0.name == "new-name" })
    }

    func testSetAndUnsetUpstream() async throws {
        let (dir, repo) = try await prepare()
        defer { try? FileManager.default.removeItem(at: dir) }
        let bare = dir.appendingPathComponent("remote.git")
        let remote = try await GitRunner.shared.run(["init", "--bare", bare.path], cwd: nil, timeout: 60)
        XCTAssertEqual(remote.exitCode, 0)
        _ = try await repo.run(["remote", "add", "origin", bare.path])
        _ = try await repo.run(["push", "origin", "main"])
        try await repo.setUpstream(branch: "main", upstream: "origin/main")
        var upstream = try await repo.runText(["rev-parse", "--abbrev-ref", "--symbolic-full-name", "main@{upstream}"]).trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertEqual(upstream, "origin/main")
        try await repo.unsetUpstream(branch: "main")
        let config = try await repo.run(["config", "--get", "branch.main.merge"])
        XCTAssertNotEqual(config.exitCode, 0)
        try await repo.setUpstream(branch: "main", upstream: "origin/main")
        upstream = try await repo.runText(["rev-parse", "--abbrev-ref", "--symbolic-full-name", "main@{upstream}"]).trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertEqual(upstream, "origin/main")
        do {
            try await repo.setUpstream(branch: "main", upstream: "origin/missing")
            XCTFail("应拒绝不存在的上游")
        } catch {}
    }

    func testSquashMergeLeavesStagedChangesWithoutMergeCommit() async throws {
        let (dir, repo) = try await prepare()
        defer { try? FileManager.default.removeItem(at: dir) }
        _ = try await repo.run(["switch", "-c", "feature"])
        try "feature\n".write(to: dir.appendingPathComponent("feature.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["feature.txt"])
        _ = try await repo.commit(message: "feature work")
        _ = try await repo.run(["switch", "main"])
        let result = try await repo.merge(MergeOptions(source: "feature", squash: true))
        XCTAssertTrue(result.ok, result.message)
        let status = try await repo.status()
        XCTAssertTrue(status.files.contains { $0.path == "feature.txt" })
        let parents = try await repo.runText(["rev-list", "--parents", "-n", "1", "HEAD"]).trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertEqual(parents.split(separator: " ").count, 1, "squash 合并不移动 HEAD，应仍指向原提交")
    }
}