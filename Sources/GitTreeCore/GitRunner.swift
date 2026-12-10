import Foundation

public enum GitError: LocalizedError, Sendable {
    case gitNotFound
    case commandFailed(command: String, code: Int32, stderr: String)
    case invalidOutput(String)
    case message(String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .gitNotFound:
            return "未找到 Git。请安装 Git，或在设置中指定可执行文件路径。"
        case .commandFailed(let command, let code, let stderr):
            let cleaned = Self.clean(stderr)
            if cleaned.isEmpty {
                return "\(command) 失败（退出码 \(code)）"
            }
            return cleaned
        case .invalidOutput(let detail):
            return "无法解析 Git 输出：\(detail)"
        case .message(let text):
            return text
        case .cancelled:
            return "操作已取消"
        }
    }

    public static func clean(_ raw: String) -> String {
        var text = raw
            .replacingOccurrences(of: "error: ", with: "")
            .replacingOccurrences(of: "fatal: ", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return "" }
        if text.range(of: "Authentication failed", options: .caseInsensitive) != nil ||
            text.range(of: "could not read Username", options: .caseInsensitive) != nil ||
            text.range(of: "Permission denied (publickey)", options: .caseInsensitive) != nil {
            text = "身份验证失败。请检查 SSH key 或 Git 凭据配置。\n" + text
        }
        if text.range(of: "would be overwritten by", options: .caseInsensitive) != nil {
            text = "本地更改会被覆盖。请先提交或贮藏这些更改。\n" + text
        }
        return text
    }
}

public struct GitInstallation: Sendable {
    public var available: Bool
    public var path: String?
    public var version: String?
    public var error: String?
    public init(available: Bool, path: String?, version: String?, error: String? = nil) {
        self.available = available
        self.path = path
        self.version = version
        self.error = error
    }
}

public struct GitResult: Sendable {
    public let stdout: Data
    public let stderr: String
    public let exitCode: Int32
    public init(stdout: Data, stderr: String, exitCode: Int32) {
        self.stdout = stdout
        self.stderr = stderr
        self.exitCode = exitCode
    }

    public var stdoutText: String {
        String(decoding: stdout, as: UTF8.self)
    }
}


private final class TerminationBox: @unchecked Sendable {
    private let lock = NSLock()
    private var finished = false

    func resume(returning value: Int32, _ body: (Int32) -> Void) {
        lock.lock()
        guard !finished else { lock.unlock(); return }
        finished = true
        lock.unlock()
        body(value)
    }

    func resume(throwing error: Error, _ body: () -> Void) {
        lock.lock()
        guard !finished else { lock.unlock(); return }
        finished = true
        lock.unlock()
        body()
    }
}

private final class ProcessController: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var terminated = false

    func set(_ process: Process) {
        lock.lock()
        self.process = process
        lock.unlock()
    }

    func terminate() {
        lock.lock()
        terminated = true
        let process = self.process
        lock.unlock()
        if let process, process.isRunning {
            process.terminate()
        }
    }

    var wasTerminated: Bool {
        lock.lock()
        defer { lock.unlock() }
        return terminated
    }
}

public final class GitRunner: @unchecked Sendable {
    public static let shared = GitRunner()

    private let lock = NSLock()
    private var configuredPath: String?
    private var sshKeyPath: String?
    private var sshAskPassEnabled = true
    private var resolvedPath: String?
    private var resolvedVersion: String?

    private let candidatePaths = [
        "/opt/homebrew/bin/git",
        "/usr/local/bin/git",
        "/usr/bin/git",
        "/opt/local/bin/git",
        "/bin/git"
    ]

    public init() {}

    public func setConfiguredPath(_ path: String?) {
        lock.lock()
        configuredPath = path?.isEmpty == true ? nil : path
        resolvedPath = nil
        resolvedVersion = nil
        lock.unlock()
    }

    public func setSSHKeyPath(_ path: String?) {
        lock.lock()
        sshKeyPath = path?.trimmingCharacters(in: .whitespacesAndNewlines)
        lock.unlock()
    }

    public func setSSHAskPassEnabled(_ enabled: Bool) {
        lock.lock()
        sshAskPassEnabled = enabled
        lock.unlock()
    }

    public var isSSHAskPassEnabled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return sshAskPassEnabled
    }

    public func sshEnvironment() -> [String: String] {
        lock.lock()
        let path = sshKeyPath
        lock.unlock()
        guard let path, let command = Self.sshCommand(forKeyPath: path) else { return [:] }
        return ["GIT_SSH_COMMAND": command]
    }

    public static func sshCommand(forKeyPath path: String) -> String? {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\n") else { return nil }
        let expanded = (trimmed as NSString).expandingTildeInPath
        let escaped = expanded.replacingOccurrences(of: "'", with: "'\\''")
        return "ssh -i '\(escaped)' -o IdentitiesOnly=yes"
    }

    public var gitPath: String {
        lock.lock()
        defer { lock.unlock() }
        if let resolvedPath { return resolvedPath }
        return "/usr/bin/git"
    }

    public var version: String? {
        lock.lock()
        defer { lock.unlock() }
        return resolvedVersion
    }

    public func detect(explicitPath: String? = nil) -> GitInstallation {
        var candidates: [String] = []
        if let explicitPath, !explicitPath.isEmpty { candidates.append(explicitPath) }
        lock.lock()
        if let configuredPath { candidates.append(configuredPath) }
        lock.unlock()
        candidates.append(contentsOf: candidatePaths)
        candidates.append("git")

        var errors: [String] = []
        for candidate in candidates {
            if candidate != "git" && !FileManager.default.isExecutableFile(atPath: candidate) {
                continue
            }
            let output = Self.runSync(executable: candidate, arguments: ["--version"])
            if output.exitCode == 0 {
                let version = output.stdoutText.trimmingCharacters(in: .whitespacesAndNewlines)
                lock.lock()
                resolvedPath = candidate
                resolvedVersion = version
                lock.unlock()
                return GitInstallation(available: true, path: candidate, version: version)
            }
            errors.append("\(candidate): \(output.stderr.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        lock.lock()
        resolvedPath = nil
        resolvedVersion = nil
        lock.unlock()
        return GitInstallation(available: false, path: nil, version: nil, error: errors.joined(separator: "\n"))
    }

    private static func runSync(executable: String, arguments: [String]) -> GitResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let out = Pipe()
        let err = Pipe()
        process.standardOutput = out
        process.standardError = err
        var env = ProcessInfo.processInfo.environment
        env["LC_ALL"] = "en_US.UTF-8"
        env["GIT_TERMINAL_PROMPT"] = "0"
        Self.extendPATH(&env)
        process.environment = env
        do {
            try process.run()
        } catch {
            return GitResult(stdout: Data(), stderr: error.localizedDescription, exitCode: -1)
        }
        process.waitUntilExit()
        let outData = out.fileHandleForReading.readDataToEndOfFile()
        let errData = err.fileHandleForReading.readDataToEndOfFile()
        return GitResult(stdout: outData, stderr: String(decoding: errData, as: UTF8.self), exitCode: process.terminationStatus)
    }

    static func extendPATH(_ env: inout [String: String]) {
        let defaults = ["/opt/homebrew/bin", "/usr/local/bin"]
        var parts = (env["PATH"] ?? "").split(separator: ":").map(String.init)
        for directory in defaults.reversed() where !parts.contains(directory) {
            parts.insert(directory, at: 0)
        }
        env["PATH"] = parts.joined(separator: ":")
    }

    private func environment(extra: [String: String]) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["LC_ALL"] = "en_US.UTF-8"
        env["LANG"] = "en_US.UTF-8"
        env["GIT_PAGER"] = "cat"
        env["GIT_EDITOR"] = "true"
        env["GIT_SEQUENCE_EDITOR"] = "true"
        env["GIT_MERGE_AUTOEDIT"] = "no"
        env["GIT_TERMINAL_PROMPT"] = "0"
        env["GIT_OPTIONAL_LOCKS"] = "0"
        Self.extendPATH(&env)
        for (key, value) in sshEnvironment() {
            env[key] = value
        }
        for (key, value) in SSHAskPass.environment(enabled: isSSHAskPassEnabled) {
            env[key] = value
        }
        for (key, value) in extra {
            env[key] = value
        }
        for (key, value) in GitAskPass.environment() {
            env[key] = value
        }
        return env
    }

    @discardableResult
    public func run(
        _ arguments: [String],
        cwd: String?,
        input: Data? = nil,
        extraEnvironment: [String: String] = [:],
        timeout: TimeInterval? = nil
    ) async throws -> GitResult {
        let path = gitPath
        guard FileManager.default.isExecutableFile(atPath: path) else {
            throw GitError.gitNotFound
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        if let cwd {
            process.currentDirectoryURL = URL(fileURLWithPath: cwd)
        }
        process.environment = environment(extra: extraEnvironment)
        let outPipe = Pipe()
        let errPipe = Pipe()
        let inputPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        process.standardInput = inputPipe

        let controller = ProcessController()
        controller.set(process)
        let cancellationToken = GitOperationContext.cancellation?.register { controller.terminate() }
        defer {
            if let cancellationToken {
                GitOperationContext.cancellation?.unregister(cancellationToken)
            }
        }
        let commandName = ([path] + arguments).joined(separator: " ")

        return try await withTaskCancellationHandler {
            let outTask = Task.detached(priority: .userInitiated) { () -> Data in
                outPipe.fileHandleForReading.readDataToEndOfFile()
            }
            let errTask = Task.detached(priority: .userInitiated) { () -> Data in
                errPipe.fileHandleForReading.readDataToEndOfFile()
            }

            let termination = TerminationBox()
            let status: Int32
            do {
                status = try await withCheckedThrowingContinuation { continuation in
                    process.terminationHandler = { finished in
                        termination.resume(returning: finished.terminationStatus) { value in
                            continuation.resume(returning: value)
                        }
                    }
                    do {
                        try process.run()
                    } catch {
                        termination.resume(throwing: error) {
                            continuation.resume(throwing: error)
                        }
                        return
                    }
                    controller.set(process)
                    if let input {
                        try? inputPipe.fileHandleForWriting.write(contentsOf: input)
                    }
                    try? inputPipe.fileHandleForWriting.close()
                    try? outPipe.fileHandleForWriting.close()
                    try? errPipe.fileHandleForWriting.close()

                    if let timeout, timeout > 0 {
                        let deadline = DispatchTime.now() + timeout
                        DispatchQueue.global(qos: .utility).asyncAfter(deadline: deadline) {
                            controller.terminate()
                        }
                    }
                }
            } catch {
                try? outPipe.fileHandleForWriting.close()
                try? errPipe.fileHandleForWriting.close()
                throw GitError.message("无法启动 Git：\(error.localizedDescription)")
            }

            let outData = await outTask.value
            let errData = await errTask.value
            let stderr = String(decoding: errData, as: UTF8.self)
            if controller.wasTerminated {
                if Task.isCancelled || (GitOperationContext.cancellation?.isCancelled ?? false) {
                    throw GitError.cancelled
                }
                throw GitError.commandFailed(command: commandName, code: status, stderr: stderr.isEmpty ? "操作超时" : stderr)
            }
            return GitResult(stdout: outData, stderr: stderr, exitCode: status)
        } onCancel: {
            controller.terminate()
        }
    }

    @discardableResult
    public func runChecked(
        _ arguments: [String],
        cwd: String?,
        input: Data? = nil,
        extraEnvironment: [String: String] = [:],
        timeout: TimeInterval? = nil
    ) async throws -> GitResult {
        let result = try await run(arguments, cwd: cwd, input: input, extraEnvironment: extraEnvironment, timeout: timeout)
        if result.exitCode != 0 {
            let command = "git " + arguments.prefix(3).joined(separator: " ")
            throw GitError.commandFailed(command: command, code: result.exitCode, stderr: result.stderr)
        }
        return result
    }

    public func runText(
        _ arguments: [String],
        cwd: String?,
        input: String? = nil,
        extraEnvironment: [String: String] = [:],
        timeout: TimeInterval? = nil
    ) async throws -> String {
        let result = try await runChecked(
            arguments,
            cwd: cwd,
            input: input?.data(using: .utf8),
            extraEnvironment: extraEnvironment,
            timeout: timeout
        )
        return result.stdoutText
    }
}