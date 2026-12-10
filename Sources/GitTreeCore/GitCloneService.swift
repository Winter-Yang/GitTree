import Foundation

public struct CloneProgress: Sendable, Equatable {
    public var phase: String
    public var percent: Int?
    public var detail: String
    public init(phase: String, percent: Int?, detail: String) {
        self.phase = phase
        self.percent = percent
        self.detail = detail
    }
}

public final class CloneControl: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false

    public init() {}

    public var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func attach(_ process: Process) {
        lock.lock()
        self.process = process
        let shouldCancel = cancelled
        lock.unlock()
        if shouldCancel { process.terminate() }
    }

    func detach() {
        lock.lock()
        process = nil
        lock.unlock()
    }

    public func cancel() {
        lock.lock()
        cancelled = true
        let process = self.process
        lock.unlock()
        if let process, process.isRunning {
            process.terminate()
        }
    }
}

public enum GitCloneService {
    public static func testRemote(_ url: String) async throws -> Int {
        let value = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { throw GitError.message("仓库地址不能为空") }
        let result = try await GitRunner.shared.run(["ls-remote", "--heads", value], cwd: nil, timeout: 120)
        guard result.exitCode == 0 else {
            throw GitError.commandFailed(command: "git ls-remote", code: result.exitCode, stderr: result.stderr)
        }
        return result.stdoutText.split(separator: "\n").filter { !$0.isEmpty }.count
    }

    public static func clone(
        _ request: CloneRequest,
        control: CloneControl,
        progress: @escaping @Sendable (CloneProgress) -> Void
    ) async throws {
        let url = request.url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty else { throw GitError.message("仓库地址不能为空") }
        guard !request.directory.isEmpty else { throw GitError.message("请选择目标目录") }
        let target = URL(fileURLWithPath: request.directory).standardizedFileURL
        if FileManager.default.fileExists(atPath: target.path) {
            let contents = (try? FileManager.default.contentsOfDirectory(atPath: target.path)) ?? []
            if !contents.isEmpty { throw GitError.message("目标目录不是空目录") }
        }
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)

        let git = GitRunner.shared.gitPath
        guard FileManager.default.isExecutableFile(atPath: git) else { throw GitError.gitNotFound }
        var args = ["clone", "--progress"]
        if request.recursive { args.append("--recurse-submodules") }
        args += [url, target.path]

        let process = Process()
        process.executableURL = URL(fileURLWithPath: git)
        process.arguments = args
        process.currentDirectoryURL = target.deletingLastPathComponent()
        var environment = ProcessInfo.processInfo.environment
        environment["LC_ALL"] = "en_US.UTF-8"
        environment["LANG"] = "en_US.UTF-8"
        environment["GIT_TERMINAL_PROMPT"] = "0"
        environment["GIT_PROGRESS_DELAY"] = "0"
        GitRunner.extendPATH(&environment)
        for (key, value) in GitRunner.shared.sshEnvironment() {
            environment[key] = value
        }
        for (key, value) in SSHAskPass.environment(enabled: GitRunner.shared.isSSHAskPassEnabled) {
            environment[key] = value
        }
        for (key, value) in GitAskPass.environment() {
            environment[key] = value
        }
        process.environment = environment

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        process.standardInput = FileHandle.nullDevice

        let progressQueue = DispatchQueue(label: "com.gittree.clone-progress")
        let state = CloneOutputState()
        let progressHandler: @Sendable (String) -> Void = { line in
            guard let parsed = parseProgress(line) else { return }
            progress(parsed)
        }
        stderr.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            let text = String(decoding: data, as: UTF8.self)
            progressQueue.async {
                state.appendStderr(text)
                state.consumeLines { progressHandler($0) }
            }
        }
        stdout.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            let text = String(decoding: data, as: UTF8.self)
            progressQueue.async {
                state.appendStdout(text)
            }
        }

        control.attach(process)
        let status: Int32 = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                process.terminationHandler = { finished in
                    continuation.resume(returning: finished.terminationStatus)
                }
                do {
                    try process.run()
                } catch {
                    continuation.resume(throwing: GitError.message("无法启动 Git：\(error.localizedDescription)"))
                }
            }
        } onCancel: {
            control.cancel()
        }

        stderr.fileHandleForReading.readabilityHandler = nil
        stdout.fileHandleForReading.readabilityHandler = nil
        control.detach()
        try? stdout.fileHandleForReading.close()
        try? stderr.fileHandleForReading.close()
        progressQueue.sync {
            state.flush { progressHandler($0) }
        }

        if control.isCancelled || Task.isCancelled {
            throw GitError.cancelled
        }
        guard status == 0 else {
            let message = GitError.clean(state.stderrText)
            throw GitError.commandFailed(
                command: "git clone \(url)",
                code: status,
                stderr: message.isEmpty ? "克隆失败" : message
            )
        }
        guard FileManager.default.fileExists(atPath: target.appendingPathComponent(".git").path) else {
            throw GitError.message("克隆结束，但目标目录中没有 Git 仓库")
        }
    }

    private static func parseProgress(_ rawLine: String) -> CloneProgress? {
        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return nil }
        if line.hasPrefix("remote:") {
            return CloneProgress(phase: "远端", percent: nil, detail: line)
        }
        guard let colon = line.firstIndex(of: ":") else {
            return CloneProgress(phase: "克隆", percent: nil, detail: line)
        }
        let phase = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
        let rest = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
        var percent: Int? = nil
        if let percentRange = rest.range(of: #"(\d+)%"#, options: .regularExpression) {
            let value = rest[percentRange].dropLast()
            percent = Int(value)
        }
        return CloneProgress(phase: phase, percent: percent, detail: line)
    }
}

private final class CloneOutputState: @unchecked Sendable {
    private let lock = NSLock()
    private var stderrBuffer = ""
    private var stdoutBuffer = ""
    private var stderr = ""

    func appendStderr(_ text: String) {
        lock.lock()
        stderrBuffer += text
        stderr += text
        if stderr.count > 256 * 1024 { stderr = String(stderr.suffix(128 * 1024)) }
        lock.unlock()
    }

    func appendStdout(_ text: String) {
        lock.lock()
        stdoutBuffer += text
        lock.unlock()
    }

    func consumeLines(_ body: (String) -> Void) {
        lock.lock()
        let parts = stderrBuffer.split(whereSeparator: { $0 == "\n" || $0 == "\r" })
        let hasCompleteLine = stderrBuffer.hasSuffix("\n") || stderrBuffer.hasSuffix("\r")
        if hasCompleteLine {
            stderrBuffer = ""
        } else if let last = parts.last {
            stderrBuffer = String(last)
        } else {
            stderrBuffer = ""
        }
        let lines = hasCompleteLine ? parts.map(String.init) : parts.dropLast().map(String.init)
        lock.unlock()
        lines.forEach(body)
    }

    func flush(_ body: (String) -> Void) {
        lock.lock()
        let remaining = stderrBuffer
        stderrBuffer = ""
        lock.unlock()
        if !remaining.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            body(remaining)
        }
    }

    var stderrText: String {
        lock.lock()
        defer { lock.unlock() }
        return stderr
    }
}