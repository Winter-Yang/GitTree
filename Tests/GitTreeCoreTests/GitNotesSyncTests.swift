import XCTest
@testable import GitTreeCore

final class GitNotesSyncTests: XCTestCase {
    func testPushAndFetchNotes() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeNotesSync-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let sourceDir = root.appendingPathComponent("source")
        let bareDir = root.appendingPathComponent("remote.git")
        let cloneDir = root.appendingPathComponent("clone")
        try FileManager.default.createDirectory(at: sourceDir, withIntermediateDirectories: true)
        try await GitRepositoryFactory.initialize(path: sourceDir.path, branch: "main", readme: false)
        let (source, _) = try await GitRepository.open(path: sourceDir.path)
        _ = try await source.run(["config", "user.name", "Notes Sync"])
        _ = try await source.run(["config", "user.email", "notes-sync@example.com"])
        try "base\n".write(to: sourceDir.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        try await source.stage(["file.txt"])
        let commit = try await source.commit(message: "base")
        try await source.setNote("synced note", forCommit: commit)
        let bare = try await GitRunner.shared.run(["init", "--bare", bareDir.path], cwd: nil, timeout: 60)
        XCTAssertEqual(bare.exitCode, 0)
        _ = try await source.run(["remote", "add", "origin", bareDir.path])
        let branchPush = try await source.push(PushOptions(remote: "origin", branch: "main", setUpstream: true))
        XCTAssertTrue(branchPush.ok, branchPush.message)
        let notePush = try await source.pushNotes(remote: "origin")
        XCTAssertTrue(notePush.ok, notePush.message)

        let clone = try await GitRunner.shared.run(["clone", bareDir.path, cloneDir.path], cwd: nil, timeout: 120)
        XCTAssertEqual(clone.exitCode, 0, clone.stderr)
        let (cloned, _) = try await GitRepository.open(path: cloneDir.path)
        let fetched = try await cloned.fetchNotes(remote: "origin")
        XCTAssertTrue(fetched.ok, fetched.message)
        let note = try await cloned.note(forCommit: commit)
        XCTAssertEqual(note, "synced note")
    }
}
