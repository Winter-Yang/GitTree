import XCTest
@testable import GitTreeCore

final class GitTreeCoreTests: XCTestCase {
    private var directories: [URL] = []

    override func tearDown() {
        for directory in directories {
            try? FileManager.default.removeItem(at: directory)
        }
        directories.removeAll()
        super.tearDown()
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        directories.append(url)
        return url
    }

    private func write(_ contents: String, to directory: URL, path: String) throws {
        let url = directory.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try contents.write(to: url, atomically: true, encoding: .utf8)
    }

    private func prepareRepository() async throws -> (URL, GitRepository) {
        let directory = try temporaryDirectory()
        try await GitRepositoryFactory.initialize(path: directory.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: directory.path)
        _ = try await repo.run(["config", "user.name", "Test User"])
        _ = try await repo.run(["config", "user.email", "test@example.com"])
        return (directory, repo)
    }

    func testCommitTemplateIsLoadedFromConfig() async throws {
        let (directory, repo) = try await prepareRepository()
        try write("# Subject\n\n# Body\n", to: directory, path: ".gitmessage")
        _ = try await repo.run(["config", "commit.template", ".gitmessage"])
        let config = await repo.config()
        let template = try XCTUnwrap(config.commitTemplate)
        XCTAssertEqual(template, "# Subject\n\n# Body\n")
    }

    func testInitializeStatusStageAndCommit() async throws {
        let (directory, repo) = try await prepareRepository()
        try write("hello\n", to: directory, path: "a.txt")
        try write("world\n", to: directory, path: "b.txt")

        var status = try await repo.status()
        XCTAssertEqual(status.untrackedCount, 2)
        XCTAssertTrue(status.unborn)

        try await repo.stage(["a.txt"])
        status = try await repo.status()
        XCTAssertEqual(status.stagedCount, 1)
        XCTAssertEqual(status.untrackedCount, 1)

        let hash = try await repo.commit(message: "initial commit")
        XCTAssertEqual(hash.count, 40)

        let log = try await repo.log(LogQuery(worktree: directory.path))
        XCTAssertEqual(log.commits.count, 1)
        XCTAssertEqual(log.commits.first?.subject, "initial commit")
        XCTAssertEqual(log.commits.first?.author.name, "Test User")

        status = try await repo.status()
        XCTAssertEqual(status.untrackedCount, 1)
        XCTAssertEqual(status.stagedCount, 0)
        XCTAssertEqual(status.branch, "main")
    }

    func testBranchesTagsAndLogFiltering() async throws {
        let (directory, repo) = try await prepareRepository()
        try write("one\n", to: directory, path: "one.txt")
        try await repo.stage(["one.txt"])
        _ = try await repo.commit(message: "first")
        try await repo.createBranch(name: "feature", startPoint: "main", checkout: true)
        try write("two\n", to: directory, path: "two.txt")
        try await repo.stage(["two.txt"])
        _ = try await repo.commit(message: "second")

        let branches = try await repo.branches()
        XCTAssertTrue(branches.contains(where: { $0.name == "feature" && $0.isCurrent }))
        XCTAssertTrue(branches.contains(where: { $0.name == "main" }))
        XCTAssertEqual(branches.first(where: { $0.name == "feature" })?.worktreePath, URL(fileURLWithPath: directory.path).resolvingSymlinksInPath().path)

        try await repo.createTag(TagOptions(name: "v1.0", target: "HEAD", message: "release"))
        let tags = try await repo.tags()
        XCTAssertEqual(tags.first?.name, "v1.0")
        XCTAssertEqual(tags.first?.annotated, true)

        let all = try await repo.log(LogQuery(worktree: directory.path, scope: "all"))
        XCTAssertEqual(all.commits.count, 2)
        let filtered = try await repo.log(LogQuery(worktree: directory.path, search: "second"))
        XCTAssertEqual(filtered.commits.count, 1)
        let byHash = try await repo.log(LogQuery(worktree: directory.path, search: String(all.commits[0].hash.prefix(8))))
        XCTAssertEqual(byHash.commits.count, 1)
        XCTAssertEqual(byHash.commits[0].hash, all.commits[0].hash)
    }

    func testDiffAndDiscard() async throws {
        let (directory, repo) = try await prepareRepository()
        try write("line1\nline2\nline3\n", to: directory, path: "file.txt")
        try await repo.stage(["file.txt"])
        _ = try await repo.commit(message: "base")
        try write("line1 changed\nline2\nline3\nline4\n", to: directory, path: "file.txt")

        let diff = try await repo.diff(RepoDiffOptions(worktree: directory.path, path: "file.txt"))
        XCTAssertEqual(diff.additions, 2)
        XCTAssertEqual(diff.deletions, 1)
        XCTAssertFalse(diff.hunks.isEmpty)
        XCTAssertTrue(diff.hunks[0].lines.contains(where: { $0.type == .add && $0.content == "line1 changed" }))

        try await repo.stage(["file.txt"])
        let staged = try await repo.diff(RepoDiffOptions(worktree: directory.path, path: "file.txt", staged: true))
        XCTAssertEqual(staged.additions, 2)

        try await repo.discard(["file.txt"], scope: .both)
        let status = try await repo.status()
        XCTAssertTrue(status.isClean)
        let contents = try String(contentsOfFile: directory.appendingPathComponent("file.txt").path, encoding: .utf8)
        XCTAssertEqual(contents, "line1\nline2\nline3\n")
    }

    func testWorktrees() async throws {
        let (directory, repo) = try await prepareRepository()
        try write("base\n", to: directory, path: "base.txt")
        try await repo.stage(["base.txt"])
        _ = try await repo.commit(message: "base")

        let worktreePath = directories[0].deletingLastPathComponent().appendingPathComponent("wt-\(UUID().uuidString)").path
        let worktree = try await repo.addWorktree(WorktreeAddOptions(path: worktreePath, branch: "feature", createBranch: true, startPoint: "main"))
        XCTAssertEqual(worktree.branch, "feature")
        let worktrees = try await repo.listWorktrees()
        XCTAssertEqual(worktrees.count, 2)
        XCTAssertEqual(worktrees.first(where: { $0.branch == "feature" })?.path, URL(fileURLWithPath: worktreePath).resolvingSymlinksInPath().path)

        try await repo.removeWorktree(path: worktreePath, force: false)
        let after = try await repo.listWorktrees()
        XCTAssertEqual(after.count, 1)
    }

    func testStash() async throws {
        let (directory, repo) = try await prepareRepository()
        try write("base\n", to: directory, path: "file.txt")
        try await repo.stage(["file.txt"])
        _ = try await repo.commit(message: "base")
        try write("changed\n", to: directory, path: "file.txt")
        try write("untracked\n", to: directory, path: "new.txt")
        try await repo.stashPush(message: "work in progress", includeUntracked: true)
        var status = try await repo.status()
        XCTAssertTrue(status.isClean)
        let stashes = try await repo.stashes()
        XCTAssertEqual(stashes.count, 1)
        XCTAssertEqual(stashes.first?.message.hasPrefix("On main:"), true)

        let result = try await repo.stashApply("stash@{0}", pop: true)
        XCTAssertTrue(result.ok)
        status = try await repo.status()
        XCTAssertEqual(status.untrackedCount, 1)
        let after = try await repo.stashes()
        XCTAssertTrue(after.isEmpty)
    }

    func testSubmoduleParser() {
        let parsed = GitParser.parseSubmoduleStatus(" 162b01da96119df5fc34484213b613c2de7d3be1 Vendor/Shared (heads/main)\n- abcdef0123456789abcdef0123456789abcdef01 Other/Sub\n")
        XCTAssertEqual(parsed.count, 2)
        XCTAssertEqual(parsed[0].path, "Vendor/Shared")
        XCTAssertEqual(parsed[0].status, "up-to-date")
        XCTAssertEqual(parsed[1].path, "Other/Sub")
        XCTAssertEqual(parsed[1].status, "uninitialized")
    }

    func testParserStatusRenameAndWorktree() {
        let statusData = Data(("# branch.oid 0123456789abcdef\u{0}# branch.head main\u{0}1 MM N... 100644 100644 100644 aaa bbb file.txt\u{0}2 R. N... 100644 100644 100644 aaa bbb R100 new name.txt\u{0}old name.txt\u{0}? untracked.txt\u{0}").utf8)
        let parsed = GitParser.parseStatus(statusData)
        XCTAssertEqual(parsed.branch, "main")
        XCTAssertEqual(parsed.files.count, 3)
        XCTAssertEqual(parsed.files[0].staged, true)
        XCTAssertEqual(parsed.files[0].unstaged, true)
        XCTAssertEqual(parsed.files[1].origPath, "old name.txt")
        XCTAssertEqual(parsed.files[2].untracked, true)
    }
}