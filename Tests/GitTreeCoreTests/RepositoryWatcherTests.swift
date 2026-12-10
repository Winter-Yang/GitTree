import XCTest
import CoreServices
@testable import GitTreeCore

final class RepositoryWatcherTests: XCTestCase {
    func testWatcherReportsWorktreeAndGitChanges() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeWatcher-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try await GitRepositoryFactory.initialize(path: directory.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: directory.path)
        _ = try await repo.run(["config", "user.name", "Watcher"])
        _ = try await repo.run(["config", "user.email", "watcher@example.com"])
        try "one\n".write(to: directory.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["file.txt"])
        _ = try await repo.commit(message: "base")

        let expectation = expectation(description: "watcher fires")
        expectation.assertForOverFulfill = false
        let watcher = RepositoryWatcher(paths: [repo.commonDir, directory.path]) { change in
            if change.worktreeChanged || change.refsChanged || change.indexChanged {
                expectation.fulfill()
            }
        }
        watcher.start()
        defer { watcher.stop() }
        try "two\n".write(to: directory.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        await fulfillment(of: [expectation], timeout: 8)
    }
}
