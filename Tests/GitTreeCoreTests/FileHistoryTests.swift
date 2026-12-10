import XCTest
@testable import GitTreeCore

final class FileHistoryTests: XCTestCase {
    func testLogPathFollowsRenames() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeFileHistory-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try await GitRepositoryFactory.initialize(path: dir.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: dir.path)
        _ = try await repo.run(["config", "user.name", "History User"])
        _ = try await repo.run(["config", "user.email", "history@example.com"])
        try "one\n".write(to: dir.appendingPathComponent("old.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["old.txt"])
        let first = try await repo.commit(message: "add old")
        _ = try await repo.run(["mv", "old.txt", "new.txt"])
        let renamed = try await repo.commit(message: "rename file")
        try "two\n".write(to: dir.appendingPathComponent("new.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["new.txt"])
        let changed = try await repo.commit(message: "edit renamed file")

        let page = try await repo.log(LogQuery(worktree: dir.path, scope: "head", limit: 20, path: "new.txt"))
        let hashes = Set(page.commits.map { $0.hash })
        XCTAssertTrue(hashes.contains(first))
        XCTAssertTrue(hashes.contains(renamed))
        XCTAssertTrue(hashes.contains(changed))
        XCTAssertEqual(page.commits.count, 3)
    }
}
