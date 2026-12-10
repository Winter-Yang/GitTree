import XCTest
@testable import GitTreeCore

final class GitLFSTests: XCTestCase {
    func testTrackAndListLFSFiles() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeLFS-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try await GitRepositoryFactory.initialize(path: dir.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: dir.path)
        guard await repo.lfsVersion() != nil else {
            throw XCTSkip("git-lfs is not installed")
        }
        _ = try await repo.run(["config", "user.name", "LFS Tester"])
        _ = try await repo.run(["config", "user.email", "lfs@example.com"])
        try await repo.lfsInstallLocal()
        try await repo.lfsTrack("*.bin")
        var data = Data()
        data.append(contentsOf: [0, 1, 2, 3, 4, 5, 6, 7, 8, 9])
        try data.write(to: dir.appendingPathComponent("asset.bin"))
        try await repo.stage([".gitattributes", "asset.bin"])
        _ = try await repo.commit(message: "add lfs asset")

        let status = await repo.lfsStatus()
        XCTAssertTrue(status.installed)
        XCTAssertNotNil(status.version)
        XCTAssertTrue(status.initialized)
        XCTAssertTrue(status.patterns.contains { $0.pattern == "*.bin" })
        XCTAssertTrue(status.files.contains { $0.path == "asset.bin" && !$0.size.isEmpty })

        let blob = try await repo.runText(["cat-file", "-p", "HEAD:asset.bin"])
        XCTAssertTrue(blob.hasPrefix("version https://git-lfs.github.com/spec/v1"))
    }

    func testUntrackLFS() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeLFS-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try await GitRepositoryFactory.initialize(path: dir.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: dir.path)
        guard await repo.lfsVersion() != nil else {
            throw XCTSkip("git-lfs is not installed")
        }
        _ = try await repo.run(["config", "user.name", "LFS Tester"])
        _ = try await repo.run(["config", "user.email", "lfs@example.com"])
        try await repo.lfsInstallLocal()
        try await repo.lfsTrack("*.psd")
        try await repo.lfsUntrack("*.psd")
        let status = await repo.lfsStatus()
        XCTAssertFalse(status.patterns.contains { $0.pattern == "*.psd" })
    }
}