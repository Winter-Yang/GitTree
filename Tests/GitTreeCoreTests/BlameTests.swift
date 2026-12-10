import XCTest
@testable import GitTreeCore

final class BlameTests: XCTestCase {
    func testBlameAssignsCommitsPerLine() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeBlame-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try await GitRepositoryFactory.initialize(path: dir.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: dir.path)
        _ = try await repo.run(["config", "user.name", "First Author"])
        _ = try await repo.run(["config", "user.email", "first@example.com"])
        try "one\ntwo\nthree\n".write(to: dir.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["file.txt"])
        let first = try await repo.commit(message: "first")
        _ = try await repo.run(["config", "user.name", "Second Author"])
        _ = try await repo.run(["config", "user.email", "second@example.com"])
        try "one\nTWO\nthree\n".write(to: dir.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["file.txt"])
        let second = try await repo.commit(message: "second")

        let lines = try await repo.blame(path: "file.txt")
        XCTAssertEqual(lines.count, 3)
        XCTAssertEqual(lines[0].commit, first)
        XCTAssertEqual(lines[1].commit, second)
        XCTAssertEqual(lines[2].commit, first)
        XCTAssertEqual(lines[0].author, "First Author")
        XCTAssertEqual(lines[1].author, "Second Author")
        XCTAssertEqual(lines[1].content, "TWO")
        XCTAssertEqual(lines[1].finalLine, 2)
    }
}
