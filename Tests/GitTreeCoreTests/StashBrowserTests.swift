import XCTest
@testable import GitTreeCore

final class StashBrowserTests: XCTestCase {
    func testStashKeepIndexPreservesStagedChanges() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeStashKeep-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try await GitRepositoryFactory.initialize(path: dir.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: dir.path)
        _ = try await repo.run(["config", "user.name", "Stash User"])
        _ = try await repo.run(["config", "user.email", "stash@example.com"])
        try "base\n".write(to: dir.appendingPathComponent("staged.txt"), atomically: true, encoding: .utf8)
        try "base\n".write(to: dir.appendingPathComponent("unstaged.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["staged.txt", "unstaged.txt"])
        _ = try await repo.commit(message: "base")
        try "staged change\n".write(to: dir.appendingPathComponent("staged.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["staged.txt"])
        try "unstaged change\n".write(to: dir.appendingPathComponent("unstaged.txt"), atomically: true, encoding: .utf8)

        try await repo.stashPush(message: "keep index", includeUntracked: false, keepIndex: true)
        let status = try await repo.status()
        XCTAssertTrue(status.files.contains { $0.path == "staged.txt" && $0.staged })
        XCTAssertFalse(status.files.contains { $0.path == "unstaged.txt" })
        let stagedContent = try String(contentsOfFile: dir.appendingPathComponent("staged.txt").path, encoding: .utf8)
        XCTAssertEqual(stagedContent, "staged change\n")
        let unstagedContent = try String(contentsOfFile: dir.appendingPathComponent("unstaged.txt").path, encoding: .utf8)
        XCTAssertEqual(unstagedContent, "base\n")
        let stashes = try await repo.stashes()
        XCTAssertEqual(stashes.count, 1)
    }

    func testStashApplyWithRestoreIndex() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeStashIndex-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try await GitRepositoryFactory.initialize(path: dir.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: dir.path)
        _ = try await repo.run(["config", "user.name", "Stash User"])
        _ = try await repo.run(["config", "user.email", "stash@example.com"])
        try "base\n".write(to: dir.appendingPathComponent("staged.txt"), atomically: true, encoding: .utf8)
        try "base\n".write(to: dir.appendingPathComponent("unstaged.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["staged.txt", "unstaged.txt"])
        _ = try await repo.commit(message: "base")
        try "staged change\n".write(to: dir.appendingPathComponent("staged.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["staged.txt"])
        try "unstaged change\n".write(to: dir.appendingPathComponent("unstaged.txt"), atomically: true, encoding: .utf8)
        try await repo.stashPush(message: "both", includeUntracked: false)
        _ = try await repo.run(["reset", "--hard", "HEAD"])
        let stashes = try await repo.stashes()
        let selector = try XCTUnwrap(stashes.first?.selector)
        let result = try await repo.stashApply(selector, pop: false, restoreIndex: true)
        XCTAssertTrue(result.ok, result.message)
        let status = try await repo.status()
        XCTAssertTrue(status.files.contains { $0.path == "staged.txt" && $0.staged })
        XCTAssertTrue(status.files.contains { $0.path == "unstaged.txt" && $0.unstaged })
    }

    func testStashBranchCreatesBranchAndRestoresChanges() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeStashBranch-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try await GitRepositoryFactory.initialize(path: dir.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: dir.path)
        _ = try await repo.run(["config", "user.name", "Stash Branch"])
        _ = try await repo.run(["config", "user.email", "stashbranch@example.com"])
        try "base\n".write(to: dir.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["file.txt"])
        _ = try await repo.commit(message: "base")
        try "changed\n".write(to: dir.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        try await repo.stashPush(message: "recover me", includeUntracked: true)
        let stashes = try await repo.stashes()
        XCTAssertEqual(stashes.count, 1)
        try await repo.stashBranch(stashes[0].selector, branch: "recovered")
        let branch = try await repo.runText(["branch", "--show-current"]).trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertEqual(branch, "recovered")
        let content = try String(contentsOfFile: dir.appendingPathComponent("file.txt").path, encoding: .utf8)
        XCTAssertEqual(content, "changed\n")
        let remaining = try await repo.stashes()
        XCTAssertTrue(remaining.isEmpty)
    }

    func testStashFilesAndDiffIncludeUntracked() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeStashBrowser-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try await GitRepositoryFactory.initialize(path: dir.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: dir.path)
        _ = try await repo.run(["config", "user.name", "Stash Tester"])
        _ = try await repo.run(["config", "user.email", "stash@example.com"])
        try "one\ntwo\n".write(to: dir.appendingPathComponent("tracked.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["tracked.txt"])
        _ = try await repo.commit(message: "base")
        try "one changed\ntwo\n".write(to: dir.appendingPathComponent("tracked.txt"), atomically: true, encoding: .utf8)
        try "untracked\n".write(to: dir.appendingPathComponent("new.txt"), atomically: true, encoding: .utf8)
        try await repo.stashPush(message: "preview test", includeUntracked: true)
        let stashes = try await repo.stashes()
        XCTAssertEqual(stashes.count, 1)
        XCTAssertEqual(stashes[0].displayMessage, "preview test")
        let files = try await repo.stashFiles(stashes[0].selector)
        XCTAssertEqual(Set(files.map { $0.path }), ["tracked.txt", "new.txt"])
        let trackedDiff = try await repo.stashDiff(stashes[0].selector, path: "tracked.txt")
        XCTAssertEqual(trackedDiff.additions, 1)
        XCTAssertEqual(trackedDiff.deletions, 1)
        let untrackedDiff = try await repo.stashDiff(stashes[0].selector, path: "new.txt")
        XCTAssertEqual(untrackedDiff.additions, 1)
        XCTAssertEqual(untrackedDiff.status, "A")
    }
}