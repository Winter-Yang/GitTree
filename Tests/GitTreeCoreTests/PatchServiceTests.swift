import XCTest
@testable import GitTreeCore

final class PatchServiceTests: XCTestCase {
    func testExportCommitPatchAndApplyAfterReset() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreePatch-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try await GitRepositoryFactory.initialize(path: dir.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: dir.path)
        _ = try await repo.run(["config", "user.name", "Patch User"])
        _ = try await repo.run(["config", "user.email", "patch@example.com"])
        try "base\n".write(to: dir.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["file.txt"])
        let base = try await repo.commit(message: "base")
        try "changed\n".write(to: dir.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["file.txt"])
        let change = try await repo.commit(message: "change file")

        let patch = try await repo.formatPatch(commit: change)
        XCTAssertTrue(patch.contains("Subject: [PATCH] change file"))
        XCTAssertTrue(patch.contains("diff --git"))

        _ = try await repo.run(["reset", "--hard", base])
        let result = try await repo.applyPatch(patch)
        XCTAssertTrue(result.ok, result.message)
        let content = try String(contentsOfFile: dir.appendingPathComponent("file.txt").path, encoding: .utf8)
        XCTAssertEqual(content, "changed\n")
    }

    func testWorkingTreePatchRoundTrip() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreePatch-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try await GitRepositoryFactory.initialize(path: dir.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: dir.path)
        _ = try await repo.run(["config", "user.name", "Patch User"])
        _ = try await repo.run(["config", "user.email", "patch@example.com"])
        try "base\n".write(to: dir.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["file.txt"])
        _ = try await repo.commit(message: "base")
        try "draft\n".write(to: dir.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)

        let patch = try await repo.workingTreePatch()
        XCTAssertTrue(patch.contains("diff --git"))
        _ = try await repo.run(["checkout", "--", "file.txt"])
        let result = try await repo.applyPatch(patch)
        XCTAssertTrue(result.ok, result.message)
        let content = try String(contentsOfFile: dir.appendingPathComponent("file.txt").path, encoding: .utf8)
        XCTAssertEqual(content, "draft\n")
    }
}
