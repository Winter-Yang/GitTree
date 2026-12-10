import XCTest
@testable import GitTreeCore

final class AdvancedGitTests: XCTestCase {
    private var directories: [URL] = []

    override func tearDown() {
        for directory in directories {
            try? FileManager.default.removeItem(at: directory)
        }
        directories.removeAll()
        super.tearDown()
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeAdvanced-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        directories.append(url)
        return url
    }

    private func write(_ text: String, to directory: URL, path: String) throws {
        let url = directory.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    private func repository() async throws -> (URL, GitRepository) {
        let directory = try temporaryDirectory()
        try await GitRepositoryFactory.initialize(path: directory.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: directory.path)
        _ = try await repo.run(["config", "user.name", "Test User"])
        _ = try await repo.run(["config", "user.email", "test@example.com"])
        return (directory, repo)
    }

    func testHunkStaging() async throws {
        let (directory, repo) = try await repository()
        let original = (1...20).map { "line" + String(format: "%02d", $0) }.joined(separator: "\n") + "\n"
        try write(original, to: directory, path: "file.txt")
        try await repo.stage(["file.txt"])
        _ = try await repo.commit(message: "base")
        var changed = original
        changed = changed.replacingOccurrences(of: "line02", with: "LINE02")
        changed = changed.replacingOccurrences(of: "line18", with: "LINE18")
        try write(changed, to: directory, path: "file.txt")

        let diff = try await repo.diff(RepoDiffOptions(worktree: directory.path, path: "file.txt"))
        XCTAssertEqual(diff.hunks.count, 2)
        let patch = DiffPatchBuilder.hunkPatch(path: "file.txt", status: "M", oldPath: nil, hunk: diff.hunks[0])
        try await repo.applyHunk(path: "file.txt", patch: patch, direction: .stage)
        var status = try await repo.status()
        XCTAssertEqual(status.stagedCount, 1)
        XCTAssertEqual(status.unstagedCount, 1)
        let staged = try await repo.diff(RepoDiffOptions(worktree: directory.path, path: "file.txt", staged: true))
        XCTAssertEqual(staged.hunks.count, 1)
        XCTAssertEqual(staged.additions, 1)
        XCTAssertEqual(staged.deletions, 1)

        let unstagePatch = DiffPatchBuilder.hunkPatch(path: "file.txt", status: "M", oldPath: nil, hunk: staged.hunks[0])
        try await repo.applyHunk(path: "file.txt", patch: unstagePatch, direction: .unstage)
        status = try await repo.status()
        XCTAssertEqual(status.stagedCount, 0)
        XCTAssertEqual(status.unstagedCount, 1)
    }

    func testIdentityReadsLocalConfig() async throws {
        let (_, repo) = try await repository()
        let identity = await repo.readIdentity()
        XCTAssertEqual(identity.name, "Test User")
        XCTAssertEqual(identity.email, "test@example.com")
        XCTAssertEqual(identity.nameSource, "local")
    }

    func testLocalRemotePushFetchAndPull() async throws {
        let (directory, repo) = try await repository()
        try write("base\n", to: directory, path: "file.txt")
        try await repo.stage(["file.txt"])
        _ = try await repo.commit(message: "base")

        let bare = FileManager.default.temporaryDirectory.appendingPathComponent("remote-" + UUID().uuidString + ".git")
        try FileManager.default.createDirectory(at: bare, withIntermediateDirectories: true)
        _ = try await repo.run(["init", "--bare", "-q", bare.path])
        try await repo.addRemote(name: "origin", url: bare.path)
        let pushed = try await repo.push(PushOptions(remote: "origin", branch: "main", remoteBranch: "main", setUpstream: true))
        XCTAssertTrue(pushed.ok, pushed.message)

        try write("second\n", to: directory, path: "second.txt")
        try await repo.stage(["second.txt"])
        _ = try await repo.commit(message: "second")
        let pushed2 = try await repo.push(PushOptions(remote: "origin", branch: "main", remoteBranch: "main"))
        XCTAssertTrue(pushed2.ok, pushed2.message)

        let cloneURL = FileManager.default.temporaryDirectory.appendingPathComponent("clone-" + UUID().uuidString)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: GitRunner.shared.gitPath)
        process.arguments = ["clone", "-q", bare.path, cloneURL.path]
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        defer { try? FileManager.default.removeItem(at: cloneURL) }

        let (other, _) = try await GitRepository.open(path: cloneURL.path)
        _ = try await other.run(["config", "user.name", "Other"])
        _ = try await other.run(["config", "user.email", "other@example.com"])
        try write("remote change\n", to: cloneURL, path: "remote.txt")
        try await other.stage(["remote.txt"])
        _ = try await other.commit(message: "remote change")
        let otherPush = try await other.push(PushOptions(remote: "origin", branch: "main", remoteBranch: "main"))
        XCTAssertTrue(otherPush.ok, otherPush.message)

        let fetch = try await repo.fetch(FetchOptions(remote: "origin"))
        XCTAssertTrue(fetch.ok)
        let pulled = try await repo.pull(PullOptions(remote: "origin", branch: "main", strategy: .ffOnly))
        XCTAssertTrue(pulled.ok, pulled.message)
        XCTAssertTrue(FileManager.default.fileExists(atPath: directory.appendingPathComponent("remote.txt").path))
    }
}
