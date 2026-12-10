import Foundation

public extension GitRepository {
    /// Stashes all current changes and keeps the resulting stash commit under a
    /// private ref so it can be listed and restored independently of git stash.
    func createShelf(id: String, title: String, message: String, includeUntracked: Bool) async throws -> ShelfRecord {
        let before = try await status()
        guard before.stagedCount + before.unstagedCount + before.untrackedCount > 0 else {
            throw GitError.message("没有可搁置的更改")
        }
        let composed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        let stashMessage = "GitTree Shelf \(id) · \(title)"
        var args = ["stash", "push", "-m", stashMessage]
        if includeUntracked { args.append("--include-untracked") }
        let pushResult = try await run(args)
        guard pushResult.exitCode == 0 else {
            throw GitError.commandFailed(command: "git stash push", code: pushResult.exitCode, stderr: pushResult.stderr)
        }
        let oidResult = try await run(["rev-parse", "refs/stash"])
        guard oidResult.exitCode == 0 else {
            throw GitError.message("搁置已创建，但无法读取 stash 引用")
        }
        let oid = oidResult.stdoutText.trimmingCharacters(in: .whitespacesAndNewlines)
        _ = try? await run(["update-ref", "refs/gittree/shelves/\(id)", oid])
        // The shelf now owns the commit through its own ref, so remove the stash
        // list entry to avoid mixing Shelf with the normal stash feature.
        _ = try? await run(["stash", "drop", "stash@{0}"])
        let branch = (try? await runText(["branch", "--show-current"]))?.trimmingCharacters(in: .whitespacesAndNewlines)
        return ShelfRecord(
            id: id,
            repoID: commonDir,
            worktree: worktree,
            title: title.isEmpty ? "未命名搁置" : title,
            message: composed,
            oid: oid,
            branch: branch,
            fileCount: before.stagedCount + before.unstagedCount + before.untrackedCount
        )
    }

    func applyShelf(_ id: String) async throws -> OperationResult {
        let result = try await run(["stash", "apply", "refs/gittree/shelves/\(id)"], timeout: 300)
        if result.exitCode == 0 {
            return OperationResult(ok: true, message: "搁置已应用", output: result.stdoutText + result.stderr)
        }
        let output = result.stdoutText + result.stderr
        let conflict = output.range(of: "CONFLICT", options: .caseInsensitive) != nil
        return OperationResult(
            ok: false,
            message: conflict ? "搁置应用时发生冲突，搁置记录已保留。" : (GitError.clean(result.stderr).isEmpty ? output : GitError.clean(result.stderr)),
            output: output
        )
    }

    func deleteShelf(_ id: String) async throws {
        _ = try? await run(["update-ref", "-d", "refs/gittree/shelves/\(id)"])
    }
}
