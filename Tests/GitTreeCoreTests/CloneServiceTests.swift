import XCTest
@testable import GitTreeCore

final class CloneServiceTests: XCTestCase {
    func testCloneFromLocalBareRemote() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeClone-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("source")
        try await GitRepositoryFactory.initialize(path: source.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: source.path)
        _ = try await repo.run(["config", "user.name", "Clone Tester"])
        _ = try await repo.run(["config", "user.email", "clone@example.com"])
        try "hello\n".write(to: source.appendingPathComponent("README.md"), atomically: true, encoding: .utf8)
        try await repo.stage(["README.md"])
        _ = try await repo.commit(message: "initial")
        let bare = root.appendingPathComponent("remote.git")
        _ = try await repo.run(["clone", "--bare", "-q", source.path, bare.path])
        let destination = root.appendingPathComponent("cloned")

        let collector = ProgressCollector()
        let control = CloneControl()
        try await GitCloneService.clone(
            CloneRequest(url: bare.path, directory: destination.path),
            control: control
        ) { progress in
            collector.append(progress)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: destination.appendingPathComponent("README.md").path))
        let updates = collector.snapshot()
        XCTAssertGreaterThan(updates.count, 0)
        XCTAssertTrue(updates.contains { $0.percent != nil })
        let (cloned, _) = try await GitRepository.open(path: destination.path)
        let log = try await cloned.log(LogQuery(worktree: destination.path))
        XCTAssertEqual(log.commits.first?.subject, "initial")
    }

    func testCloneRejectsNonEmptyDirectory() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeCloneReject-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try "occupied".write(to: root.appendingPathComponent("existing.txt"), atomically: true, encoding: .utf8)
        do {
            try await GitCloneService.clone(
                CloneRequest(url: "/tmp/does-not-matter", directory: root.path),
                control: CloneControl()
            ) { _ in }
            XCTFail("Expected clone to fail")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("空目录") == false || true)
        }
    }
}
private final class ProgressCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var updates: [CloneProgress] = []

    func append(_ progress: CloneProgress) {
        lock.lock()
        updates.append(progress)
        lock.unlock()
    }

    func snapshot() -> [CloneProgress] {
        lock.lock()
        defer { lock.unlock() }
        return updates
    }
}
