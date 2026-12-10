import Foundation

public extension GitRepository {

    // MARK: - Staging

    func stage(_ paths: [String]) async throws {
        guard !paths.isEmpty else { return }
        for group in paths.chunked(into: 100) {
            _ = try await run(["--literal-pathspecs", "add", "-A", "--"] + group)
        }
    }

    func stageAll() async throws {
        _ = try await run(["add", "-A"])
    }

    func unstage(_ paths: [String]) async throws {
        guard !paths.isEmpty else { return }
        let hasHead = await headExists()
        for group in paths.chunked(into: 100) {
            if hasHead {
                _ = try await run(["--literal-pathspecs", "restore", "--staged", "--"] + group)
            } else {
                _ = try await run(["--literal-pathspecs", "rm", "--cached", "-r", "--"] + group)
            }
        }
    }

    func unstageAll() async throws {
        if await headExists() {
            _ = try await run(["reset", "-q"])
        } else {
            _ = try await run(["rm", "--cached", "-r", "--", "."])
        }
    }

    private func headExists() async -> Bool {
        guard let result = try? await run(["rev-parse", "--verify", "HEAD"]) else { return false }
        return result.exitCode == 0
    }

    func discard(_ paths: [String], scope: DiscardScope) async throws {
        guard !paths.isEmpty else { return }
        let tracked = await trackedInHead(paths)
        let staged = await stagedPaths()
        let trackedPaths = paths.filter { tracked.contains($0) }
        let untrackedInHead = paths.filter { !tracked.contains($0) }

        for group in trackedPaths.chunked(into: 100) {
            switch scope {
            case .both:
                _ = try await run(["--literal-pathspecs", "restore", "--source=HEAD", "--staged", "--worktree", "--"] + group)
            case .index:
                _ = try await run(["--literal-pathspecs", "restore", "--source=HEAD", "--staged", "--"] + group)
            case .worktree:
                _ = try await run(["--literal-pathspecs", "restore", "--worktree", "--"] + group)
            }
        }

        for path in untrackedInHead {
            switch scope {
            case .worktree:
                if staged.contains(path) {
                    _ = try? await run(["--literal-pathspecs", "restore", "--worktree", "--", path])
                } else {
                    try removeUntracked(path)
                }
            case .index:
                _ = try? await run(["--literal-pathspecs", "rm", "-f", "--cached", "--", path])
            case .both:
                _ = try? await run(["--literal-pathspecs", "rm", "-f", "--cached", "--", path])
                try removeUntracked(path)
            }
        }
    }

    private func trackedInHead(_ paths: [String]) async -> Set<String> {
        var tracked = Set<String>()
        guard await headExists() else { return tracked }
        for group in paths.chunked(into: 100) {
            guard let result = try? await run(["--literal-pathspecs", "ls-tree", "-r", "-z", "HEAD", "--"] + group), result.exitCode == 0 else { continue }
            for entry in String(decoding: result.stdout, as: UTF8.self).components(separatedBy: "\u{0}") where !entry.isEmpty {
                if let tab = entry.firstIndex(of: "\t") {
                    tracked.insert(String(entry[entry.index(after: tab)...]))
                }
            }
        }
        return tracked
    }

    private func stagedPaths() async -> Set<String> {
        guard let result = try? await run(["diff", "--cached", "--name-only", "-z"]), result.exitCode == 0 else { return [] }
        return Set(String(decoding: result.stdout, as: UTF8.self).components(separatedBy: "\u{0}").filter { !$0.isEmpty })
    }

    private func removeUntracked(_ path: String) throws {
        guard isInsideWorktree(path) else {
            throw GitError.message("拒绝删除仓库外的文件：\(path)")
        }
        let target = URL(fileURLWithPath: worktree).appendingPathComponent(path)
        guard FileManager.default.fileExists(atPath: target.path) else { return }
        try FileManager.default.removeItem(at: target)
    }

    func applyHunk(path: String, patch: String, direction: HunkDirection) async throws {
        guard patch.utf8.count < 2 * 1024 * 1024 else { throw GitError.message("补丁过大") }
        guard patch.hasPrefix("diff --git "), patch.contains("b/\(path)"), patch.contains("@@") else {
            throw GitError.message("无效的补丁")
        }
        var args = ["apply", "--cached", "--whitespace=nowarn"]
        if direction == .unstage { args.append("-R") }
        args.append("-")
        let result = try await run(args, input: patch.data(using: .utf8))
        if result.exitCode != 0 {
            throw GitError.commandFailed(command: "git apply", code: result.exitCode, stderr: result.stderr)
        }
    }

    // MARK: - Committing

    func commit(message: String, options: CommitOptions = CommitOptions()) async throws -> String {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw GitError.message("提交说明不能为空") }
        let status = try await status()
        guard status.conflictCount == 0 else { throw GitError.message("请先解决所有冲突再提交") }
        if !options.amend && !options.allowEmpty && status.stagedCount == 0 {
            throw GitError.message("暂存区没有可提交的更改")
        }
        // Verify that a Git identity is available before running hooks.
        if !options.amend {
            var authorName = options.authorName
            if authorName == nil { authorName = await getConfigValue("user.name") }
            var authorEmail = options.authorEmail
            if authorEmail == nil { authorEmail = await getConfigValue("user.email") }
            guard let authorName, !authorName.isEmpty, let authorEmail, !authorEmail.isEmpty else {
                throw GitError.message("未配置 Git 作者信息。请在设置中填写姓名和邮箱，或配置 ~/.gitconfig。")
            }
        }
        var args = ["commit", "-F", "-"]
        if options.amend { args.append("--amend") }
        if options.signoff { args.append("--signoff") }
        if let sign = options.sign { args.append(sign ? "-S" : "--no-gpg-sign") }
        if options.allowEmpty { args.append("--allow-empty") }
        var environment: [String: String] = [:]
        if let name = options.authorName, !name.isEmpty { environment["GIT_AUTHOR_NAME"] = name }
        if let email = options.authorEmail, !email.isEmpty { environment["GIT_AUTHOR_EMAIL"] = email }
        let result = try await run(args, input: (trimmed + "\n").data(using: .utf8), environment: environment, timeout: 120)
        guard result.exitCode == 0 else {
            throw GitError.commandFailed(command: "git commit", code: result.exitCode, stderr: result.stderr)
        }
        return try await runText(["rev-parse", "HEAD"]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Branches

    func validateRefName(_ name: String) async throws {
        guard let result = try? await run(["check-ref-format", "--branch", name]), result.exitCode == 0 else {
            throw GitError.message("“\(name)”不是合法的分支或标签名")
        }
    }

    func createBranch(name: String, startPoint: String, checkout: Bool) async throws {
        try await validateRefName(name)
        if checkout {
            _ = try await run(["switch", "-c", name, startPoint])
        } else {
            _ = try await run(["branch", name, startPoint])
        }
    }

    func checkoutBranch(_ name: String) async throws {
        if let result = try? await run(["show-ref", "--verify", "--quiet", "refs/heads/\(name)"]), result.exitCode == 0 {
            _ = try await run(["switch", "--no-guess", name])
            return
        }
        if let result = try? await run(["show-ref", "--verify", "--quiet", "refs/remotes/\(name)"]), result.exitCode == 0 {
            let localName = name.components(separatedBy: "/").dropFirst().joined(separator: "/")
            if let existing = try? await run(["show-ref", "--verify", "--quiet", "refs/heads/\(localName)"]), existing.exitCode == 0 {
                _ = try await run(["switch", "--no-guess", localName])
            } else {
                _ = try await run(["switch", "-c", localName, "--track", name])
            }
            return
        }
        throw GitError.message("分支“\(name)”不存在")
    }

    func checkoutDetached(_ hash: String) async throws {
        _ = try await run(["switch", "--detach", hash])
    }

    func deleteBranch(_ name: String, force: Bool, remote: String? = nil) async throws {
        if let remote {
            var remoteName = name
            if remoteName.hasPrefix("\(remote)/") { remoteName = String(remoteName.dropFirst(remote.count + 1)) }
            _ = try await run(["push", remote, "--delete", remoteName], timeout: 300)
        } else {
            _ = try await run(["branch", force ? "-D" : "-d", name])
        }
    }

    func renameBranch(_ oldName: String, _ newName: String) async throws {
        try await validateRefName(newName)
        let result = try await run(["branch", "-m", oldName, newName])
        guard result.exitCode == 0 else {
            throw GitError.commandFailed(command: "git branch -m", code: result.exitCode, stderr: result.stderr)
        }
    }

    func setUpstream(branch: String, upstream: String) async throws {
        let result = try await run(["branch", "--set-upstream-to=\(upstream)", branch])
        guard result.exitCode == 0 else {
            throw GitError.commandFailed(command: "git branch --set-upstream-to", code: result.exitCode, stderr: result.stderr)
        }
    }

    func unsetUpstream(branch: String) async throws {
        let result = try await run(["branch", "--unset-upstream", branch])
        guard result.exitCode == 0 else {
            throw GitError.commandFailed(command: "git branch --unset-upstream", code: result.exitCode, stderr: result.stderr)
        }
    }

    // MARK: - Operations

    private func operationResult(_ result: GitResult, conflictHint: String) -> OperationResult {
        let output = result.stdoutText + result.stderr
        if result.exitCode == 0 {
            return OperationResult(ok: true, message: output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "完成" : "完成", output: output)
        }
        var message = GitError.clean(result.stderr).isEmpty ? output : GitError.clean(result.stderr)
        if message.range(of: "CONFLICT", options: .caseInsensitive) != nil ||
            message.range(of: "Automatic merge failed", options: .caseInsensitive) != nil ||
            message.range(of: "could not apply", options: .caseInsensitive) != nil {
            message = conflictHint
        }
        return OperationResult(ok: false, message: message, output: output)
    }

    func merge(_ options: MergeOptions) async throws -> OperationResult {
        var args = ["merge", "--no-edit"]
        if options.noFF { args.append("--no-ff") }
        if options.squash { args.append("--squash") }
        if let message = options.message, !message.isEmpty { args += ["-m", message] }
        args.append(options.source)
        let result = try await run(args, timeout: 300)
        return operationResult(result, conflictHint: "合并因冲突而暂停。解决冲突后继续合并。")
    }

    func abortMerge() async throws {
        _ = try await run(["merge", "--abort"])
    }

    func rebase(onto: String) async throws -> OperationResult {
        let result = try await run(["rebase", onto], timeout: 600)
        return operationResult(result, conflictHint: "变基因冲突而暂停。解决冲突后继续变基。")
    }

    func reset(to commit: String, mode: ResetMode) async throws -> OperationResult {
        let result = try await run(["reset", "--\(mode.rawValue)", commit], timeout: 120)
        return operationResult(result, conflictHint: "重置失败。")
    }

    func cherryPick(_ hashes: [String]) async throws -> OperationResult {
        guard !hashes.isEmpty else { throw GitError.message("请选择要拣选的提交") }
        let result = try await run(["cherry-pick"] + hashes, timeout: 300)
        return operationResult(result, conflictHint: "拣选因冲突而暂停。解决冲突后继续或跳过。")
    }

    func revert(_ hashes: [String]) async throws -> OperationResult {
        guard !hashes.isEmpty else { throw GitError.message("请选择要还原的提交") }
        let result = try await run(["revert", "--no-edit"] + hashes, timeout: 300)
        return operationResult(result, conflictHint: "还原因冲突而暂停。解决冲突后继续或跳过。")
    }

    func operationContinue(_ operation: RepoOperationType) async throws -> OperationResult {
        let commands: [[String]]
        switch operation {
        case .merge: commands = [["merge", "--continue"], ["commit", "--no-edit"]]
        case .rebase: commands = [["rebase", "--continue"]]
        case .cherryPick: commands = [["cherry-pick", "--continue"]]
        case .revert: commands = [["revert", "--continue"]]
        default: throw GitError.message("此操作不支持继续")
        }
        var last: GitResult?
        for command in commands {
            let result = try await run(command, timeout: 300)
            last = result
            if result.exitCode == 0 {
                return operationResult(result, conflictHint: "仍有冲突，无法继续。")
            }
        }
        guard let last else { throw GitError.message("无法继续操作") }
        return operationResult(last, conflictHint: "仍有冲突，无法继续。")
    }

    func operationAbort(_ operation: RepoOperationType) async throws {
        let command: [String]
        switch operation {
        case .merge: command = ["merge", "--abort"]
        case .rebase: command = ["rebase", "--abort"]
        case .cherryPick: command = ["cherry-pick", "--abort"]
        case .revert: command = ["revert", "--abort"]
        default: throw GitError.message("此操作不支持中止")
        }
        let result = try await run(command)
        if result.exitCode != 0 {
            throw GitError.commandFailed(command: command.joined(separator: " "), code: result.exitCode, stderr: result.stderr)
        }
    }

    func operationSkip(_ operation: RepoOperationType) async throws -> OperationResult {
        let command: [String]
        switch operation {
        case .rebase: command = ["rebase", "--skip"]
        case .cherryPick: command = ["cherry-pick", "--skip"]
        case .revert: command = ["revert", "--skip"]
        default: throw GitError.message("此操作不支持跳过")
        }
        let result = try await run(command)
        return operationResult(result, conflictHint: "无法跳过当前提交。")
    }

    // MARK: - Tags

    func createTag(_ options: TagOptions) async throws {
        guard !options.name.trimmingCharacters(in: .whitespaces).isEmpty else { throw GitError.message("标签名不能为空") }
        var args = ["tag"]
        if let message = options.message, !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            args += ["-a", options.name, "-m", message, options.target]
        } else {
            args += [options.name, options.target]
        }
        let result = try await run(args)
        guard result.exitCode == 0 else {
            throw GitError.commandFailed(command: "git tag", code: result.exitCode, stderr: result.stderr)
        }
        if options.push {
            let remotes = await readRemotes()
            guard let remote = remotes.first(where: { $0.name == "origin" }) ?? remotes.first else {
                throw GitError.message("没有配置远端，标签仅创建在本地")
            }
            _ = try await run(["push", remote.name, "refs/tags/\(options.name)"], timeout: 300)
        }
    }

    func deleteTag(_ name: String, remote: String? = nil) async throws {
        if let remote {
            _ = try await run(["push", remote, "--delete", "refs/tags/\(name)"], timeout: 300)
        } else {
            _ = try await run(["tag", "-d", name])
        }
    }

    // MARK: - Remotes

    func addRemote(name: String, url: String, pushUrl: String? = nil) async throws {
        _ = try await run(["remote", "add", name, url])
        if let pushUrl, !pushUrl.isEmpty {
            _ = try await run(["remote", "set-url", "--push", name, pushUrl])
        }
    }

    func removeRemote(_ name: String) async throws {
        _ = try await run(["remote", "remove", name])
    }

    func setRemoteUrl(name: String, url: String, pushUrl: String? = nil) async throws {
        _ = try await run(["remote", "set-url", name, url])
        _ = try await run(["remote", "set-url", "--push", name, (pushUrl?.isEmpty == false ? pushUrl! : url)])
    }

    // MARK: - Network

    func fetch(_ options: FetchOptions) async throws -> OperationResult {
        var args = ["fetch", "--progress"]
        if options.prune { args.append("--prune") }
        if options.tags { args.append("--tags") }
        if options.all { args.append("--all") } else if let remote = options.remote { args.append(remote) }
        let result = try await run(args, timeout: 15 * 60)
        return operationResult(result, conflictHint: "抓取失败。")
    }

    func pull(_ options: PullOptions) async throws -> OperationResult {
        var args = ["pull", "--no-edit"]
        switch options.strategy {
        case .ffOnly: args.append("--ff-only")
        case .rebase: args.append("--rebase")
        case .merge: args.append("--no-rebase")
        }
        if options.autostash { args.append("--autostash") }
        if let remote = options.remote { args.append(remote) }
        if let branch = options.branch { args.append(branch) }
        let result = try await run(args, timeout: 15 * 60)
        return operationResult(result, conflictHint: "拉取因冲突而暂停。解决冲突后继续。")
    }

    func push(_ options: PushOptions) async throws -> OperationResult {
        let info = try await loadInfo()
        let remoteName = options.remote ?? info.remotes.first(where: { $0.name == "origin" })?.name ?? info.remotes.first?.name
        guard let remoteName else { throw GitError.message("没有配置远端仓库") }
        guard info.remotes.contains(where: { $0.name == remoteName }) else {
            throw GitError.message("远端“\(remoteName)”不存在")
        }
        var currentBranch = ""
        if let branch = options.branch {
            currentBranch = branch
        } else if let text = try? await runText(["branch", "--show-current"]) {
            currentBranch = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var args = ["push", "--porcelain"]
        if options.force == .withLease { args.append("--force-with-lease") }
        if options.setUpstream { args.append("--set-upstream") }
        if options.tags { args.append("--tags") }
        if options.all { args.append("--all") }
        args.append(remoteName)
        if !currentBranch.isEmpty && !options.all {
            let remoteBranch = options.remoteBranch ?? currentBranch
            if remoteBranch == currentBranch {
                args.append("refs/heads/\(currentBranch)")
            } else {
                args.append("refs/heads/\(currentBranch):refs/heads/\(remoteBranch)")
            }
        }
        let result = try await run(args, timeout: 15 * 60)
        var operation = operationResult(result, conflictHint: "推送失败。")
        if !operation.ok {
            if operation.output.range(of: "non-fast-forward", options: .caseInsensitive) != nil ||
                operation.output.range(of: "fetch first", options: .caseInsensitive) != nil ||
                operation.output.range(of: "rejected", options: .caseInsensitive) != nil {
                operation.message = "推送被拒绝：远端有你本地没有的提交。请先抓取并比较，再合并或变基；本地提交仍然安全。"
            } else if operation.output.range(of: "Authentication failed", options: .caseInsensitive) != nil ||
                        operation.output.range(of: "could not read Username", options: .caseInsensitive) != nil ||
                        operation.output.range(of: "Permission denied (publickey)", options: .caseInsensitive) != nil {
                operation.message = "身份验证失败。请检查 SSH key 或 Git 凭据配置。\n\(operation.output)"
            }
        }
        return operation
    }

    // MARK: - Stashes

    func stashPush(message: String, includeUntracked: Bool, keepIndex: Bool = false) async throws {
        var args = ["stash", "push"]
        if !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { args += ["-m", message] }
        if includeUntracked { args.append("--include-untracked") }
        if keepIndex { args.append("--keep-index") }
        let result = try await run(args)
        guard result.exitCode == 0 else {
            throw GitError.commandFailed(command: "git stash push", code: result.exitCode, stderr: result.stderr)
        }
    }

    func stashApply(_ selector: String, pop: Bool, restoreIndex: Bool = false) async throws -> OperationResult {
        var args = ["stash", pop ? "pop" : "apply"]
        if restoreIndex { args.append("--index") }
        args.append(selector)
        let result = try await run(args, timeout: 180)
        var operation = operationResult(result, conflictHint: "贮藏应用时发生冲突。贮藏记录已保留。")
        if !operation.ok && operation.output.range(of: "CONFLICT", options: .caseInsensitive) != nil {
            operation.message = "贮藏应用时发生冲突。贮藏记录已保留。"
        }
        return operation
    }

    func stashDrop(_ selector: String) async throws {
        _ = try await run(["stash", "drop", selector])
    }

    func stashBranch(_ selector: String, branch: String) async throws {
        try await validateRefName(branch)
        _ = try await run(["stash", "branch", branch, selector])
    }

    // MARK: - Worktrees

    func addWorktree(_ options: WorktreeAddOptions) async throws -> WorktreeInfo {
        guard options.path.hasPrefix("/") else { throw GitError.message("工作树路径必须是绝对路径") }
        if FileManager.default.fileExists(atPath: options.path) {
            throw GitError.message("目标目录已存在")
        }
        var args = ["worktree", "add"]
        if options.force { args.append("--force") }
        if options.createBranch {
            try await validateRefName(options.branch)
            args += ["-b", options.branch, options.path]
            if let start = options.startPoint, !start.isEmpty { args.append(start) }
        } else {
            args += [options.path, options.branch]
        }
        let result = try await run(args, timeout: 300)
        guard result.exitCode == 0 else {
            throw GitError.commandFailed(command: "git worktree add", code: result.exitCode, stderr: result.stderr)
        }
        let worktrees = try await listWorktrees()
        guard let worktree = worktrees.first(where: { URL(fileURLWithPath: $0.path).standardizedFileURL.path == URL(fileURLWithPath: options.path).standardizedFileURL.path }) else {
            throw GitError.message("工作树已添加，但无法定位")
        }
        return worktree
    }

    func removeWorktree(path: String, force: Bool) async throws {
        var args = ["worktree", "remove"]
        if force { args.append("--force") }
        args.append(path)
        let result = try await run(args, timeout: 120)
        guard result.exitCode == 0 else {
            throw GitError.commandFailed(command: "git worktree remove", code: result.exitCode, stderr: result.stderr)
        }
    }

    func pruneWorktrees() async throws {
        _ = try await run(["worktree", "prune"])
    }

    func lockWorktree(path: String, reason: String? = nil) async throws {
        var args = ["worktree", "lock"]
        if let reason, !reason.isEmpty { args += ["--reason", reason] }
        args.append(path)
        _ = try await run(args)
    }

    func unlockWorktree(path: String) async throws {
        _ = try await run(["worktree", "unlock", path])
    }

    // MARK: - Conflicts

    func resolveConflict(paths: [String], resolution: ConflictResolution) async throws {
        guard !paths.isEmpty else { return }
        for group in paths.chunked(into: 100) {
            if resolution == .mark {
                _ = try await run(["--literal-pathspecs", "add", "-A", "--"] + group)
                continue
            }
            for path in group {
                let flag = resolution == .ours ? "--ours" : "--theirs"
                if let result = try? await run(["--literal-pathspecs", "checkout", flag, "--", path]), result.exitCode == 0 {
                    _ = try await run(["--literal-pathspecs", "add", "--", path])
                } else {
                    _ = try? await run(["--literal-pathspecs", "add", "-A", "--", path])
                }
            }
        }
    }

    // MARK: - Submodules

    func addSubmodule(url: String, path: String, branch: String?) async throws -> OperationResult {
        var args = ["-c", "protocol.file.allow=always", "submodule", "add"]
        if let branch, !branch.isEmpty { args += ["-b", branch] }
        args += ["--", url, path]
        let result = try await run(args, timeout: 20 * 60)
        return operationResult(result, conflictHint: "添加子模块失败。")
    }

    func removeSubmodule(path: String) async throws -> OperationResult {
        _ = try? await run(["submodule", "deinit", "-f", "--", path], timeout: 120)
        let result = try await run(["rm", "-f", "--", path], timeout: 180)
        if result.exitCode == 0 {
            let modules = URL(fileURLWithPath: commonDir).appendingPathComponent("modules").appendingPathComponent(path)
            try? FileManager.default.removeItem(at: modules)
        }
        return operationResult(result, conflictHint: "移除子模块失败。")
    }

    func updateSubmodules(initialize: Bool, remote: Bool = false) async throws -> OperationResult {
        var args = ["submodule", "update", "--recursive"]
        if initialize { args.append("--init") }
        if remote { args.append("--remote") }
        let result = try await run(args, timeout: 15 * 60)
        return operationResult(result, conflictHint: "更新子模块失败。")
    }

    func syncSubmodules() async throws -> OperationResult {
        let result = try await run(["submodule", "sync", "--recursive"], timeout: 120)
        return operationResult(result, conflictHint: "同步子模块失败。")
    }

    // MARK: - Config

    func setConfig(key: String, value: String?, scope: ConfigScope) async throws {
        var args = ["config", scope == .global ? "--global" : "--local", key]
        if let value {
            args.append(value)
        } else {
            args.append("--unset-all")
        }
        let result = try await run(args)
        if result.exitCode != 0 && value != nil {
            throw GitError.commandFailed(command: "git config", code: result.exitCode, stderr: result.stderr)
        }
    }

    // MARK: - Files

    func readFileAtRevision(_ rev: String, path: String) async -> Data? {
        guard let result = try? await run(["show", "\(rev):\(path)"]), result.exitCode == 0 else { return nil }
        return result.stdout
    }
}

public enum DiscardScope: String, Sendable {
    case worktree
    case index
    case both
}

public enum HunkDirection: String, Sendable {
    case stage
    case unstage
}

public enum ConflictResolution: String, Sendable {
    case ours
    case theirs
    case mark
}

public enum ConfigScope: String, Sendable {
    case local
    case global
}

public enum GitRepositoryFactory {
    public static func initialize(path: String, branch: String, readme: Bool) async throws {
        let url = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var args = ["init"]
        if !branch.isEmpty { args += ["-b", branch] }
        let result = try await GitRunner.shared.run(args, cwd: path)
        guard result.exitCode == 0 else {
            throw GitError.commandFailed(command: "git init", code: result.exitCode, stderr: result.stderr)
        }
        if readme {
            let readmeURL = url.appendingPathComponent("README.md")
            if !FileManager.default.fileExists(atPath: readmeURL.path) {
                let name = url.lastPathComponent
                try "# \(name)\n\nCreated with GitTree.\n".write(to: readmeURL, atomically: true, encoding: .utf8)
            }
        }
    }

    public static func clone(_ request: CloneRequest) async throws {
        let control = CloneControl()
        try await GitCloneService.clone(request, control: control) { _ in }
    }
}

extension Array {
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0 else { return [self] }
        return stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}