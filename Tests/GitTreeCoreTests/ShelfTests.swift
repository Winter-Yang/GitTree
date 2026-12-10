import XCTest
@testable import GitTreeCore

final class ShelfTests: XCTestCase {
    func testShelveAndApplyRestoresTrackedAndUntrackedChanges() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeShelf-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try await GitRepositoryFactory.initialize(path: dir.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: dir.path)
        _ = try await repo.run(["config", "user.name", "Shelf Tester"])
        _ = try await repo.run(["config", "user.email", "shelf@example.com"])
        try "base\n".write(to: dir.appendingPathComponent("tracked.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["tracked.txt"])
        _ = try await repo.commit(message: "base")
        try "changed\n".write(to: dir.appendingPathComponent("tracked.txt"), atomically: true, encoding: .utf8)
        try "new\n".write(to: dir.appendingPathComponent("untracked.txt"), atomically: true, encoding: .utf8)

        let id = UUID().uuidString
        let shelf = try await repo.createShelf(id: id, title: "验收", message: "WIP", includeUntracked: true)
        XCTAssertEqual(shelf.fileCount, 2)
        var status = try await repo.status()
        XCTAssertTrue(status.isClean)

        let shelfFiles = try await repo.stashFiles(shelf.selector)
        XCTAssertEqual(Set(shelfFiles.map { $0.path }), ["tracked.txt", "untracked.txt"])
        let shelfDiff = try await repo.stashDiff(shelf.selector, path: "tracked.txt")
        XCTAssertEqual(shelfDiff.additions, 1)
        XCTAssertEqual(shelfDiff.deletions, 1)

        let allHistory = try await repo.log(LogQuery(worktree: dir.path, scope: "all"))
        XCTAssertFalse(allHistory.commits.contains(where: { $0.hash == shelf.oid }))

        let result = try await repo.applyShelf(id)
        XCTAssertTrue(result.ok, result.message)
        status = try await repo.status()
        XCTAssertEqual(status.untrackedCount, 1)
        XCTAssertEqual(status.unstagedCount, 1)
        let content = try String(contentsOfFile: dir.appendingPathComponent("tracked.txt").path, encoding: .utf8)
        XCTAssertEqual(content, "changed\n")
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("untracked.txt").path))

        try await repo.deleteShelf(id)
        let ref = try await repo.run(["rev-parse", "--verify", "refs/gittree/shelves/\(id)"])
        XCTAssertNotEqual(ref.exitCode, 0)
    }

    func testShelveRejectsCleanRepository() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeShelfClean-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try await GitRepositoryFactory.initialize(path: dir.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: dir.path)
        _ = try await repo.run(["config", "user.name", "Shelf Tester"])
        _ = try await repo.run(["config", "user.email", "shelf@example.com"])
        try "base\n".write(to: dir.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["file.txt"])
        _ = try await repo.commit(message: "base")
        do {
            _ = try await repo.createShelf(id: UUID().uuidString, title: "x", message: "", includeUntracked: true)
            XCTFail("Expected shelf creation to fail")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("没有可搁置"))
        }
    }
}