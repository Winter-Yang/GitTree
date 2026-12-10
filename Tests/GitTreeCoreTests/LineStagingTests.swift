import XCTest
@testable import GitTreeCore

final class LineStagingTests: XCTestCase {
    private func makeRepo() async throws -> (URL, GitRepository) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeLine-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try await GitRepositoryFactory.initialize(path: dir.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: dir.path)
        _ = try await repo.run(["config", "user.name", "Line Tester"])
        _ = try await repo.run(["config", "user.email", "line@example.com"])
        try "line1\nline2\nline3\nline4\nline5\n".write(to: dir.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["file.txt"])
        _ = try await repo.commit(message: "base")
        try "line1\nline2 changed\nline3\nline4 changed\nline5\n".write(to: dir.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        return (dir, repo)
    }

    private func selection(for diff: FileDiff, oldLine: Int?, newLine: Int?) -> Set<LineSelection> {
        var result = Set<LineSelection>()
        for (hunkIndex, hunk) in diff.hunks.enumerated() {
            for (lineIndex, line) in hunk.lines.enumerated() {
                if let oldLine, line.type == .delete, line.oldLine == oldLine {
                    result.insert(LineSelection(hunkIndex: hunkIndex, lineIndex: lineIndex))
                }
                if let newLine, line.type == .add, line.newLine == newLine {
                    result.insert(LineSelection(hunkIndex: hunkIndex, lineIndex: lineIndex))
                }
            }
        }
        return result
    }

    func testStageOnlySelectedLinePair() async throws {
        let (dir, repo) = try await makeRepo()
        let diff = try await repo.diff(RepoDiffOptions(worktree: dir.path, path: "file.txt"))
        XCTAssertEqual(diff.status, "M")
        let selected = selection(for: diff, oldLine: 2, newLine: 2)
        XCTAssertFalse(selected.isEmpty)
        guard let patch = DiffPatchBuilder.linesPatch(diff: diff, selected: selected) else {
            return XCTFail("expected patch")
        }
        try await repo.applyHunk(path: "file.txt", patch: patch, direction: .stage)
        let staged = try await repo.runText(["diff", "--cached", "--", "file.txt"])
        let unstaged = try await repo.runText(["diff", "--", "file.txt"])
        XCTAssertTrue(staged.contains("+line2 changed"))
        XCTAssertFalse(staged.contains("+line4 changed"))
        XCTAssertTrue(unstaged.contains("+line4 changed"))
        XCTAssertFalse(unstaged.contains("+line2 changed"))
    }

    func testStageSecondBlockDoesNotIncludeEarlierUnselectedContext() async throws {
        let (dir, repo) = try await makeRepo()
        let diff = try await repo.diff(RepoDiffOptions(worktree: dir.path, path: "file.txt"))
        let selected = selection(for: diff, oldLine: 4, newLine: 4)
        XCTAssertFalse(selected.isEmpty)
        guard let patch = DiffPatchBuilder.linesPatch(diff: diff, selected: selected) else {
            return XCTFail("expected patch")
        }
        try await repo.applyHunk(path: "file.txt", patch: patch, direction: .stage)
        let staged = try await repo.runText(["diff", "--cached", "--", "file.txt"])
        let unstaged = try await repo.runText(["diff", "--", "file.txt"])
        XCTAssertTrue(staged.contains("+line4 changed"))
        XCTAssertFalse(staged.contains("+line2 changed"))
        XCTAssertTrue(unstaged.contains("+line2 changed"))
        XCTAssertFalse(unstaged.contains("+line4 changed"))
    }

    func testUnstageOnlySelectedLinePair() async throws {
        let (dir, repo) = try await makeRepo()
        try await repo.stage(["file.txt"])
        let diff = try await repo.diff(RepoDiffOptions(worktree: dir.path, path: "file.txt", staged: true))
        let selected = selection(for: diff, oldLine: 2, newLine: 2)
        guard let patch = DiffPatchBuilder.linesPatch(diff: diff, selected: selected) else {
            return XCTFail("expected patch")
        }
        try await repo.applyHunk(path: "file.txt", patch: patch, direction: .unstage)
        let staged = try await repo.runText(["diff", "--cached", "--", "file.txt"])
        let unstaged = try await repo.runText(["diff", "--", "file.txt"])
        XCTAssertFalse(staged.contains("+line2 changed"))
        XCTAssertTrue(staged.contains("+line4 changed"))
        XCTAssertTrue(unstaged.contains("+line2 changed"))
        XCTAssertFalse(unstaged.contains("+line4 changed"))
    }
}