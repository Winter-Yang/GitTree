import XCTest
@testable import GitTreeCore

final class RebaseTests: XCTestCase {
    private var dirs: [URL] = []

    override func tearDown() {
        for dir in dirs { try? FileManager.default.removeItem(at: dir) }
        dirs.removeAll()
        super.tearDown()
    }

    private func makeRepo() async throws -> (URL, GitRepository) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeRebase-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        dirs.append(dir)
        try await GitRepositoryFactory.initialize(path: dir.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: dir.path)
        _ = try await repo.run(["config", "user.name", "Rebase Tester"])
        _ = try await repo.run(["config", "user.email", "rebase@example.com"])
        return (dir, repo)
    }

    private func makeCommit(_ repo: GitRepository, dir: URL, file: String, content: String, message: String) async throws {
        try content.write(to: dir.appendingPathComponent(file), atomically: true, encoding: .utf8)
        try await repo.stage([file])
        _ = try await repo.commit(message: message)
    }

    func testPrepareCandidatesOldestFirst() async throws {
        let (dir, repo) = try await makeRepo()
        try await makeCommit(repo, dir: dir, file: "a.txt", content: "a\n", message: "A")
        try await makeCommit(repo, dir: dir, file: "b.txt", content: "b\n", message: "B")
        try await makeCommit(repo, dir: dir, file: "c.txt", content: "c\n", message: "C")
        let all = try await repo.rebaseCandidates(base: nil)
        let prep = try await repo.prepareInteractiveRebase(from: all[0].hash)
        XCTAssertEqual(prep.commits.map { $0.subject }, ["A", "B", "C"])
        XCTAssertEqual(prep.base, nil)
    }

    func testDropCommit() async throws {
        let (dir, repo) = try await makeRepo()
        try await makeCommit(repo, dir: dir, file: "a.txt", content: "a\n", message: "A")
        try await makeCommit(repo, dir: dir, file: "b.txt", content: "b\n", message: "B")
        try await makeCommit(repo, dir: dir, file: "c.txt", content: "c\n", message: "C")
        let commits = try await repo.rebaseCandidates(base: nil)
        let items = [
            RebaseTodoItem(action: .pick, hash: commits[0].hash, subject: "A"),
            RebaseTodoItem(action: .drop, hash: commits[1].hash, subject: "B"),
            RebaseTodoItem(action: .pick, hash: commits[2].hash, subject: "C")
        ]
        let result = try await repo.interactiveRebase(base: nil, items: items, autostash: false)
        XCTAssertTrue(result.ok, result.message)
        let log = try await repo.log(LogQuery(worktree: dir.path))
        XCTAssertEqual(log.commits.map { $0.subject }, ["C", "A"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("b.txt").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("c.txt").path))
    }

    func testReorderCommits() async throws {
        let (dir, repo) = try await makeRepo()
        try await makeCommit(repo, dir: dir, file: "a.txt", content: "a\n", message: "A")
        try await makeCommit(repo, dir: dir, file: "b.txt", content: "b\n", message: "B")
        try await makeCommit(repo, dir: dir, file: "c.txt", content: "c\n", message: "C")
        let commits = try await repo.rebaseCandidates(base: nil)
        let items = [
            RebaseTodoItem(action: .pick, hash: commits[2].hash, subject: "C"),
            RebaseTodoItem(action: .pick, hash: commits[0].hash, subject: "A"),
            RebaseTodoItem(action: .pick, hash: commits[1].hash, subject: "B")
        ]
        let result = try await repo.interactiveRebase(base: nil, items: items, autostash: false)
        XCTAssertTrue(result.ok, result.message)
        let log = try await repo.log(LogQuery(worktree: dir.path))
        XCTAssertEqual(log.commits.map { $0.subject }, ["B", "A", "C"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("a.txt").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("b.txt").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("c.txt").path))
    }

    func testRewordCommitMessage() async throws {
        let (dir, repo) = try await makeRepo()
        try await makeCommit(repo, dir: dir, file: "a.txt", content: "a\n", message: "A")
        try await makeCommit(repo, dir: dir, file: "b.txt", content: "b\n", message: "B")
        try await makeCommit(repo, dir: dir, file: "c.txt", content: "c\n", message: "C")
        let commits = try await repo.rebaseCandidates(base: nil)
        let items = [
            RebaseTodoItem(action: .pick, hash: commits[0].hash, subject: "A"),
            RebaseTodoItem(action: .reword, hash: commits[1].hash, subject: "B", newMessage: "B reworded"),
            RebaseTodoItem(action: .pick, hash: commits[2].hash, subject: "C")
        ]
        let result = try await repo.interactiveRebase(base: nil, items: items, autostash: false)
        XCTAssertTrue(result.ok, result.message)
        let log = try await repo.log(LogQuery(worktree: dir.path))
        XCTAssertEqual(log.commits.map { $0.subject }, ["C", "B reworded", "A"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("b.txt").path))
        let content = try String(contentsOfFile: dir.appendingPathComponent("b.txt").path, encoding: .utf8)
        XCTAssertEqual(content, "b\n")
    }

    func testSquashCommit() async throws {
        let (dir, repo) = try await makeRepo()
        try await makeCommit(repo, dir: dir, file: "a.txt", content: "a\n", message: "A")
        try await makeCommit(repo, dir: dir, file: "b.txt", content: "b\n", message: "B")
        try await makeCommit(repo, dir: dir, file: "c.txt", content: "c\n", message: "C")
        let commits = try await repo.rebaseCandidates(base: nil)
        let items = [
            RebaseTodoItem(action: .pick, hash: commits[0].hash, subject: "A"),
            RebaseTodoItem(action: .squash, hash: commits[1].hash, subject: "B"),
            RebaseTodoItem(action: .pick, hash: commits[2].hash, subject: "C")
        ]
        let result = try await repo.interactiveRebase(base: nil, items: items, autostash: true)
        XCTAssertTrue(result.ok, result.message)
        let log = try await repo.log(LogQuery(worktree: dir.path))
        XCTAssertEqual(log.commits.count, 2)
        XCTAssertEqual(log.commits.first?.subject, "C")
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("a.txt").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("b.txt").path))
    }
}