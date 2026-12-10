import Foundation

public extension GitRepository {
    func cleanPreview(includeIgnored: Bool = false) async throws -> [String] {
        var args = ["clean", "-nd"]
        if includeIgnored { args.append("-x") }
        let result = try await run(args, timeout: 60)
        guard result.exitCode == 0 else {
            throw GitError.commandFailed(command: "git clean -nd", code: result.exitCode, stderr: result.stderr)
        }
        return result.stdoutText.split(separator: "\n").compactMap { line -> String? in
            let text = String(line)
            if let range = text.range(of: "Would remove ") {
                return String(text[range.upperBound...])
            }
            return nil
        }
    }

    func cleanUntracked(includeIgnored: Bool = false) async throws -> OperationResult {
        var args = ["clean", "-fd"]
        if includeIgnored { args.append("-x") }
        let result = try await run(args, timeout: 5 * 60)
        let output = result.stdoutText + result.stderr
        if result.exitCode == 0 {
            let count = result.stdoutText.split(separator: "\n").filter { !$0.isEmpty }.count
            return OperationResult(ok: true, message: count == 0 ? "没有需要清理的未跟踪文件" : "已清理 \(count) 个未跟踪项", output: output)
        }
        return OperationResult(ok: false, message: GitError.clean(result.stderr).isEmpty ? output : GitError.clean(result.stderr), output: output)
    }
}
