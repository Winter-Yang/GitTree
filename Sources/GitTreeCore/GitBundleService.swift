import Foundation

public enum GitBundleService {
    public static func verify(path: String) async throws -> String {
        let result = try await GitRunner.shared.run(["bundle", "verify", path], cwd: nil, timeout: 5 * 60)
        guard result.exitCode == 0 else {
            throw GitError.commandFailed(command: "git bundle verify", code: result.exitCode, stderr: result.stderr)
        }
        return (result.stdoutText + result.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public extension GitRepository {
    func createBundle(destination: String) async throws {
        let url = URL(fileURLWithPath: destination)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        let result = try await run(["bundle", "create", url.path, "--all"], timeout: 30 * 60)
        guard result.exitCode == 0 else {
            throw GitError.commandFailed(command: "git bundle create", code: result.exitCode, stderr: result.stderr)
        }
    }

    func verifyBundle(path: String) async throws -> String {
        try await GitBundleService.verify(path: path)
    }
}