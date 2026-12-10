import XCTest
@testable import GitTreeCore

final class CompareAndMultiPickTests: XCTestCase {
    private var dirs: [URL] = []
    override func tearDown() {
        for dir in dirs { try? FileManager.default.removeItem(at: dir) }
        dirs.removeAll()
        super.tearDown()
    }

    private func makeRepo() async throws -> (URL, GitRepository) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeCompare-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        dirs.append(dir)
        try await GitRepositoryFactory.initialize(path: dir.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: dir.path)
        _ = try await repo.run(["config", "user.name", "Compare Tester"])
        _ = try await repo.run(["config", "user.email", "compare@example.com"])
        return (dir, repo)
    }

    private func commit(_ repo: GitRepository, dir: URL, file: String, content: String, message: String) async throws -> String {
        try content.write(to: dir.appendingPathComponent(file), atomically: true, encoding: .utf8)
        try await repo.stage([file])
        return try await repo.commit(message: message)
    }

    func testCompareFilesAndDiff() async throws {
        let (dir, repo) = try await makeRepo()
        let base = try await commit(repo, dir: dir, file: "one.txt", content: "one\n", message: "one")
        _ = try await commit(repo, dir: dir, file: "two.txt", content: "two\n", message: "two")
        let target = try await commit(repo, dir: dir, file: "one.txt", content: "one changed\n", message: "three")
        let files = try await repo.compareFiles(base: base, target: target)
        XCTAssertEqual(Set(files.map { $0.path }), ["one.txt", "two.txt"])
        let diff = try await repo.compareDiff(base: base, target: target, path: "one.txt")
        XCTAssertEqual(diff.additions, 1)
        XCTAssertEqual(diff.deletions, 1)
    }

    func testCherryPickMultipleKeepsOrder() async throws {
        let (dir, repo) = try await makeRepo()
        let base = try await commit(repo, dir: dir, file: "base.txt", content: "base\n", message: "base")
        let first = try await commit(repo, dir: dir, file: "first.txt", content: "first\n", message: "first")
        let second = try await commit(repo, dir: dir, file: "second.txt", content: "second\n", message: "second")
        _ = try await repo.run(["checkout", "-q", "-b", "copy", base])
        let result = try await repo.cherryPick([first, second])
        XCTAssertTrue(result.ok, result.message)
        let log = try await repo.log(LogQuery(worktree: dir.path))
        XCTAssertEqual(log.commits.map { $0.subject }, ["second", "first", "base"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("first.txt").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("second.txt").path))
    }
}
