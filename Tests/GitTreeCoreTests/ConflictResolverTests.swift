import XCTest
@testable import GitTreeCore

final class ConflictResolverTests: XCTestCase {
    private func conflictedRepo(diff3: Bool = false) async throws -> (URL, GitRepository) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeResolver-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try await GitRepositoryFactory.initialize(path: dir.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: dir.path)
        _ = try await repo.run(["config", "user.name", "Resolver User"])
        _ = try await repo.run(["config", "user.email", "resolver@example.com"])
        if diff3 { _ = try await repo.run(["config", "merge.conflictStyle", "diff3"]) }
        try "line1\nbase\nline3\n".write(to: dir.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["file.txt"])
        _ = try await repo.commit(message: "base")
        _ = try await repo.run(["switch", "-c", "other"])
        try "line1\ntheirs\nline3\n".write(to: dir.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["file.txt"])
        _ = try await repo.commit(message: "theirs")
        _ = try await repo.run(["switch", "main"])
        try "line1\nours\nline3\n".write(to: dir.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["file.txt"])
        _ = try await repo.commit(message: "ours")
        let merge = try await repo.merge(MergeOptions(source: "other"))
        XCTAssertFalse(merge.ok)
        return (dir, repo)
    }

    func testParseAndResolveOurs() async throws {
        let (dir, repo) = try await conflictedRepo()
        defer { try? FileManager.default.removeItem(at: dir) }
        let document = try await repo.conflictDocument(path: "file.txt")
        XCTAssertEqual(document.hunks.count, 1)
        XCTAssertEqual(document.hunks[0].ours, ["ours"])
        XCTAssertEqual(document.hunks[0].theirs, ["theirs"])
        XCTAssertFalse(document.hunks[0].hasBase)

        try await repo.resolveConflictHunks(path: "file.txt", choices: [0: .ours])
        let content = try String(contentsOfFile: dir.appendingPathComponent("file.txt").path, encoding: .utf8)
        XCTAssertEqual(content, "line1\nours\nline3\n")
        let status = try await repo.status()
        XCTAssertEqual(status.conflictCount, 0)
    }

    func testDiff3BaseAndResolveBoth() async throws {
        let (dir, repo) = try await conflictedRepo(diff3: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let document = try await repo.conflictDocument(path: "file.txt")
        XCTAssertEqual(document.hunks.count, 1)
        XCTAssertTrue(document.hunks[0].hasBase)
        XCTAssertEqual(document.hunks[0].base, ["base"])
        try await repo.resolveConflictHunks(path: "file.txt", choices: [0: .both])
        let content = try String(contentsOfFile: dir.appendingPathComponent("file.txt").path, encoding: .utf8)
        XCTAssertEqual(content, "line1\nours\ntheirs\nline3\n")
    }
}
