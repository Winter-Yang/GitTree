import Foundation

public extension GitRepository {
    func note(forCommit hash: String) async throws -> String? {
        let result = try await run(["notes", "show", hash], timeout: 30)
        if result.exitCode == 1 {
            return nil
        }
        guard result.exitCode == 0 else {
            throw GitError.commandFailed(command: "git notes show", code: result.exitCode, stderr: result.stderr)
        }
        return result.stdoutText.trimmingCharacters(in: .newlines)
    }

    func setNote(_ note: String, forCommit hash: String) async throws {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw GitError.message("备注不能为空")
        }
        let result = try await run(["notes", "add", "-f", "-m", note, hash], timeout: 30)
        guard result.exitCode == 0 else {
            throw GitError.commandFailed(command: "git notes add", code: result.exitCode, stderr: result.stderr)
        }
    }

    func removeNote(forCommit hash: String) async throws {
        let result = try await run(["notes", "remove", hash], timeout: 30)
        guard result.exitCode == 0 else {
            throw GitError.commandFailed(command: "git notes remove", code: result.exitCode, stderr: result.stderr)
        }
    }
}

public extension GitRepository {
    func fetchNotes(remote: String) async throws -> OperationResult {
        let result = try await run(["fetch", remote, "refs/notes/commits:refs/notes/commits"], timeout: 15 * 60)
        return notesSyncResult(result, action: "抓取备注", command: "git fetch")
    }

    func pushNotes(remote: String) async throws -> OperationResult {
        let result = try await run(["push", remote, "refs/notes/commits"], timeout: 15 * 60)
        return notesSyncResult(result, action: "推送备注", command: "git push")
    }

    private func notesSyncResult(_ result: GitResult, action: String, command: String) -> OperationResult {
        let output = result.stdoutText + result.stderr
        if result.exitCode == 0 {
            return OperationResult(ok: true, message: "\(action)完成", output: output)
        }
        let message = GitError.clean(result.stderr).isEmpty ? output : GitError.clean(result.stderr)
        return OperationResult(ok: false, message: message.isEmpty ? "\(action)失败" : message, output: output)
    }
}
