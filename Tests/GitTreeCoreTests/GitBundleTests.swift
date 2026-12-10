import XCTest
@testable import GitTreeCore

final class GitBundleTests: XCTestCase {
    func testBundleCreateVerifyAndClone() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeBundle-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("source")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try await GitRepositoryFactory.initialize(path: source.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: source.path)
        _ = try await repo.run(["config", "user.name", "Bundle User"])
        _ = try await repo.run(["config", "user.email", "bundle@example.com"])
        try "one\n".write(to: source.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["file.txt"])
        _ = try await repo.commit(message: "first")
        try await repo.run(["branch", "feature"])
        _ = try await repo.run(["tag", "v1.0.0"])
        try "two\n".write(to: source.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["file.txt"])
        _ = try await repo.commit(message: "second")

        let bundle = root.appendingPathComponent("backup.bundle")
        try await repo.createBundle(destination: bundle.path)
        XCTAssertTrue(FileManager.default.fileExists(atPath: bundle.path))
        let verification = try await repo.verifyBundle(path: bundle.path)
        XCTAssertTrue(verification.contains("v1.0.0") || verification.contains("refs/heads/main"))

        let clone = root.appendingPathComponent("clone")
        let cloneResult = try await GitRunner.shared.run(["clone", bundle.path, clone.path], cwd: nil, timeout: 120)
        XCTAssertEqual(cloneResult.exitCode, 0, cloneResult.stderr)
        let (cloned, _) = try await GitRepository.open(path: clone.path)
        let page = try await cloned.log(LogQuery(worktree: clone.path, scope: "head", limit: 10))
        XCTAssertEqual(page.commits.map { $0.subject }, ["second", "first"])
    }
}
