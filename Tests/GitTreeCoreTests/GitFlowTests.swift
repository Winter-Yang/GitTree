import XCTest
@testable import GitTreeCore

final class GitFlowTests: XCTestCase {
    func testInitializeStartAndFinishFeature() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeFlow-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try await GitRepositoryFactory.initialize(path: dir.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: dir.path)
        _ = try await repo.run(["config", "user.name", "Flow User"])
        _ = try await repo.run(["config", "user.email", "flow@example.com"])
        try "base\n".write(to: dir.appendingPathComponent("base.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["base.txt"])
        _ = try await repo.commit(message: "base")

        try await repo.gitFlowInitialize(master: "main", develop: "develop")
        var status = await repo.gitFlowStatus()
        XCTAssertTrue(status.config.initialized)
        XCTAssertEqual(status.currentBranch, "develop")
        XCTAssertEqual(status.config.master, "main")

        try await repo.gitFlowStart(kind: .feature, name: "login")
        status = await repo.gitFlowStatus()
        XCTAssertEqual(status.currentBranch, "feature/login")
        XCTAssertTrue(status.branches.contains { $0.branch == "feature/login" && $0.kind == .feature })
        try "feature\n".write(to: dir.appendingPathComponent("login.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["login.txt"])
        _ = try await repo.commit(message: "add login")

        let finish = try await repo.gitFlowFinish(kind: .feature, name: "login")
        XCTAssertTrue(finish.ok, finish.message)
        status = await repo.gitFlowStatus()
        XCTAssertEqual(status.currentBranch, "develop")
        XCTAssertFalse(status.branches.contains { $0.branch == "feature/login" })
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("login.txt").path))
    }

    func testFinishReleaseCreatesTagAndMergesDevelop() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeFlow-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try await GitRepositoryFactory.initialize(path: dir.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: dir.path)
        _ = try await repo.run(["config", "user.name", "Flow User"])
        _ = try await repo.run(["config", "user.email", "flow@example.com"])
        try "base\n".write(to: dir.appendingPathComponent("base.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["base.txt"])
        _ = try await repo.commit(message: "base")
        try await repo.gitFlowInitialize(master: "main", develop: "develop")
        try await repo.gitFlowStart(kind: .release, name: "1.0")
        try "release\n".write(to: dir.appendingPathComponent("release.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["release.txt"])
        _ = try await repo.commit(message: "prepare release")

        let finish = try await repo.gitFlowFinish(kind: .release, name: "1.0")
        XCTAssertTrue(finish.ok, finish.message)
        let status = await repo.gitFlowStatus()
        XCTAssertEqual(status.currentBranch, "develop")
        XCTAssertFalse(status.branches.contains { $0.branch == "release/1.0" })
        let tag = try await repo.runText(["tag", "-l", "v1.0"]).trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertEqual(tag, "v1.0")
    }
}
