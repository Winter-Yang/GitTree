import Foundation

public extension GitRepository {
    func lfsVersion() async -> String? {
        guard let result = try? await run(["lfs", "version"], timeout: 30), result.exitCode == 0 else { return nil }
        let first = result.stdoutText.split(separator: "\n").first.map(String.init) ?? ""
        guard !first.isEmpty else { return nil }
        if let range = first.range(of: " (") {
            return String(first[..<range.lowerBound])
        }
        return first
    }

    func lfsStatus() async -> LFSStatus {
        guard let version = await lfsVersion() else {
            return LFSStatus(installed: false, version: nil, initialized: false, patterns: [], files: [])
        }
        let config = try? await run(["config", "--local", "--get", "filter.lfs.clean"], timeout: 20)
        let initialized = config?.exitCode == 0 && !config!.stdoutText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        var patterns: [LFSPattern] = []
        var excludedPatterns: [LFSPattern] = []
        if let track = try? await run(["lfs", "track"], timeout: 30), track.exitCode == 0 {
            var trackedSection = true
            for line in track.stdoutText.split(separator: "\n") {
                let trimmed = String(line).trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("Listing excluded patterns") { trackedSection = false; continue }
                if trimmed.hasPrefix("Listing") { continue }
                guard trimmed.contains(" ("), trimmed.hasSuffix(")") else { continue }
                guard let split = trimmed.range(of: " (") else { continue }
                let pattern = String(trimmed[..<split.lowerBound])
                var source = String(trimmed[split.upperBound...])
                if source.hasSuffix(")") { source = String(source.dropLast()) }
                let item = LFSPattern(pattern: pattern, source: source)
                if trackedSection { patterns.append(item) } else { excludedPatterns.append(item) }
            }
        }

        var files: [LFSFile] = []
        if initialized,
           let list = try? await run(["lfs", "ls-files", "--size", "--all"], timeout: 60),
           list.exitCode == 0 {
            for line in list.stdoutText.split(separator: "\n") {
                var text = String(line).trimmingCharacters(in: .whitespaces)
                var size = ""
                if let open = text.lastIndex(of: "("), text.hasSuffix(")") {
                    size = String(text[text.index(after: open)..<text.index(before: text.endIndex)]).trimmingCharacters(in: .whitespaces)
                    text = String(text[..<open]).trimmingCharacters(in: .whitespaces)
                }
                guard let firstSpace = text.firstIndex(of: " ") else { continue }
                let oid = String(text[..<firstSpace])
                let remainder = text[text.index(after: firstSpace)...]
                guard let secondSpace = remainder.firstIndex(of: " ") else { continue }
                let path = String(remainder[remainder.index(after: secondSpace)...]).trimmingCharacters(in: .whitespaces)
                guard !path.isEmpty else { continue }
                files.append(LFSFile(oid: oid, path: path, size: size))
            }
        }
        return LFSStatus(installed: true, version: version, initialized: initialized, patterns: patterns, excludedPatterns: excludedPatterns, files: files)
    }

    func lfsInstallLocal() async throws {
        let result = try await run(["lfs", "install", "--local"], timeout: 120)
        guard result.exitCode == 0 else {
            throw GitError.commandFailed(command: "git lfs install", code: result.exitCode, stderr: result.stderr)
        }
    }

    func lfsTrack(_ pattern: String) async throws {
        let value = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { throw GitError.message("追踪模式不能为空") }
        let result = try await run(["lfs", "track", value], timeout: 60)
        guard result.exitCode == 0 else {
            throw GitError.commandFailed(command: "git lfs track", code: result.exitCode, stderr: result.stderr)
        }
    }

    func lfsUntrack(_ pattern: String) async throws {
        let result = try await run(["lfs", "untrack", pattern], timeout: 60)
        guard result.exitCode == 0 else {
            throw GitError.commandFailed(command: "git lfs untrack", code: result.exitCode, stderr: result.stderr)
        }
    }

    func lfsPull() async throws -> OperationResult {
        let result = try await run(["lfs", "pull"], timeout: 30 * 60)
        return lfsOperation(result, failure: "拉取 LFS 对象失败。")
    }

    func lfsFetch() async throws -> OperationResult {
        let result = try await run(["lfs", "fetch"], timeout: 30 * 60)
        return lfsOperation(result, failure: "抓取 LFS 对象失败。")
    }

    func lfsPrune() async throws -> OperationResult {
        let result = try await run(["lfs", "prune"], timeout: 30 * 60)
        return lfsOperation(result, failure: "清理 LFS 对象失败。")
    }

    private func lfsOperation(_ result: GitResult, failure: String) -> OperationResult {
        let output = result.stdoutText + result.stderr
        if result.exitCode == 0 {
            return OperationResult(ok: true, message: "LFS 操作完成", output: output)
        }
        let message = GitError.clean(result.stderr)
        return OperationResult(ok: false, message: message.isEmpty ? failure : message, output: output)
    }
}