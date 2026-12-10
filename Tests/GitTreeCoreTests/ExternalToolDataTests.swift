import XCTest
@testable import GitTreeCore

final class ExternalToolDataTests: XCTestCase {
    private func makeRepo() async throws -> (URL, GitRepository) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeToolData-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try await GitRepositoryFactory.initialize(path: dir.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: dir.path)
        _ = try await repo.run(["config", "user.name", "Tool Tester"])
        _ = try await repo.run(["config", "user.email", "tool@example.com"])
        try "line one\nline two\n".write(to: dir.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["file.txt"])
        _ = try await repo.commit(message: "base")
        return (dir, repo)
    }

    func testWorktreeAndStagedVersions() async throws {
        let (dir, repo) = try await makeRepo()
        try "line one changed\nline two\n".write(to: dir.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        let worktree = RepoDiffOptions(worktree: dir.path, path: "file.txt")
        let old = try await repo.fileVersionData(path: "file.txt", side: .old, options: worktree)
        let new = try await repo.fileVersionData(path: "file.txt", side: .new, options: worktree)
        XCTAssertEqual(String(decoding: old ?? Data(), as: UTF8.self), "line one\nline two\n")
        XCTAssertEqual(String(decoding: new ?? Data(), as: UTF8.self), "line one changed\nline two\n")

        try await repo.stage(["file.txt"])
        let staged = RepoDiffOptions(worktree: dir.path, path: "file.txt", staged: true)
        let stagedOld = await repo.fileVersionData(path: "file.txt", side: .old, options: staged)
        let stagedNew = await repo.fileVersionData(path: "file.txt", side: .new, options: staged)
        XCTAssertEqual(String(decoding: stagedOld ?? Data(), as: UTF8.self), "line one\nline two\n")
        XCTAssertEqual(String(decoding: stagedNew ?? Data(), as: UTF8.self), "line one changed\nline two\n")
    }

    func testConflictVersions() async throws {
        let (dir, repo) = try await makeRepo()
        _ = try await repo.run(["checkout", "-q", "-b", "other"])
        try "line one theirs\nline two\n".write(to: dir.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["file.txt"])
        _ = try await repo.commit(message: "theirs")
        _ = try await repo.run(["checkout", "-q", "main"])
        try "line one ours\nline two\n".write(to: dir.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["file.txt"])
        _ = try await repo.commit(message: "ours")
        _ = try? await repo.run(["merge", "other"])
        let versions = await repo.conflictVersions(path: "file.txt")
        let base = String(decoding: versions.base ?? Data(), as: UTF8.self)
        let ours = String(decoding: versions.ours ?? Data(), as: UTF8.self)
        let theirs = String(decoding: versions.theirs ?? Data(), as: UTF8.self)
        XCTAssertEqual(base, "line one\nline two\n")
        XCTAssertEqual(ours, "line one ours\nline two\n")
        XCTAssertEqual(theirs, "line one theirs\nline two\n")
    }
}