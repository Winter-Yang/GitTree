import XCTest
@testable import GitTreeCore

final class HooksAndArchiveTests: XCTestCase {
    private func prepare() async throws -> (URL, GitRepository) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeHook-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try await GitRepositoryFactory.initialize(path: dir.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: dir.path)
        _ = try await repo.run(["config", "user.name", "Hook User"])
        _ = try await repo.run(["config", "user.email", "hook@example.com"])
        try "hello\n".write(to: dir.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["a.txt"])
        _ = try await repo.commit(message: "base")
        return (dir, repo)
    }

    func testInstallAndToggleHook() async throws {
        let (dir, repo) = try await prepare()
        defer { try? FileManager.default.removeItem(at: dir) }
        let initial = await repo.hooks()
        XCTAssertFalse(initial.contains { $0.name == "pre-commit" })
        try await repo.installHookSample("pre-commit")
        var hooks = await repo.hooks()
        let hook = try XCTUnwrap(hooks.first { $0.name == "pre-commit" })
        XCTAssertTrue(hook.executable)
        XCTAssertTrue(hook.hasSample)
        try await repo.setHookExecutable("pre-commit", executable: false)
        hooks = await repo.hooks()
        XCTAssertFalse(hooks.first { $0.name == "pre-commit" }?.executable ?? true)
        try await repo.setHookExecutable("pre-commit", executable: true)
        hooks = await repo.hooks()
        XCTAssertTrue(hooks.first { $0.name == "pre-commit" }?.executable ?? false)
    }

    func testExportArchive() async throws {
        let (dir, repo) = try await prepare()
        defer { try? FileManager.default.removeItem(at: dir) }
        let destination = dir.appendingPathComponent("export.zip").path
        let head = try await repo.runText(["rev-parse", "HEAD"]).trimmingCharacters(in: .whitespacesAndNewlines)
        try await repo.exportArchive(commit: head, format: .zip, destination: destination)
        let data = try Data(contentsOf: URL(fileURLWithPath: destination))
        XCTAssertGreaterThan(data.count, 20)
        XCTAssertEqual(data.prefix(2), Data([0x50, 0x4B]))
    }
}
