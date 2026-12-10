import XCTest
@testable import GitTreeCore

final class LargeHistoryTests: XCTestCase {
    func testPaginationOverThousandCommits() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeLargeHistory-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try await GitRepositoryFactory.initialize(path: dir.path, branch: "main", readme: false)

        var stream = ""
        for index in 1...1000 {
            let message = "commit \(index)"
            stream += "commit refs/heads/main\n"
            stream += "mark :\(index)\n"
            stream += "author Test User <test@example.com> \(1_700_000_000 + index) +0000\n"
            stream += "committer Test User <test@example.com> \(1_700_000_000 + index) +0000\n"
            stream += "data \(message.utf8.count)\n\(message)\n"
            if index > 1 {
                stream += "from :\(index - 1)\n"
            }
        }
        stream += "done\n"
        let importResult = try await GitRunner.shared.run(
            ["fast-import", "--quiet"],
            cwd: dir.path,
            input: Data(stream.utf8),
            timeout: 120
        )
        XCTAssertEqual(importResult.exitCode, 0, importResult.stderr)

        let (repo, _) = try await GitRepository.open(path: dir.path)
        let first = try await repo.log(LogQuery(worktree: dir.path, scope: "head", limit: 250))
        XCTAssertEqual(first.commits.count, 250)
        XCTAssertTrue(first.hasMore)
        XCTAssertEqual(first.commits.first?.subject, "commit 1000")

        let second = try await repo.log(LogQuery(worktree: dir.path, scope: "head", limit: 250, skip: 250))
        XCTAssertEqual(second.commits.count, 250)
        XCTAssertEqual(second.commits.first?.subject, "commit 750")
        XCTAssertTrue(Set(first.commits.map { $0.hash }).isDisjoint(with: Set(second.commits.map { $0.hash })))
    }
}
