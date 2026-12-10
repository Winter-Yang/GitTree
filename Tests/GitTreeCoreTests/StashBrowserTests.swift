import XCTest
@testable import GitTreeCore

final class StashBrowserTests: XCTestCase {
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