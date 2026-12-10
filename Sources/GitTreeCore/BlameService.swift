import Foundation

public extension GitRepository {
    func blame(path: String, revision: String? = nil, ignoreWhitespace: Bool = false) async throws -> [BlameLine] {
        var args = ["blame", "--line-porcelain"]
        if ignoreWhitespace { args.append("-w") }
        args.append(revision ?? "HEAD")
        args.append("--")
        args.append(path)
        let result = try await run(args)
        guard result.exitCode == 0 else {
            throw GitError.commandFailed(command: "git blame", code: result.exitCode, stderr: result.stderr)
        }
        return GitParser.parseBlame(result.stdout)
    }
}
