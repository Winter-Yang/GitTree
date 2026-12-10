import XCTest
@testable import GitTreeCore

final class ConflictTests: XCTestCase {
    private var directories: [URL] = []

    override func tearDown() {
        for directory in directories { try? FileManager.default.removeItem(at: directory) }
        directories.removeAll()
        super.tearDown()
    }

    private func makeConflictRepo() async throws -> (URL, GitRepository) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeConflict-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        directories.append(dir)
        try await GitRepositoryFactory.initialize(path: dir.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: dir.path)
        _ = try await repo.run(["config", "user.name", "Conflict Tester"])
        _ = try await repo.run(["config", "user.email", "conflict@example.com"])
        try "base\n".write(to: dir.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["file.txt"])
        _ = try await repo.commit(message: "base")
        try await repo.createBranch(name: "feature", startPoint: "main", checkout: true)
        try "feature\n".write(to: dir.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["file.txt"])
        _ = try await repo.commit(message: "feature")
        try await repo.checkoutBranch("main")
        try "main\n".write(to: dir.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["file.txt"])
        _ = try await repo.commit(message: "main")
        return (dir, repo)
    }

    func testMergeConflictResolveAndContinue() async throws {
        let (_, repo) = try await makeConflictRepo()
        let result = try await repo.merge(MergeOptions(source: "feature"))
        XCTAssertFalse(result.ok)
        var status = try await repo.status()
        XCTAssertEqual(status.operation?.type, .merge)
        XCTAssertEqual(status.conflictCount, 1)
        XCTAssertFalse(status.operation?.canContinue ?? true)

        try await repo.resolveConflict(paths: ["file.txt"], resolution: .ours)
        status = try await repo.status()
        XCTAssertEqual(status.conflictCount, 0)
        XCTAssertEqual(status.operation?.type, .merge)

        let continued = try await repo.operationContinue(.merge)
        XCTAssertTrue(continued.ok, continued.message)
        status = try await repo.status()
        XCTAssertNil(status.operation)
        let contents = try String(contentsOfFile: repo.worktree + "/file.txt", encoding: .utf8)
        XCTAssertEqual(contents, "main\n")
    }

    func testMergeConflictAbort() async throws {
        let (_, repo) = try await makeConflictRepo()
        let result = try await repo.merge(MergeOptions(source: "feature"))
        XCTAssertFalse(result.ok)
        var status = try await repo.status()
        XCTAssertEqual(status.conflictCount, 1)
        try await repo.operationAbort(.merge)
        status = try await repo.status()
        XCTAssertNil(status.operation)
        XCTAssertEqual(status.conflictCount, 0)
        XCTAssertTrue(status.isClean)
    }
}