import Foundation

public extension GitRepository {
    func formatPatch(commit: String) async throws -> String {
        let result = try await run(["format-patch", "-1", commit, "--stdout", "--binary"], timeout: 180)
        guard result.exitCode == 0 else {
            throw GitError.commandFailed(command: "git format-patch", code: result.exitCode, stderr: result.stderr)
        }
        guard result.stdoutText.contains("diff --git") else {
            throw GitError.message("该提交没有可导出的差异（合并提交或空提交）")
        }
        return result.stdoutText
    }

    func workingTreePatch() async throws -> String {
        let result = try await run(["diff", "--binary", "HEAD"], timeout: 180)
        guard result.exitCode == 0 else {
            throw GitError.commandFailed(command: "git diff", code: result.exitCode, stderr: result.stderr)
        }
        guard result.stdoutText.contains("diff --git") else {
            throw GitError.message("工作区没有可导出的更改")
        }
        return result.stdoutText
    }

    func applyPatch(_ patch: String) async throws -> OperationResult {
        guard !patch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return OperationResult(ok: false, message: "补丁内容为空")
        }
        let result = try await run(["apply", "--binary", "--whitespace=nowarn", "-"], input: Data(patch.utf8), timeout: 180)
        let output = result.stdoutText + result.stderr
        if result.exitCode == 0 {
            return OperationResult(ok: true, message: "补丁已应用到工作区", output: output)
        }
        return OperationResult(ok: false, message: GitError.clean(result.stderr).isEmpty ? "补丁应用失败" : GitError.clean(result.stderr), output: output)
    }
}
