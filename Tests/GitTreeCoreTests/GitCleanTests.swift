import XCTest
@testable import GitTreeCore

final class GitCleanTests: XCTestCase {
    func testPreviewAndCleanUntracked() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeClean-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try await GitRepositoryFactory.initialize(path: dir.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: dir.path)
        _ = try await repo.run(["config", "user.name", "Clean User"])
        _ = try await repo.run(["config", "user.email", "clean@example.com"])
        try "*.log\n".write(to: dir.appendingPathComponent(".gitignore"), atomically: true, encoding: .utf8)
        try "base\n".write(to: dir.appendingPathComponent("tracked.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["tracked.txt", ".gitignore"])
        _ = try await repo.commit(message: "base")
        try "untracked\n".write(to: dir.appendingPathComponent("scratch.txt"), atomically: true, encoding: .utf8)
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("tmpdir"), withIntermediateDirectories: true)
        try "nested\n".write(to: dir.appendingPathComponent("tmpdir/nested.txt"), atomically: true, encoding: .utf8)
        try "ignored\n".write(to: dir.appendingPathComponent("debug.log"), atomically: true, encoding: .utf8)

        let regular = try await repo.cleanPreview(includeIgnored: false)
        XCTAssertTrue(regular.contains("scratch.txt"))
        XCTAssertFalse(regular.contains("debug.log"))
        let all = try await repo.cleanPreview(includeIgnored: true)
        XCTAssertTrue(all.contains("debug.log"))

        let result = try await repo.cleanUntracked(includeIgnored: false)
        XCTAssertTrue(result.ok, result.message)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("scratch.txt").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("tmpdir").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("debug.log").path))
        let status = try await repo.status()
        XCTAssertEqual(status.files.filter { $0.untracked }.count, 0)

        let ignoredResult = try await repo.cleanUntracked(includeIgnored: true)
        XCTAssertTrue(ignoredResult.ok, ignoredResult.message)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("debug.log").path))
    }
}
