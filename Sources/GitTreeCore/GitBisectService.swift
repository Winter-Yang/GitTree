import Foundation

public struct BisectStatus: Sendable {
    public var active: Bool
    public var currentHash: String?
    public var currentSubject: String?
    public var firstBad: String?
    public var log: String
    public var clean: Bool
    public init(active: Bool, currentHash: String?, currentSubject: String?, firstBad: String?, log: String, clean: Bool) {
        self.active = active
        self.currentHash = currentHash
        self.currentSubject = currentSubject
        self.firstBad = firstBad
        self.log = log
        self.clean = clean
    }
}

public extension GitRepository {
    func bisectLogPath() async -> String? {
        guard let raw = try? await runText(["rev-parse", "--git-path", "BISECT_LOG"]) else { return nil }
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        if value.hasPrefix("/") { return value }
        return URL(fileURLWithPath: worktree).appendingPathComponent(value).standardizedFileURL.path
    }

    func bisectStatus() async -> BisectStatus {
        let worktreeStatus = try? await status()
        let clean = worktreeStatus?.files.isEmpty ?? false
        guard let path = await bisectLogPath(), FileManager.default.fileExists(atPath: path) else {
            return BisectStatus(active: false, currentHash: nil, currentSubject: nil, firstBad: nil, log: "", clean: clean)
        }
        let log = (try? await runText(["bisect", "log"])) ?? ""
        let head = (try? await runText(["rev-parse", "HEAD"]))?.trimmingCharacters(in: .whitespacesAndNewlines)
        let subject = (try? await runText(["log", "-1", "--format=%s"]))?.trimmingCharacters(in: .whitespacesAndNewlines)
        let firstBad = Self.bisectFirstBad(in: log)
        return BisectStatus(active: true, currentHash: head, currentSubject: subject, firstBad: firstBad, log: log, clean: clean)
    }

    func bisectStart(bad: String, good: String) async throws -> OperationResult {
        let bad = bad.trimmingCharacters(in: .whitespacesAndNewlines)
        let good = good.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bad.isEmpty, !good.isEmpty else { throw GitError.message("请填写 bad 与 good 提交") }
        let status = try await status()
        guard status.files.isEmpty else { throw GitError.message("工作区有未提交更改，无法开始 Bisect") }
        let badHash = try await resolveBisectCommit(bad)
        let goodHash = try await resolveBisectCommit(good)
        let result = try await run(["bisect", "start", badHash, goodHash], timeout: 120)
        return bisectResult(result, failure: "Bisect 启动失败。")
    }

    private func resolveBisectCommit(_ ref: String) async throws -> String {
        let result = try await run(["rev-parse", "--verify", "\(ref)^{commit}"], timeout: 30)
        guard result.exitCode == 0 else {
            throw GitError.message("无法解析提交：\(ref)")
        }
        return result.stdoutText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func bisectMark(good: Bool) async throws -> OperationResult {
        let result = try await run(["bisect", good ? "good" : "bad"], timeout: 120)
        return bisectResult(result, failure: "Bisect 标记失败。")
    }

    func bisectSkip() async throws -> OperationResult {
        let result = try await run(["bisect", "skip"], timeout: 120)
        return bisectResult(result, failure: "Bisect 跳过失败。")
    }

    func bisectReset() async throws {
        let result = try await run(["bisect", "reset"], timeout: 120)
        guard result.exitCode == 0 else {
            throw GitError.commandFailed(command: "git bisect reset", code: result.exitCode, stderr: result.stderr)
        }
    }

    private func bisectResult(_ result: GitResult, failure: String) -> OperationResult {
        let output = result.stdoutText + result.stderr
        if result.exitCode == 0 {
            return OperationResult(ok: true, message: "Bisect 步骤完成", output: output)
        }
        let message = GitError.clean(result.stderr)
        return OperationResult(ok: false, message: message.isEmpty ? failure : message, output: output)
    }

    static func bisectStepsLeft(in output: String) -> Int? {
        guard let range = output.range(of: "Bisecting: ") else { return nil }
        let rest = output[range.upperBound...]
        let digits = rest.prefix { $0.isNumber }
        return Int(digits)
    }

    static func bisectFirstBad(in output: String) -> String? {
        if let range = output.range(of: "first bad commit: [") {
            let rest = output[range.upperBound...]
            if let end = rest.firstIndex(of: "]") {
                return String(rest[..<end])
            }
        }
        if let range = output.range(of: " is the first bad commit") {
            let prefix = output[..<range.lowerBound]
            if let token = prefix.split(whereSeparator: { $0.isWhitespace }).last, token.count >= 7 {
                return String(token)
            }
        }
        return nil
    }
}