import XCTest
@testable import GitTreeCore

final class ReflogTests: XCTestCase {
    func testReflogContainsCommitsAndRecoverableReset() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeReflog-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try await GitRepositoryFactory.initialize(path: dir.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: dir.path)
        _ = try await repo.run(["config", "user.name", "Reflog Tester"])
        _ = try await repo.run(["config", "user.email", "reflog@example.com"])
        var hashes: [String] = []
        for name in ["a", "b", "c"] {
            try "\(name)\n".write(to: dir.appendingPathComponent("\(name).txt"), atomically: true, encoding: .utf8)
            try await repo.stage(["\(name).txt"])
            hashes.append(try await repo.commit(message: "commit \(name)"))
        }
        let beforeReset = try await repo.reflog()
        XCTAssertGreaterThanOrEqual(beforeReset.count, 3)
        XCTAssertEqual(beforeReset[0].hash, hashes[2])
        XCTAssertTrue(beforeReset.contains { $0.action.contains("commit") })

        let result = try await repo.reset(to: hashes[0], mode: .hard)
        XCTAssertTrue(result.ok, result.message)
        let afterReset = try await repo.reflog()
        XCTAssertEqual(afterReset[0].hash, hashes[0])
        XCTAssertTrue(afterReset.contains { $0.hash == hashes[2] })
        XCTAssertTrue(afterReset.contains { $0.action.contains("reset") })
    }

    func testReflogOnRepositoryWithoutCommits() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeReflogEmpty-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try await GitRepositoryFactory.initialize(path: dir.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: dir.path)
        let entries = try await repo.reflog()
        XCTAssertTrue(entries.isEmpty)
    }
}
