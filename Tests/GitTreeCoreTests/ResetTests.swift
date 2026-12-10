import XCTest
@testable import GitTreeCore

final class ResetTests: XCTestCase {
    private func makeRepo() async throws -> (URL, GitRepository, [String]) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeReset-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try await GitRepositoryFactory.initialize(path: dir.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: dir.path)
        _ = try await repo.run(["config", "user.name", "Reset Tester"])
        _ = try await repo.run(["config", "user.email", "reset@example.com"])
        var hashes: [String] = []
        for name in ["a", "b", "c"] {
            try "\(name)\n".write(to: dir.appendingPathComponent("\(name).txt"), atomically: true, encoding: .utf8)
            try await repo.stage(["\(name).txt"])
            hashes.append(try await repo.commit(message: "commit \(name)"))
        }
        return (dir, repo, hashes)
    }

    func testSoftResetKeepsIndexAndWorktree() async throws {
        let (dir, repo, hashes) = try await makeRepo()
        let result = try await repo.reset(to: hashes[0], mode: .soft)
        XCTAssertTrue(result.ok, result.message)
        let status = try await repo.status()
        XCTAssertEqual(status.stagedCount, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("c.txt").path))
        let head = try await repo.runText(["rev-parse", "HEAD"]).trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertEqual(head, hashes[0])
    }

    func testMixedResetKeepsWorktree() async throws {
        let (dir, repo, hashes) = try await makeRepo()
        let result = try await repo.reset(to: hashes[0], mode: .mixed)
        XCTAssertTrue(result.ok, result.message)
        let status = try await repo.status()
        XCTAssertEqual(status.stagedCount, 0)
        XCTAssertEqual(status.untrackedCount, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("c.txt").path))
    }

    func testHardResetRestoresCommitTree() async throws {
        let (dir, repo, hashes) = try await makeRepo()
        let result = try await repo.reset(to: hashes[0], mode: .hard)
        XCTAssertTrue(result.ok, result.message)
        let status = try await repo.status()
        XCTAssertTrue(status.isClean)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("b.txt").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("c.txt").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("a.txt").path))
    }
}
