import XCTest
@testable import GitTreeCore

final class SubmoduleMutationTests: XCTestCase {
    func testAddAndRemoveSubmodule() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeSubmod-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("source")
        let target = root.appendingPathComponent("target")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try await GitRepositoryFactory.initialize(path: source.path, branch: "main", readme: false)
        let (sourceRepo, _) = try await GitRepository.open(path: source.path)
        _ = try await sourceRepo.run(["config", "user.name", "Sub Source"])
        _ = try await sourceRepo.run(["config", "user.email", "sub@example.com"])
        try "shared\n".write(to: source.appendingPathComponent("lib.txt"), atomically: true, encoding: .utf8)
        try await sourceRepo.stage(["lib.txt"])
        _ = try await sourceRepo.commit(message: "base")

        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try await GitRepositoryFactory.initialize(path: target.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: target.path)
        _ = try await repo.run(["config", "user.name", "Sub Target"])
        _ = try await repo.run(["config", "user.email", "target@example.com"])
        try "main\n".write(to: target.appendingPathComponent("README.md"), atomically: true, encoding: .utf8)
        try await repo.stage(["README.md"])
        _ = try await repo.commit(message: "base")

        let add = try await repo.addSubmodule(url: source.path, path: "Vendor/Shared", branch: nil)
        XCTAssertTrue(add.ok, add.message)
        let status = try await repo.status()
        XCTAssertFalse(status.files.isEmpty)
        let submodules = await repo.submodules()
        XCTAssertEqual(submodules.count, 1)
        XCTAssertEqual(submodules[0].path, "Vendor/Shared")

        let remove = try await repo.removeSubmodule(path: "Vendor/Shared")
        XCTAssertTrue(remove.ok, remove.message)
        let after = await repo.submodules()
        XCTAssertTrue(after.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.appendingPathComponent("Vendor/Shared").path))
    }
}
