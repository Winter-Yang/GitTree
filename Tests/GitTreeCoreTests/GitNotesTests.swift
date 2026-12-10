import XCTest
@testable import GitTreeCore

final class GitNotesTests: XCTestCase {
    func testAddReplaceAndRemoveNote() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeNotes-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try await GitRepositoryFactory.initialize(path: dir.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: dir.path)
        _ = try await repo.run(["config", "user.name", "Notes User"])
        _ = try await repo.run(["config", "user.email", "notes@example.com"])
        try "note\n".write(to: dir.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["file.txt"])
        let commit = try await repo.commit(message: "base")

        let initial = try await repo.note(forCommit: commit)
        XCTAssertNil(initial)
        try await repo.setNote("first note", forCommit: commit)
        let first = try await repo.note(forCommit: commit)
        XCTAssertEqual(first, "first note")
        try await repo.setNote("replaced note", forCommit: commit)
        let replaced = try await repo.note(forCommit: commit)
        XCTAssertEqual(replaced, "replaced note")
        try await repo.removeNote(forCommit: commit)
        let removed = try await repo.note(forCommit: commit)
        XCTAssertNil(removed)
    }
}